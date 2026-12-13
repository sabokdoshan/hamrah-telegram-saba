import 'dart:convert';

class WorkerConfig {
  final String id;
  final String label;
  final String url;
  final String token;
  final bool enabled;

  const WorkerConfig({
    required this.id,
    required this.label,
    required this.url,
    required this.token,
    this.enabled = true,
  });

  factory WorkerConfig.fromJson(Map<String, dynamic> json) => WorkerConfig(
        id: (json['id'] ?? DateTime.now().millisecondsSinceEpoch.toString()).toString(),
        label: (json['label'] ?? 'سرور کلادفلر').toString(),
        url: (json['url'] ?? '').toString(),
        token: (json['token'] ?? '').toString(),
        enabled: json['enabled'] != false,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'url': url,
        'token': token,
        'enabled': enabled,
      };
}

class CleanIpItem {
  final String ip;
  final String isp;
  final bool pinned;
  final bool enabled;
  final int? tlsMs;

  const CleanIpItem({
    required this.ip,
    this.isp = 'all',
    this.pinned = false,
    this.enabled = true,
    this.tlsMs,
  });

  factory CleanIpItem.fromJson(Map<String, dynamic> json) => CleanIpItem(
        ip: (json['ip'] ?? '').toString(),
        isp: (json['isp'] ?? 'all').toString(),
        pinned: json['pinned'] == true,
        enabled: json['enabled'] != false,
        tlsMs: json['tlsMs'] is num ? (json['tlsMs'] as num).toInt() : null,
      );

  Map<String, dynamic> toJson() => {
        'ip': ip,
        'isp': isp,
        'pinned': pinned,
        'enabled': enabled,
        'tlsMs': tlsMs,
      };
}

class MtprotoProxyItem {
  final String id;
  final String label;
  final String server;
  final int port;
  final String secret;
  final bool enabled;

  const MtprotoProxyItem({
    required this.id,
    required this.label,
    required this.server,
    required this.port,
    required this.secret,
    this.enabled = true,
  });

  factory MtprotoProxyItem.fromJson(Map<String, dynamic> json) => MtprotoProxyItem(
        id: (json['id'] ?? '${json['server']}:${json['port']}').toString(),
        label: (json['label'] ?? json['server'] ?? 'پروکسی تلگرام').toString(),
        server: (json['server'] ?? '').toString().trim(),
        port: (json['port'] as num?)?.toInt() ?? 443,
        secret: (json['secret'] ?? '').toString().trim(),
        enabled: json['enabled'] != false,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'server': server,
        'port': port,
        'secret': secret,
        'enabled': enabled,
      };

  static List<MtprotoProxyItem> parseFromText(String rawText) {
    final results = <MtprotoProxyItem>[];
    final seen = <String>{};
    final reg = RegExp(r'(?:https?://t.me/proxy?|tg://proxy?)([^s"<>]+)', caseSensitive: false);
    var idx = 1;
    for (final m in reg.allMatches(rawText)) {
      final query = m.group(1) ?? '';
      try {
        final params = Uri.splitQueryString(query);
        final server = (params['server'] ?? '').trim();
        final port = int.tryParse((params['port'] ?? '').trim()) ?? 0;
        final secret = (params['secret'] ?? '').trim();
        if (server.isEmpty || port < 1 || port > 65535 || secret.isEmpty) continue;
        final key = '$server:$port:$secret';
        if (seen.contains(key)) continue;
        seen.add(key);
        results.add(MtprotoProxyItem(
          id: 'mt_${DateTime.now().millisecondsSinceEpoch}_${idx++}',
          label: 'پروکسی $server',
          server: server,
          port: port,
          secret: secret,
          enabled: true,
        ));
      } catch (_) {}
    }
    return results;
  }
}

class AppProxyConfig {
  final String appTitle;
  final String brandHandle;
  final String telegramChannelUrl;
  final String connectionMode; // smart | mtproto | socks5
  final int localPort;
  final String adminPin;
  final bool voiceGuidance;
  final bool hapticFeedback;
  final int heartbeatSeconds;
  final String sniHost;
  final bool fragmentEnabled;
  final int fragmentMin;
  final int fragmentMax;
  final List<WorkerConfig> workers;
  final List<CleanIpItem> cleanIps;
  final List<MtprotoProxyItem> mtprotoProxies;

  const AppProxyConfig({
    required this.appTitle,
    required this.brandHandle,
    required this.telegramChannelUrl,
    required this.connectionMode,
    required this.localPort,
    required this.adminPin,
    required this.voiceGuidance,
    required this.hapticFeedback,
    required this.heartbeatSeconds,
    required this.sniHost,
    required this.fragmentEnabled,
    required this.fragmentMin,
    required this.fragmentMax,
    required this.workers,
    required this.cleanIps,
    required this.mtprotoProxies,
  });

  AppProxyConfig copyWith({
    String? connectionMode,
    bool? voiceGuidance,
    List<MtprotoProxyItem>? mtprotoProxies,
    List<WorkerConfig>? workers,
    List<CleanIpItem>? cleanIps,
  }) =>
      AppProxyConfig(
        appTitle: appTitle,
        brandHandle: brandHandle,
        telegramChannelUrl: telegramChannelUrl,
        connectionMode: connectionMode ?? this.connectionMode,
        localPort: localPort,
        adminPin: adminPin,
        voiceGuidance: voiceGuidance ?? this.voiceGuidance,
        hapticFeedback: hapticFeedback,
        heartbeatSeconds: heartbeatSeconds,
        sniHost: sniHost,
        fragmentEnabled: fragmentEnabled,
        fragmentMin: fragmentMin,
        fragmentMax: fragmentMax,
        workers: workers ?? this.workers,
        cleanIps: cleanIps ?? this.cleanIps,
        mtprotoProxies: mtprotoProxies ?? this.mtprotoProxies,
      );

  factory AppProxyConfig.defaults() {
    final rawWorkers = jsonDecode(r'''[
  {
    "id": "worker-primary",
    "label": "سرور اصلی کلادفلر",
    "url": "https://hamrah-proxy.example.workers.dev",
    "token": "3769ce83-fffe-47be-b46a-bf6114305e2b",
    "enabled": false
  },
  {
    "id": "worker-1797157588738",
    "label": "سرور صبا",
    "url": "https://hamrah-telegram-saba.sabokdoshan.workers.dev",
    "token": "c980292e-704b-4ad7-b7d5-7e353bd7f0ec",
    "enabled": true
  }
]''') as List<dynamic>;
    final rawIps = jsonDecode(r'''[
  {
    "ip": "104.16.132.229",
    "rangeLabel": "104.16.0.0/13",
    "isp": "mci",
    "pinned": false,
    "enabled": true,
    "tlsMs": 357
  },
  {
    "ip": "104.17.147.22",
    "rangeLabel": "104.16.0.0/13",
    "isp": "irancell",
    "pinned": false,
    "enabled": true,
    "tlsMs": 355
  },
  {
    "ip": "104.18.211.45",
    "rangeLabel": "104.16.0.0/13",
    "isp": "mci",
    "pinned": false,
    "enabled": true,
    "tlsMs": 359
  },
  {
    "ip": "104.19.155.12",
    "rangeLabel": "104.16.0.0/13",
    "isp": "fixed",
    "pinned": false,
    "enabled": true,
    "tlsMs": 358
  },
  {
    "ip": "104.21.48.190",
    "rangeLabel": "104.20.0.0/14",
    "isp": "irancell",
    "pinned": false,
    "enabled": true,
    "tlsMs": 360
  },
  {
    "ip": "104.22.14.118",
    "rangeLabel": "104.20.0.0/14",
    "isp": "rightel",
    "pinned": false,
    "enabled": true,
    "tlsMs": null
  },
  {
    "ip": "104.24.98.66",
    "rangeLabel": "104.24.0.0/14",
    "isp": "fixed",
    "pinned": false,
    "enabled": true,
    "tlsMs": null
  },
  {
    "ip": "162.159.135.42",
    "rangeLabel": "162.158.0.0/15",
    "isp": "mci",
    "pinned": false,
    "enabled": true,
    "tlsMs": 350
  },
  {
    "ip": "172.64.155.19",
    "rangeLabel": "172.64.0.0/13",
    "isp": "irancell",
    "pinned": false,
    "enabled": true,
    "tlsMs": 349
  },
  {
    "ip": "172.67.188.74",
    "rangeLabel": "172.64.0.0/13",
    "isp": "rightel",
    "pinned": false,
    "enabled": true,
    "tlsMs": 346
  },
  {
    "ip": "188.114.96.3",
    "rangeLabel": "188.114.96.0/20",
    "isp": "fixed",
    "pinned": false,
    "enabled": true,
    "tlsMs": 351
  },
  {
    "ip": "188.114.97.7",
    "rangeLabel": "188.114.96.0/20",
    "isp": "mci",
    "pinned": false,
    "enabled": true,
    "tlsMs": 351
  }
]''') as List<dynamic>;
    final rawMtproto = jsonDecode(r'''[
  {
    "id": "mtproto-de-1",
    "label": "آلمان پرسرعت (Fake-TLS)",
    "server": "85.133.196.25",
    "port": 8443,
    "secret": "EERighJJvXrFGRMCIMJdCQ",
    "enabled": true
  }
]''') as List<dynamic>;
    return AppProxyConfig(
      appTitle: 'همراه تلگرام صبارسانه',
      brandHandle: '@saba_rasanehh',
      telegramChannelUrl: 'https://t.me/saba_rasanehh',
      connectionMode: 'smart',
      localPort: 10808,
      adminPin: '1390',
      voiceGuidance: true,
      hapticFeedback: true,
      heartbeatSeconds: 15,
      sniHost: 'cloudflare.com',
      fragmentEnabled: true,
      fragmentMin: 24,
      fragmentMax: 56,
      workers: rawWorkers.map((e) => WorkerConfig.fromJson(e as Map<String, dynamic>)).toList(),
      cleanIps: rawIps.map((e) => CleanIpItem.fromJson(e as Map<String, dynamic>)).toList(),
      mtprotoProxies: rawMtproto.map((e) => MtprotoProxyItem.fromJson(e as Map<String, dynamic>)).toList(),
    );
  }

  String toNativeJsonString() => jsonEncode({
        'port': localPort,
        'heartbeat': heartbeatSeconds,
        'sni': sniHost,
        'fragment': {
          'enabled': fragmentEnabled,
          'lengthMin': fragmentMin,
          'lengthMax': fragmentMax,
        },
        'workers': workers.where((w) => w.enabled).map((w) => w.toJson()).toList(),
        'ips': cleanIps.where((i) => i.enabled).map((i) => i.toJson()).toList(),
      });

  static AppProxyConfig? tryParseShareLink(String link) {
    try {
      final clean = link.trim().replaceFirst('cfproxy://', '');
      final decoded = utf8.decode(base64Decode(clean));
      final map = jsonDecode(decoded) as Map<String, dynamic>;
      final frag = (map['fragment'] ?? {}) as Map<String, dynamic>;
      final wList = (map['workers'] as List<dynamic>? ?? [])
          .map((e) => WorkerConfig.fromJson(e as Map<String, dynamic>))
          .toList();
      final iList = (map['ips'] as List<dynamic>? ?? [])
          .map((e) => CleanIpItem.fromJson(e as Map<String, dynamic>))
          .toList();
      final mList = (map['mtproto'] as List<dynamic>? ?? [])
          .map((e) => MtprotoProxyItem.fromJson(e as Map<String, dynamic>))
          .toList();
      return AppProxyConfig(
        appTitle: (map['appTitle'] ?? 'همراه تلگرام صبارسانه').toString(),
        brandHandle: (map['brandHandle'] ?? '@saba_rasanehh').toString(),
        telegramChannelUrl: (map['telegramChannelUrl'] ?? 'https://t.me/saba_rasanehh').toString(),
        connectionMode: (map['mode'] ?? 'smart').toString(),
        localPort: (map['port'] as num?)?.toInt() ?? 10808,
        adminPin: (map['pin'] ?? '1390').toString(),
        voiceGuidance: map['voice'] != false,
        hapticFeedback: map['haptic'] != false,
        heartbeatSeconds: (map['heartbeat'] as num?)?.toInt() ?? 15,
        sniHost: (map['sni'] ?? 'cloudflare.com').toString(),
        fragmentEnabled: frag['enabled'] != false,
        fragmentMin: (frag['lengthMin'] as num?)?.toInt() ?? 24,
        fragmentMax: (frag['lengthMax'] as num?)?.toInt() ?? 56,
        workers: wList,
        cleanIps: iList,
        mtprotoProxies: mList.isNotEmpty ? mList : AppProxyConfig.defaults().mtprotoProxies,
      );
    } catch (_) {
      return null;
    }
  }
}
