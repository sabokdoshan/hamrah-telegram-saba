# همراه تلگرام صبارسانه — راهنمای کامل رایگان (کلادفلر + فلاتر)

## گام ۱: راه‌اندازی رایگان سرور در کلادفلر (بدون کارت اعتباری)
1. وارد سایت `dash.cloudflare.com` شوید و یک حساب رایگان بسازید.
2. از منوی **Workers & Pages** گزینه **Create** و سپس **Create Worker** را بزنید.
3. نام دلخواه بگذارید و روی **Deploy** کلیک کنید، سپس **Edit Code** را بزنید.
4. تمام محتوای فایل `cloudflare-worker/worker.js` را جایگزین کنید و **Deploy** را بزنید.
5. آدرس `https://YOUR-WORKER.workers.dev` شما آماده است (۱۰۰٬۰۰۰ درخواست رایگان در روز).

## گام ۲: قرار دادن فونت فارسی وزیرمتن
فایل‌های `Vazirmatn-Regular.ttf`، `Vazirmatn-Bold.ttf` و `Vazirmatn-ExtraBold.ttf` را از مخزن رسمی رایگان وزیرمتن در پوشه `flutter_app/assets/fonts/` قرار دهید.

## گام ۳: ساخت فایل نصبی اندروید (APK) — رایگان با GitHub یا کامپیوتر شخصی
### روش اول (کاملاً رایگان و بدون نیاز به نصب Android Studio روی سیستم):
1. این پوشه را در یک مخزن رایگان **GitHub** قرار دهید.
2. فایل آماده `.github/workflows/build-apk.yml` به‌صورت خودکار اپلیکیشن را بیلد کرده و فایل `app-release.apk` را در بخش **Actions > Artifacts** برای دانلود آماده می‌کند.

### روش دوم (روی کامپیوتر شخصی):
```bash
cd flutter_app
flutter pub get
flutter build apk --release --split-per-abi --obfuscate --split-debug-info=build/debug-info
```
فایل خروجی کم‌حجم برای اکثر گوشی‌های جدید در مسیر `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk` ساخته می‌شود.
