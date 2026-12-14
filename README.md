# Tashil ERP

نظام إدارة المنتجات والمخزون ونقاط البيع على أجهزة **SUNMI V3** (Android 13 Go)، يعمل Offline-First ويتزامن مع Firebase.

## التقنيات
- Flutter + Riverpod (Clean Architecture, Feature-First)
- Drift (SQLite) قاعدة بيانات محلية
- Firebase (Auth, Firestore, Cloud Functions) للمزامنة — المرحلة 3
- Angular + Material 3 للوحة الإدارة — المرحلة 3

## الهيكل
```
lib/
  core/database/        الجداول، قاعدة البيانات، الـ enums
  core/providers.dart   Riverpod providers
  features/
    products/           الكتالوج والبحث بالباركود والحد الأدنى
    inventory/          StockLedger (المسار الوحيد لتغيير الرصيد) والجرد
    sales/              البيع وإلغاء الفاتورة
    purchases/          استلام البضاعة ومتوسط التكلفة المرجح
    sync/               SyncOutbox وشكل البيانات المرسلة للسحابة
```

## قواعد البيانات
المرجع: [الـ Core schema النهائي](docs/database/core-schema.md) و[القرارات المقفولة](docs/decisions.md). أهم القواعد:
- **الفلوس بالقرش** (integer)، و**الكميات × 1000** (`*Milli` integer)، والنسب basis points. ممنوع `double`.
- كل id هو **ULID** بيتولّد مرة واحدة، وهو نفسه رقم المستند في Firestore.
- المستندات (فواتير، مرتجعات، ورديات…) **ثابتة**: الإلغاء والمرتجع مستند جديد، والمسودة مبتتزامنش.
- المخزون **دفتر حركات** بإشارة، والرصيد projection من السحابة + الحركات المحلية اللي لسه مترفعتش. مفيش `currentStock` على الصنف.
- أي مستند = صفوفه + حركاته المحلية + صف في `sync_outbox` **في Transaction واحدة** في Drift، وبعدين الطباعة.
- رقم الفاتورة: `{prefix الجهاز}-{yyyyMMdd}-{seq}`، والـ seq **مبيرجعش لصفر**.

## التشغيل
```bash
flutter pub get
dart run build_runner build --delete-conflicting-outputs   # بعد أي تعديل في الجداول
flutter test
flutter run
```

## الأمان
الريبو عام. ممنوع رفع `google-services.json` أو مفاتيح service account أو keystore — موجودين في `.gitignore`، وأسرار CI تتحط في GitHub Secrets.

## Docs

- [Core schema (final)](docs/database/core-schema.md) · [Decisions](docs/decisions.md) · [Multi-tenant database plan](docs/database/multi-tenant-plan.md) · [Sync strategy](docs/database/sync-strategy.md) · [ER diagram (DBML)](docs/database/tashil-erp.dbml)
