> **Historical source (exported from the owner's Google Drive folder "Tashil ERP" on 2026-12-14).**
> Kept for context only. Where it disagrees with `docs/database/core-schema.md`, `docs/decisions.md` or `docs/design-system.md`, those win.

# مقارنة نظام MC-POS مع احتياجات Tashil ERP

## نظرة عامة
MC-POS من Mycodlabs — نظام POS متخصص لأجهزة SUNMI بشكل صريح.

## الميزات المطلوبة

| الميزة | الدعم | التفاصيل |
|--------|------|--------|
| إدارة المنتجات | ✅ قوي | باركود، تصنيفات، أسعار |
| استلام بضاعة (Goods Receipt) | ✅ كامل | Purchase Orders + Goods Receipt + تكلفة |
| المخزون والأرصدة | ✅ متقدم | Ledger كامل، دفعات، تاريخ انتهاء، مخازن متعددة |
| نظام البيع والفواتير | ✅ | فواتير ضريبية، خصومات، مرتجعات |
| Offline-First | ✅ ممتاز | يشتغل كاملاً بدون إنترنت ويزامن لاحقاً |
| دعم SUNMI والطابعة المدمجة | ✅ صريح | V2, V2s, V2 PRO, V3, T2, T3, D3 |
| العربية | ✅ | يدعم الفواتير العربية |

## الخلاصة
من أقوى الأنظمة المتخصصة في SUNMI ويغطي كل احتياجاتك تقريباً.
