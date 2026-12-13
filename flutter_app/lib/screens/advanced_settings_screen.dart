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
  bool _probingMt = false;
  List<Map<String, dynamic>> _scanResults = [];
  List<Map<String, dynamic>> _mtResults = [];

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

  Future<void> _runMtprotoTest() async {
    setState(() => _probingMt = true);
    final res = await widget.bridge.probeMtprotoProxies(_cfg.mtprotoProxies);
    if (!mounted) return;
    setState(() {
      _mtResults = res;
      _probingMt = false;
    });
  }

  Future<void> _addMtprotoFromPaste() async {
    final controller = TextEditingController();
    final added = await showDialog<List<MtprotoProxyItem>>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('افزودن لینک پروکسی تلگرام'),
        content: TextField(
          controller: controller,
          maxLines: 5,
          decoration: const InputDecoration(
            hintText: 'متن یا لینک https://t.me/proxy?server=... را اینجا Paste کنید',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('انصراف')),
          FilledButton(
            onPressed: () {
              final parsed = MtprotoProxyItem.parseFromText(controller.text);
              Navigator.pop(ctx, parsed);
            },
            child: const Text('افزودن'),
          ),
        ],
      ),
    );
    if (added != null && added.isNotEmpty && mounted) {
      final existing = _cfg.mtprotoProxies.map((e) => '${e.server}:${e.port}').toSet();
      final merged = List<MtprotoProxyItem>.from(_cfg.mtprotoProxies);
      for (final item in added) {
        if (!existing.contains('${item.server}:${item.port}')) {
          merged.insert(0, item);
        }
      }
      setState(() => _cfg = _cfg.copyWith(mtprotoProxies: merged));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${added.length} پروکسی جدید اضافه شد!')),
      );
    }
  }

  Future<void> _scanFamilyQr() async {
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SizedBox(
        height: 420,
        child: MobileScanner(
          onDetect: (capture) async {
            final raw = capture.barcodes.isNotEmpty ? capture.barcodes.first.rawValue : null;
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
          ListTile(
            title: const Text('روش اتصال برنامه'),
            subtitle: const Text('حالت هوشمند ابتدا پروکسی‌های سریع تلگرام و در صورت نیاز تونل کلادفلر را امتحان می‌کند'),
            trailing: DropdownButton<String>(
              value: _cfg.connectionMode,
              items: const [
                DropdownMenuItem(value: 'smart', child: Text('هوشمند (ترکیبی)')),
                DropdownMenuItem(value: 'mtproto', child: Text('فقط MTProto')),
                DropdownMenuItem(value: 'socks5', child: Text('فقط تونل کلادفلر')),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _cfg = _cfg.copyWith(connectionMode: v));
              },
            ),
          ),
          SwitchListTile(
            title: const Text('راهنمای صوتی فارسی'),
            subtitle: const Text('اعلام وضعیت اتصال با صدای ملایم فارسی'),
            value: _cfg.voiceGuidance,
            onChanged: (v) => setState(() => _cfg = _cfg.copyWith(voiceGuidance: v)),
          ),
          const Divider(),
          ListTile(
            title: const Text('پروکسی‌های مستقیم تلگرام (MTProto)'),
            subtitle: Text('تعداد پروکسی‌ها: ${_cfg.mtprotoProxies.length}'),
            trailing: Wrap(
              spacing: 8,
              children: [
                OutlinedButton(
                  onPressed: _addMtprotoFromPaste,
                  child: const Text('افزودن لینک'),
                ),
                FilledButton(
                  onPressed: _probingMt ? null : _runMtprotoTest,
                  child: Text(_probingMt ? 'در حال تست...' : 'تست پینگ'),
                ),
              ],
            ),
          ),
          ..._mtResults.map((row) {
            final reachable = row['reachable'] == true;
            return ListTile(
              dense: true,
              title: Text('${row['server']}:${row['port']}', style: const TextStyle(fontFamily: 'monospace')),
              subtitle: Text((row['label'] ?? '').toString()),
              trailing: Text(
                reachable ? '${row['latencyMs']} ms' : 'قطع',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: reachable ? const Color(0xFF15803D) : const Color(0xFFB91C1C),
                ),
              ),
            );
          }),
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
