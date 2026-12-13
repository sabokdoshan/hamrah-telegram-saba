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

class AppProxyConfig {
  final String appTitle;
  final String brandHandle;
  final String telegramChannelUrl;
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

  const AppProxyConfig({
    required this.appTitle,
    required this.brandHandle,
    required this.telegramChannelUrl,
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
  });

  factory AppProxyConfig.defaults() {
    final rawWorkers = jsonDecode('''[
  {
    "id": "worker-primary",
    "label": "سرور اصلی کلادفلر",
    "url": "https://hamrah-proxy.example.workers.dev",
    "token": "3769ce83-fffe-47be-b46a-bf6114305e2b",
    "enabled": true
  },
  {
    "id": "worker-1797157588738",
    "label": "سرور صبا",
    "url": "https://hamrah-telegram-saba.sabokdoshan.workers.dev",
    "token": "c980292e-704b-4ad7-b7d5-7e353bd7f0ec",
    "enabled": true
  }
]''') as List<dynamic>;
    final rawIps = jsonDecode('''[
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
    return AppProxyConfig(
      appTitle: 'همراه تلگرام صبارسانه',
      brandHandle: '@saba_rasanehh',
      telegramChannelUrl: 'https://t.me/saba_rasanehh',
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
      return AppProxyConfig(
        appTitle: (map['appTitle'] ?? 'همراه تلگرام صبارسانه').toString(),
        brandHandle: (map['brandHandle'] ?? '@saba_rasanehh').toString(),
        telegramChannelUrl: (map['telegramChannelUrl'] ?? 'https://t.me/saba_rasanehh').toString(),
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
      );
    } catch (_) {
      return null;
    }
  }
}
