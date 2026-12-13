import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/proxy_config.dart';

class ProxyStatusEvent {
  final String state; // disconnected | connecting | connected | reconnecting | error
  final String message;
  final String activeIp;
  final int latencyMs;

  const ProxyStatusEvent({
    required this.state,
    required this.message,
    this.activeIp = '',
    this.latencyMs = -1,
  });
}

class ProxyBridge {
  static const _method = MethodChannel('ir.hamrah.telegram/proxy');
  static const _events = EventChannel('ir.hamrah.telegram/events');
  static const _prefsConfigKey = 'hamrah_saved_config_v2';
  static const _prefsOnboardedKey = 'hamrah_onboarded_v1';

  final FlutterTts _tts = FlutterTts();

  Stream<ProxyStatusEvent> get statusStream =>
      _events.receiveBroadcastStream().map((raw) {
        final map = Map<String, dynamic>.from(raw as Map);
        return ProxyStatusEvent(
          state: (map['state'] ?? 'disconnected').toString(),
          message: (map['message'] ?? '').toString(),
          activeIp: (map['activeIp'] ?? '').toString(),
          latencyMs: (map['latencyMs'] as num?)?.toInt() ?? -1,
        );
      });

  Future<AppProxyConfig> loadConfig() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefsConfigKey);
    if (raw == null || raw.isEmpty) return AppProxyConfig.defaults();
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final def = AppProxyConfig.defaults();
      final loadedMt = (map['mtproto'] as List<dynamic>? ?? [])
          .map((e) => MtprotoProxyItem.fromJson(e as Map<String, dynamic>))
          .toList();
      return AppProxyConfig(
        appTitle: (map['appTitle'] ?? def.appTitle).toString(),
        brandHandle: (map['brandHandle'] ?? def.brandHandle).toString(),
        telegramChannelUrl: (map['telegramChannelUrl'] ?? def.telegramChannelUrl).toString(),
        connectionMode: (map['connectionMode'] ?? def.connectionMode).toString(),
        localPort: (map['port'] as num?)?.toInt() ?? def.localPort,
        adminPin: (map['pin'] ?? def.adminPin).toString(),
        voiceGuidance: map['voice'] != false,
        hapticFeedback: map['haptic'] != false,
        heartbeatSeconds: (map['heartbeat'] as num?)?.toInt() ?? def.heartbeatSeconds,
        sniHost: (map['sni'] ?? def.sniHost).toString(),
        fragmentEnabled: map['fragmentEnabled'] != false,
        fragmentMin: (map['fragmentMin'] as num?)?.toInt() ?? def.fragmentMin,
        fragmentMax: (map['fragmentMax'] as num?)?.toInt() ?? def.fragmentMax,
        workers: (map['workers'] as List<dynamic>? ?? [])
            .map((e) => WorkerConfig.fromJson(e as Map<String, dynamic>))
            .toList(),
        cleanIps: (map['ips'] as List<dynamic>? ?? [])
            .map((e) => CleanIpItem.fromJson(e as Map<String, dynamic>))
            .toList(),
        mtprotoProxies: loadedMt.isNotEmpty ? loadedMt : def.mtprotoProxies,
      );
    } catch (_) {
      return AppProxyConfig.defaults();
    }
  }

  Future<void> saveConfig(AppProxyConfig config) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _prefsConfigKey,
      jsonEncode({
        'appTitle': config.appTitle,
        'brandHandle': config.brandHandle,
        'telegramChannelUrl': config.telegramChannelUrl,
        'connectionMode': config.connectionMode,
        'port': config.localPort,
        'pin': config.adminPin,
        'voice': config.voiceGuidance,
        'haptic': config.hapticFeedback,
        'heartbeat': config.heartbeatSeconds,
        'sni': config.sniHost,
        'fragmentEnabled': config.fragmentEnabled,
        'fragmentMin': config.fragmentMin,
        'fragmentMax': config.fragmentMax,
        'workers': config.workers.map((w) => w.toJson()).toList(),
        'ips': config.cleanIps.map((i) => i.toJson()).toList(),
        'mtproto': config.mtprotoProxies.map((m) => m.toJson()).toList(),
      }),
    );
  }

  Future<bool> hasCompletedOnboarding() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_prefsOnboardedKey) ?? false;
  }

  Future<void> markOnboardingDone() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefsOnboardedKey, true);
  }

  Future<void> startProxy(AppProxyConfig config) async {
    await _method.invokeMethod('startProxy', {'configJson': config.toNativeJsonString()});
  }

  Future<void> stopProxy() async {
    await _method.invokeMethod('stopProxy');
  }

  Future<void> openTelegramWithProxy({
    required String mode,
    required int socksPort,
    MtprotoProxyItem? mtproto,
    required String channelUrl,
  }) async {
    await _method.invokeMethod('openTelegramWithProxy', {
      'mode': mode,
      'port': socksPort,
      'server': mtproto?.server ?? '',
      'proxyPort': mtproto?.port ?? 443,
      'secret': mtproto?.secret ?? '',
      'channelUrl': channelUrl,
    });
  }

  Future<bool> isBatteryOptimized() async {
    return await _method.invokeMethod<bool>('isBatteryOptimized') ?? false;
  }

  Future<void> requestIgnoreBatteryOptimization() async {
    await _method.invokeMethod('requestIgnoreBatteryOptimization');
  }

  Future<List<Map<String, dynamic>>> scanCleanIps(List<String> ips, String sni) async {
    final raw = await _method.invokeMethod<String>('scanCleanIps', {
      'ips': ips,
      'sni': sni,
    });
    if (raw == null) return [];
    return (jsonDecode(raw) as List<dynamic>).cast<Map<String, dynamic>>();
  }

  Future<List<Map<String, dynamic>>> probeMtprotoProxies(List<MtprotoProxyItem> proxies) async {
    final enabled = proxies.where((p) => p.enabled).map((p) => p.toJson()).toList();
    if (enabled.isEmpty) return [];
    final raw = await _method.invokeMethod<String>('probeMtprotoProxies', {
      'proxiesJson': jsonEncode(enabled),
    });
    if (raw == null) return [];
    return (jsonDecode(raw) as List<dynamic>).cast<Map<String, dynamic>>();
  }

  Future<List<MtprotoProxyItem>> syncProxiesFromWorker(AppProxyConfig config) async {
    final worker = config.workers.where((w) => w.enabled).firstOrNull;
    if (worker == null || worker.url.contains('example.workers.dev')) return [];
    try {
      final raw = await _method.invokeMethod<String>('syncProxiesFromWorker', {
        'workerUrl': worker.url,
        'ips': config.cleanIps.where((i) => i.enabled).map((i) => i.ip).toList(),
      });
      if (raw == null) return [];
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final list = decoded['proxies'] as List<dynamic>? ?? [];
      return list.map((e) => MtprotoProxyItem.fromJson(e as Map<String, dynamic>)).toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> speakPersian(String text, {required bool enabled}) async {
    if (!enabled) return;
    try {
      await _tts.setLanguage('fa-IR');
      await _tts.setSpeechRate(0.45);
      await _tts.speak(text);
    } catch (_) {}
  }
}
