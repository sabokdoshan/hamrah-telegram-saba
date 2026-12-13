import 'package:flutter/material.dart';
import '../services/proxy_bridge.dart';

class OnboardingScreen extends StatefulWidget {
  final ProxyBridge bridge;
  final VoidCallback onFinished;

  const OnboardingScreen({
    super.key,
    required this.bridge,
    required this.onFinished,
  });

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  int _step = 0;

  final _steps = const [
    (
      icon: Icons.power_settings_new_rounded,
      color: Color(0xFF0F766E),
      title: '۱. دکمه بزرگ وسط صفحه را بزنید',
      desc: 'برای وصل شدن فقط کافی است دکمه وسط صفحه را یک بار لمس کنید و چند ثانیه صبر کنید.',
    ),
    (
      icon: Icons.send_rounded,
      color: Color(0xFF0369A1),
      title: '۲. وارد تلگرام شوید',
      desc: 'وقتی رنگ صفحه سبز شد، دکمه «باز کردن تلگرام» را بزنید تا سریع‌ترین پروکسی روی تلگرام شما فعال شود.',
    ),
    (
      icon: Icons.battery_saver_rounded,
      color: Color(0xFFB45309),
      title: '۳. جلوگیری از قطع شدن در پس‌زمینه',
      desc: 'برای اینکه گوشی شما برنامه را نبندد، دکمه «اجازه فعالیت دائمی» را در پایین بزنید.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final item = _steps[_step];
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              const SizedBox(height: 16),
              Text(
                'همراه تلگرام صبارسانه',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              const SizedBox(height: 4),
              const Text(
                '@saba_rasanehh',
                textDirection: TextDirection.ltr,
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: Color(0xFF0F766E)),
              ),
              const Spacer(),
              Container(
                width: 120,
                height: 120,
                decoration: BoxDecoration(
                  color: item.color.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(item.icon, size: 64, color: item.color),
              ),
              const SizedBox(height: 32),
              Text(
                item.title,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(fontSize: 24),
              ),
              const SizedBox(height: 16),
              Text(
                item.desc,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyLarge?.copyWith(fontSize: 20),
              ),
              const Spacer(),
              if (_step == 2) ...[
                SizedBox(
                  width: double.infinity,
                  height: 64,
                  child: OutlinedButton.icon(
                    onPressed: () => widget.bridge.requestIgnoreBatteryOptimization(),
                    icon: const Icon(Icons.shield_outlined, size: 28),
                    label: const Text('اجازه فعالیت دائمی (پیشنهادی)', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
                  ),
                ),
                const SizedBox(height: 14),
              ],
              SizedBox(
                width: double.infinity,
                height: 68,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF0F766E),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                  ),
                  onPressed: () async {
                    if (_step < _steps.length - 1) {
                      setState(() => _step++);
                    } else {
                      await widget.bridge.markOnboardingDone();
                      widget.onFinished();
                    }
                  },
                  child: Text(
                    _step < _steps.length - 1 ? 'مرحله بعد' : 'شروع استفاده',
                    style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
