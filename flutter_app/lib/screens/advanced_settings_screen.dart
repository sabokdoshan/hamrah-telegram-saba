import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import '../models/proxy_config.dart';
import '../services/proxy_bridge.dart';

class AdvancedSettingsScreen extends StatefulWidget {
  final ProxyBridge bridge;
  final AppProxyConfig initialConfig;

  const AdvancedSettingsScreen({
    super.key,
    required this.bridge,
    required this.initialConfig,
  });

  @override
  State<AdvancedSettingsScreen> createState() => _AdvancedSettingsScreenState();
}

class _AdvancedSettingsScreenState extends State<AdvancedSettingsScreen> {
  late AppProxyConfig _cfg;
  bool _scanningIps = false;
  List<Map<String, dynamic>> _scanResults = [];

  @override
  void initState() {
    super.initState();
    _cfg = widget.initialConfig;
  }

  Future<void> _runIpScan() async {
    setState(() => _scanningIps = true);
    final ips = _cfg.cleanIps.map((e) => e.ip).toList();
    final res = await widget.bridge.scanCleanIps(ips, _cfg.sniHost);
    if (!mounted) return;
    setState(() {
      _scanResults = res;
      _scanningIps = false;
    });
  }

  Future<void> _scanFamilyQr() async {
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SizedBox(
        height: 420,
        child: MobileScanner(
          onDetect: (capture) async {
            final raw = capture.barcodes.firstOrNull?.rawValue;
            if (raw != null && raw.startsWith('cfproxy://')) {
              final parsed = AppProxyConfig.tryParseShareLink(raw);
              if (parsed != null) {
                await widget.bridge.saveConfig(parsed);
                if (mounted) {
                  setState(() => _cfg = parsed);
                  Navigator.pop(ctx);
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('تنظیمات جدید با موفقیت از QR Code وارد شد!')),
                  );
                }
              }
            }
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('تنظیمات پیشرفته مدیر خانواده'),
        actions: [
          IconButton(
            icon: const Icon(Icons.qr_code_scanner_rounded),
            tooltip: 'اسکن QR تنظیمات از پنل وب',
            onPressed: _scanFamilyQr,
          ),
          TextButton(
            onPressed: () async {
              await widget.bridge.saveConfig(_cfg);
              if (mounted) Navigator.pop(context, _cfg);
            },
            child: const Text('ذخیره', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SwitchListTile(
            title: const Text('راهنمای صوتی فارسی'),
            subtitle: const Text('اعلام وضعیت اتصال با صدای ملایم فارسی'),
            value: _cfg.voiceGuidance,
            onChanged: (v) => setState(() => _cfg = AppProxyConfig(
              appTitle: _cfg.appTitle,
              brandHandle: _cfg.brandHandle,
              telegramChannelUrl: _cfg.telegramChannelUrl,
              localPort: _cfg.localPort,
              adminPin: _cfg.adminPin,
              voiceGuidance: v,
              hapticFeedback: _cfg.hapticFeedback,
              heartbeatSeconds: _cfg.heartbeatSeconds,
              sniHost: _cfg.sniHost,
              fragmentEnabled: _cfg.fragmentEnabled,
              fragmentMin: _cfg.fragmentMin,
              fragmentMax: _cfg.fragmentMax,
              workers: _cfg.workers,
              cleanIps: _cfg.cleanIps,
            )),
          ),
          const Divider(),
          ListTile(
            title: const Text('تست واقعی پینگ آی‌پی‌های کلادفلر'),
            subtitle: Text('تعداد آی‌پی‌های لیست: ${_cfg.cleanIps.length}'),
            trailing: FilledButton(
              onPressed: _scanningIps ? null : _runIpScan,
              child: Text(_scanningIps ? 'در حال تست...' : 'اسکن سریع'),
            ),
          ),
          ..._scanResults.map((row) {
            final reachable = row['reachable'] == true;
            return ListTile(
              dense: true,
              title: Text(row['ip'].toString(), style: const TextStyle(fontFamily: 'monospace')),
              subtitle: Text('Jitter: ${row['jitterMs']}ms · Loss: ${row['packetLoss']}%'),
              trailing: Text(
                reachable ? '${row['tlsMs']} ms' : 'قطع',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: reachable ? const Color(0xFF15803D) : const Color(0xFFB91C1C),
                ),
              ),
            );
          }),
        ],
      ),
    );
  }
}
