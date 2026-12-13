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
  String _state = 'disconnected'; // disconnected | connecting | connected | reconnecting
  String _humanMessage = 'الان قطع است — برای وصل شدن دکمه زیر را بزنید';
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
      final previous = _state;
      setState(() {
        _state = event.state;
        _humanMessage = _translateHumanMessage(event.state, event.message);
      });
      if (previous != 'connected' && event.state == 'connected') {
        if (_config.hapticFeedback) HapticFeedback.heavyImpact();
        widget.bridge.speakPersian('اتصال برقرار شد. می‌توانید وارد تلگرام شوید.', enabled: _config.voiceGuidance);
      }
    });
  }

  String _translateHumanMessage(String state, String raw) {
    switch (state) {
      case 'connected':
        return 'وصل شد! همه‌چیز آماده است و سرعت عالی است';
      case 'connecting':
        return 'لطفاً چند ثانیه صبر کنید، در حال پیدا کردن بهترین مسیر...';
      case 'reconnecting':
        return 'در حال تقویت ارتباط، نگران نباشید...';
      default:
        return 'الان قطع است — برای وصل شدن دکمه زیر را بزنید';
    }
  }

  Future<void> _toggleConnection() async {
    if (_config.hapticFeedback) HapticFeedback.mediumImpact();
    if (_state == 'disconnected') {
      setState(() {
        _state = 'connecting';
        _humanMessage = 'لطفاً چند ثانیه صبر کنید، در حال پیدا کردن بهترین مسیر...';
      });
      await widget.bridge.startProxy(_config);
    } else {
      await widget.bridge.stopProxy();
      setState(() {
        _state = 'disconnected';
        _humanMessage = 'الان قطع است — برای وصل شدن دکمه زیر را بزنید';
      });
      widget.bridge.speakPersian('اتصال قطع شد.', enabled: _config.voiceGuidance);
    }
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

              // باکس وضعیت بزرگ با رنگ و آیکون واضح (قابل تشخیص برای همه)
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
                        fontSize: 21,
                        fontWeight: FontWeight.w800,
                        height: 1.5,
                        color: statusColor,
                      ),
                    ),
                  ],
                ),
              ),

              const Spacer(),

              // دکمه اصلی دایره‌ای بسیار بزرگ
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
                        _state == 'disconnected' ? Icons.power_settings_new_rounded : Icons.stop_rounded,
                        size: 72,
                        color: Colors.white,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        _state == 'disconnected' ? 'شروع اتصال' : 'قطع اتصال',
                        style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: Colors.white),
                      ),
                    ],
                  ),
                ),
              ),

              const Spacer(),

              // دکمه بزرگ باز کردن تلگرام
              SizedBox(
                width: double.infinity,
                height: 76,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: isConnected ? const Color(0xFF0284C7) : const Color(0xFF94A3B8),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
                  ),
                  onPressed: isConnected
                      ? () => widget.bridge.openTelegram(_config.localPort, _config.telegramChannelUrl)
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
