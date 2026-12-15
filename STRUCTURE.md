# هيكلة مشروع HOT ORDER (Feature-first)

```
hot_order/
├── .github/workflows/deploy.yml
├── supabase/
│   ├── schema.sql
│   └── functions/admin-users/index.ts   # إنشاء الحسابات بمفتاح service_role
├── lib/
│   ├── main.dart
│   ├── app.dart                          # MaterialApp + RTL
│   ├── core/
│   │   ├── config/env.dart               # --dart-define
│   │   ├── theme/app_theme.dart          # #D90429 / #F8F9FA
│   │   ├── router/app_router.dart        # التوجيه حسب الدور
│   │   ├── errors/error_handler.dart     # رسائل عربية + SnackBar
│   │   ├── utils/phone_utils.dart        # 09 -> 9639 ، tel / wa.me
│   │   └── widgets/
│   │       ├── responsive_layout.dart
│   │       ├── order_card.dart
│   │       └── status_chip.dart
│   ├── shared/
│   │   ├── models/{profile,order,order_log}.dart
│   │   └── repositories/{order,profile,ledger}_repository.dart
│   └── features/
│       ├── auth/{providers,screens}/
│       ├── tracking/screens/public_tracking_screen.dart
│       ├── merchant/{screens,widgets}/   # طلباتي، طلب جديد، كشف الحساب
│       ├── driver/{screens,widgets}/     # المهام، المحفظة
│       └── admin/{screens,widgets}/      # الطلبات، التعيين، المستخدمون، التسويات
├── web/
├── android/
├── ios/
└── pubspec.yaml
```

## التشغيل

1. انسخ `pubspec.yaml` و`supabase/` إلى مجلد `hot_order`، ثم نفّذ داخله:
   `flutter create . --platforms=android,ios,web`
2. `flutter pub get`
3. بعد المرحلة 3:
   `flutter run --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...`

ملف `lib/main.dart` الذي ينشئه Flutter مؤقت، وسيُستبدل في المرحلة 3.

## للاتصال والواتساب
- Android: أضف في `AndroidManifest.xml` عناصر `<queries>` لمخططي `tel` و`https`.
- iOS: أضف `tel` و`https` إلى `LSApplicationQueriesSchemes` في `Info.plist`.
