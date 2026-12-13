import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/proxy_config.dart';
import '../services/proxy_bridge.dart';
import 'advanced_settings_screen.dart';

class SeniorHomeScreen extends StatefulWidget {
  final ProxyBridge bridge;
  const SeniorHomeScreen({super.key, required this.bridge});

  @override
  State<SeniorHomeScreen> createState() => _SeniorHomeScreenState();
}

class _SeniorHomeScreenState extends State<SeniorHomeScreen> {
  AppProxyConfig _config = AppProxyConfig.defaults();
  String _state = 'disconnected'; // disconnected | connecting | connected | reconnecting | error
  String _humanMessage = 'الان قطع است — برای وصل شدن دکمه زیر را بزنید';
  String _activeTransport = 'mtproto'; // mtproto | socks5
  MtprotoProxyItem? _activeMtproto;
  bool _batteryWarning = false;
  StreamSubscription<ProxyStatusEvent>? _sub;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final loaded = await widget.bridge.loadConfig();
    final batteryWarn = await widget.bridge.isBatteryOptimized();
    if (mounted) {
      setState(() {
        _config = loaded;
        _batteryWarning = batteryWarn;
      });
    }
    _sub = widget.bridge.statusStream.listen((event) {
      if (!mounted) return;
      if (_activeTransport != 'socks5') return;
      final previous = _state;
      setState(() {
        _state = event.state;
        _humanMessage = _translateHumanMessage(event.state, event.message, event.latencyMs);
      });
      if (previous != 'connected' && event.state == 'connected') {
        if (_config.hapticFeedback) HapticFeedback.heavyImpact();
        widget.bridge.speakPersian('اتصال برقرار شد. می‌توانید وارد تلگرام شوید.', enabled: _config.voiceGuidance);
      }
    });
  }

  String _translateHumanMessage(String state, String raw, int latencyMs) {
    switch (state) {
      case 'connected':
        return latencyMs > 0
            ? 'وصل شد! سرعت عالی و آماده است (پینگ $latencyMs میلی‌ثانیه)'
            : 'وصل شد! همه‌چیز آماده است و سرعت عالی است';
      case 'connecting':
        return raw.isNotEmpty ? raw : 'لطفاً چند ثانیه صبر کنید، در حال بررسی بهترین مسیر...';
      case 'reconnecting':
        return 'در حال تقویت ارتباط، نگران نباشید...';
      case 'error':
        return raw.isNotEmpty ? raw : 'اتصال برقرار نشد — لطفاً تنظیمات را بررسی کنید';
      default:
        return 'الان قطع است — برای وصل شدن دکمه زیر را بزنید';
    }
  }

  Future<void> _toggleConnection() async {
    if (_config.hapticFeedback) HapticFeedback.mediumImpact();
    if (_state == 'connected' || _state == 'connecting' || _state == 'reconnecting') {
      await widget.bridge.stopProxy();
      setState(() {
        _state = 'disconnected';
        _activeMtproto = null;
        _humanMessage = 'الان قطع است — برای وصل شدن دکمه زیر را بزنید';
      });
      widget.bridge.speakPersian('اتصال قطع شد.', enabled: _config.voiceGuidance);
      return;
    }

    setState(() {
      _state = 'connecting';
      _activeMtproto = null;
      _humanMessage = 'در حال پیدا کردن سریع‌ترین پروکسی برای خط شما...';
    });

    final mode = _config.connectionMode;
    if (mode == 'smart' || mode == 'mtproto') {
      // ۱. همگام‌سازی لیست تازه پروکسی‌ها از ورکر کلادفلر (اگر تنظیم شده باشد)
      final synced = await widget.bridge.syncProxiesFromWorker(_config);
      var candidates = List<MtprotoProxyItem>.from(_config.mtprotoProxies);
      if (synced.isNotEmpty) {
        final existingKeys = candidates.map((e) => '${e.server}:${e.port}').toSet();
        for (final item in synced) {
          if (!existingKeys.contains('${item.server}:${item.port}')) {
            candidates.add(item);
          }
        }
      }

      // ۲. تست واقعی پینگ پروکسی‌های MTProto روی اینترنت فعلی گوشی
      final probeResults = await widget.bridge.probeMtprotoProxies(candidates);
      final best = probeResults.where((r) => r['reachable'] == true).firstOrNull;
      if (!mounted) return;

      if (best != null) {
        final chosen = MtprotoProxyItem(
          id: 'active_mtproto',
          label: (best['label'] ?? best['server']).toString(),
          server: best['server'].toString(),
          port: (best['port'] as num).toInt(),
          secret: best['secret'].toString(),
        );
        final ping = (best['latencyMs'] as num?)?.toInt() ?? 0;
        setState(() {
          _activeTransport = 'mtproto';
          _activeMtproto = chosen;
          _state = 'connected';
          _humanMessage = 'وصل شد! پروکسی پرسرعت تلگرام آماده است (پینگ $ping میلی‌ثانیه)';
        });
        if (_config.hapticFeedback) HapticFeedback.heavyImpact();
        widget.bridge.speakPersian('پروکسی پرسرعت آماده است. دکمه آبی تلگرام را بزنید.', enabled: _config.voiceGuidance);
        return;
      }

      if (mode == 'mtproto') {
        setState(() {
          _state = 'error';
          _humanMessage = 'پروکسی مستقیم در این لحظه پاسخ نداد؛ در تنظیمات لینک پروکسی جدید وارد کنید.';
        });
        return;
      }
    }

    // ۳. مسیر پشتیبان یا حالت اختصاصی تونل کلادفلر SOCKS5
    final activeWorker = _config.workers.where((w) => w.enabled).firstOrNull;
    if (activeWorker == null || activeWorker.url.contains('example.workers.dev')) {
      setState(() {
        _state = 'error';
        _humanMessage = 'پروکسی مستقیم پاسخ نداد و آدرس ورکر کلادفلر در تنظیمات ثبت نشده است.';
      });
      return;
    }

    setState(() {
      _activeTransport = 'socks5';
      _humanMessage = 'در حال اتصال از مسیر تونل کلادفلر...';
    });
    await widget.bridge.startProxy(_config);
  }

  Future<void> _openAdminDialog() async {
    final controller = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ورود به تنظیمات پیشرفته', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          obscureText: true,
          decoration: const InputDecoration(
            labelText: 'رمز عددی خانواده',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('انصراف')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim() == _config.adminPin),
            child: const Text('تأیید'),
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      final updated = await Navigator.push<AppProxyConfig>(
        context,
        MaterialPageRoute(
          builder: (_) => AdvancedSettingsScreen(bridge: widget.bridge, initialConfig: _config),
        ),
      );
      if (updated != null && mounted) {
        setState(() => _config = updated);
      }
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isConnected = _state == 'connected';
    final isConnecting = _state == 'connecting' || _state == 'reconnecting';

    final Color statusColor = isConnected
        ? const Color(0xFF15803D)
        : isConnecting
            ? const Color(0xFFD97706)
            : const Color(0xFFB91C1C);

    final IconData statusIcon = isConnected
        ? Icons.check_circle_rounded
        : isConnecting
            ? Icons.hourglass_top_rounded
            : Icons.cancel_rounded;

    return Scaffold(
      appBar: AppBar(
        centerTitle: true,
        toolbarHeight: 72,
        title: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _config.appTitle,
              style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
            ),
            Text(
              _config.brandHandle,
              textDirection: TextDirection.ltr,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF0F766E)),
            ),
          ],
        ),
        actions: [
          GestureDetector(
            onLongPress: _openAdminDialog,
            child: Tooltip(
              message: 'برای تنظیمات، ۳ ثانیه نگه دارید',
              child: IconButton(
                iconSize: 30,
                icon: const Icon(Icons.settings_outlined),
                onPressed: () {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('برای ورود به تنظیمات پیشرفته، آیکون چرخ‌دنده را چند ثانیه نگه دارید', style: TextStyle(fontSize: 16)),
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          child: Column(
            children: [
              if (_batteryWarning)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 16),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF3C7),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: const Color(0xFFF59E0B), width: 1.5),
                  ),
                  child: InkWell(
                    onTap: () => widget.bridge.requestIgnoreBatteryOptimization(),
                    child: const Row(
                      children: [
                        Icon(Icons.battery_alert_rounded, color: Color(0xFFB45309), size: 32),
                        SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'برای اینکه اتصال قطع نشود، اینجا را بزنید و گزینه «بدون محدودیت» را انتخاب کنید.',
                            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: Color(0xFF78350F)),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: statusColor, width: 2),
                ),
                child: Column(
                  children: [
                    Icon(statusIcon, size: 48, color: statusColor),
                    const SizedBox(height: 10),
                    Text(
                      _humanMessage,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        height: 1.5,
                        color: statusColor,
                      ),
                    ),
                  ],
                ),
              ),

              const Spacer(),

              GestureDetector(
                onTap: _toggleConnection,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  width: 220,
                  height: 220,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: statusColor,
                    boxShadow: [
                      BoxShadow(
                        color: statusColor.withValues(alpha: 0.30),
                        blurRadius: 28,
                        spreadRadius: 4,
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        isConnected || isConnecting ? Icons.stop_rounded : Icons.power_settings_new_rounded,
                        size: 72,
                        color: Colors.white,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        isConnected || isConnecting ? 'قطع اتصال' : 'شروع اتصال',
                        style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: Colors.white),
                      ),
                    ],
                  ),
                ),
              ),

              const Spacer(),

              SizedBox(
                width: double.infinity,
                height: 76,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: isConnected ? const Color(0xFF0284C7) : const Color(0xFF94A3B8),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
                  ),
                  onPressed: isConnected
                      ? () => widget.bridge.openTelegramWithProxy(
                            mode: _activeTransport,
                            socksPort: _config.localPort,
                            mtproto: _activeMtproto,
                            channelUrl: _config.telegramChannelUrl,
                          )
                      : null,
                  icon: const Icon(Icons.send_rounded, size: 32),
                  label: const Text(
                    'باز کردن تلگرام و کانال صبارسانه',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
  }
}
