# القرارات المقفولة — Tashil ERP

> المرجع لـ Linear TAS2-55 (خطوة 01 · قفل القرارات والمراجع). أي قرار هنا ميتفتحش تاني من غير سبب جديد مكتوب.
> آخر تحديث: 2026-12-14

| # | القرار | المرجع |
|---|---|---|
| 1 | **Offline-first:** الكاشير شغال على Drift (SQLite) على الجهاز. السحابة نسخة ومكان حساب الأرصدة | [sync-strategy](database/sync-strategy.md) |
| 2 | **الجهاز:** SUNMI V3 (Android 13، طابعة حرارية 58mm، باركود بالكاميرا + دعم ماسح Bluetooth keyboard-wedge) | — |
| 3 | **السحابة:** Firebase (Auth، Firestore Native، Cloud Functions، App Check، Crashlytics). مساحة معزولة لكل شركة `/companies/{cid}` | PR #3 · [multi-tenant-plan](database/multi-tenant-plan.md) |
| 4 | **العزل والصلاحيات:** Custom Claims (`cid`, `mid`, `role`, `bids`, `mods`, `pv`) + Security Rules قراءة بس للـ clients. الكتابة كلها من Cloud Functions | [core-schema 1.8 و2.7](database/core-schema.md) |
| 5 | **الـ ids:** ULID بيتولّد مرة واحدة، وهو نفسه رقم المستند في Firestore ومفتاح منع التكرار. مفيش autoincrement ولا Firestore auto-id | [core-schema 1.1](database/core-schema.md) |
| 6 | **الفلوس:** integer بالقرش. **الكميات:** integer × 1000 (`*Milli`). **النسب:** basis points | [core-schema 1.2 و1.3](database/core-schema.md) |
| 7 | **التقريب:** على مستوى السطر، النص بعيد عن الصفر، والإجمالي = مجموع السطور. الأسعار **شاملة الضريبة**، ونسبة الضريبة إعداد عند التاجر يغيّره. إضافة صنف جديد offline مش في v1، والعميل الجديد ينفع offline. المخزن الرئيسي فرع من نوع `warehouse` | [core-schema 1.4](database/core-schema.md) |
| 8 | **المستندات المالية والمخزنية ثابتة:** create فقط. الإلغاء والمرتجع مستند جديد. المسودة مبتتزامنش | [core-schema 1.7](database/core-schema.md) |
| 9 | **المخزون دفتر حركات** (`stockMovements`) بإشارة، والرصيد projection بتحسبه الـ Functions. مفيش رصيد مخزن على الصنف | [core-schema 5](database/core-schema.md) |
| 10 | **المزامنة:** Drift outbox → `syncPush` (callable). Pull بـ cursor لكل collection. الإيصال المطبوع نهائي والسيرفر مبيرفضوش | [sync-strategy](database/sync-strategy.md) |
| 11 | **الموظف:** `members/{memberId}`، وحساب Firebase اختياري. الدخول على الجهاز بـ PIN offline | [core-schema 2.5](database/core-schema.md) |
| 12 | **التصميم:** Material Design 3 في Flutter وفي Angular (Angular Material M3)، خط Cairo، RTL | PR #2 · `docs/design-system.md` |
| 13 | **الطباعة العربي:** الإيصال بيترسم كـ bitmap ويتطبع صورة | TAS2-59 |
| 14 | **التقارير الكبيرة:** `dailySummaries` من Functions، وBigQuery للتحليل | [multi-tenant-plan 3.7](database/multi-tenant-plan.md) |
| 15 | **الأسرار:** ممنوع في الريبو (عام). مفاتيح ETA في Secret Manager | README |
| 16 | **ترتيب البناء:** خطوة بخطوة حسب الـ Roadmap (`TAS2-55` → `TAS2-73` و`TAS2-72`)، والخطوة التالية لا تبدأ قبل إغلاق السابقة | [plan/README](plan/README.md) |

> لإضافة قرار جديد: أضف صفاً جديداً بالجدول بنفس الشكل (الرقم | القرار وسببه | المرجع) وحدّث تاريخ آخر تحديث.
