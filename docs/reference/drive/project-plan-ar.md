> **Historical source (exported from the owner's Google Drive folder "Tashil ERP" on 2026-12-14).**
> Kept for context only. Where it disagrees with `docs/database/core-schema.md`, `docs/decisions.md` or `docs/design-system.md`, those win.

# **دليل وخطة بناء نظام إدارة المنتجات والمخزون ونقاط البيع (Tashil ERP \- SUNMI POS)**

المواصفات الفنية والمرجع التنفيذي لبناء المنظومة على أجهزة SUNMI باستخدام حزمة تقنيات Google.

# **1\. الرؤية المعمارية والربط مع منظومة Google**

بدلاً من التعامل مع المزامنة السحابية كمرحلة ثانوية متأخرة، يعتمد النظام على معمارية هجينة (Offline-First \+ Cloud Sync) تضمن استمرارية العمل الميداني حتى عند انقطاع الإنترنت مع مركزية البيانات للإدارة:

* **على جهاز SUNMI (تطبيق Flutter المحمول):**  
  * **Drift (SQLite):** يمثل قاعدة البيانات الأساسية للعمل اليومي السريع (البيع، استلام البضاعة، قراءة الباركود، والطباعة الحرارية) دون الاعتماد على الشبكة.  
  * **جدول Outbox محلي:** يسجل كافة العمليات المكتملة (`SALE`, `PURCHASE`, `STOCK_MOVEMENT`) مع حالة المزامنة (`pending` / `synced`) والطابع الزمني (`updatedAt`) لتفادي أي تعارض أو فقدان للبيانات عند عودة الاتصال.  
  * **التكامل المادي (Hardware Integration):** استخدام حزمة `sunmi_printer_plus` للطباعة الحرارية المباشرة (58mm / 80mm) مع تحويل الفواتير العربية إلى صور (Bitmap) لضمان دقة الحروف العربية، واستخدام `mobile_scanner` أو حزم SUNMI المدمجة لقراءة الباركود.  
* **في السحابة (Firebase / Google Cloud):**  
  * **Cloud Firestore / Cloud Functions:** لاستقبال الحركات المزامَنة من الفروع ونقاط البيع، وتجميع التقارير اللحظية، وإدارة الصلاحيات والمستخدمين (كاشير، أمين مخزن، مدير فرع، إدارة عليا).  
* **لوحة الإدارة المركزية (Angular Web Dashboard):**  
  * واجهة إدارية متكاملة لتعريف الأصناف، تعديل الأسعار، متابعة أرصدة الفروع، مراجعة حركات المخزون، واستخرج التقارير المالية والتشغيلية دون إثقال شاشة الكاشير على جهاز SUNMI.

# **2\. التقنيات المقترحة (Tech Stack)**

| الطبقة التشغيلية | التقنية المستهدفة | الدور الوظيفي |
| ----: | ----- | ----- |
| **تطبيق الكاشير والمخزن** | Flutter \+ Dart | تطوير الواجهات بهيكلية Clean Architecture \+ Feature-First |
| **قاعدة البيانات المحلية** | Drift (SQLite) | إدارة البيانات المحلية مع دعم Transactions و Micro-Streams |
| **إدارة الحالة** | Riverpod / BLoC | التحكم في تدفق البيانات وحالة الواجهات بشكل منعزل |
| **الطباعة الحرارية** | `sunmi_printer_plus` | طباعة الإيصالات العربية عبر التصدير لصور Bitmap |
| **قراءة الباركود** | `mobile_scanner` / SUNMI SDK | التقاط الأكواد بسرعة عالية عبر الكاميرا أو الماسح المدمج |
| **السحابة والمزامنة** | Firebase Platform | Authentication, Cloud Firestore, Cloud Functions |
| **لوحة التحكم الإدارية** | Angular \+ Material 3 | إدارة النظام المركزي، الأصناف، التقارير والافتراضيات |

# **3\. تصميم قاعدة البيانات المحلية (Drift Schema) والتحسينات الجوهرية**

يعتمد التصميم على الفصل بين الرصيد اللحظي وسجل التدقيق التاريخي، مع جاهزية كاملة للمزامنة السحابية من اليوم الأول:

1. **تتبع المزامنة ومنع التكرار:** إضافة حقول `localUuid` (معرّف فريد عالمياً لكل سجل)، `syncStatus` (`pending`, `synced`, `failed`)، `syncedAt`، و`updatedAt` في الجداول الأساسية (`Products`, `StockMovements`, `Sales`, `Purchases`).  
2. **دقة الأرصدة (Atomic Transactions):** تحديث `currentStock` في جدول المنتجات وتسجيل حركة في `StockMovements` وإضافة سجل في `SyncOutbox` داخل Transaction واحدة في قاعدة البيانات لضمان عدم حدوث أي تضارب.  
3. **اللقطات التاريخية (Snapshots):** حفظ اسم المنتج وسعر البيع وسعر التكلفة وقت الفاتورة داخل `SaleItems` حتى لا تتأثر الفواتير القديمة عند تعديل أسعار المنتجات مستقبلاً.  
4. **سلامة سجل التدقيق (Audit Trail):** عدم حذف الفواتير أو الحركات يدوياً، بل استخدام حالات مثل `completed` و`cancelled` مع تسجيل حركة عكسية (`RETURN` أو `ADJUST`).

## **الجداول الأساسية في النظام**

* **Categories (الفئات):**  
  * `id`, `localUuid`, `name`, `description`, `updatedAt`, `syncStatus`  
* **Products (المنتجات):**  
  * `id`, `localUuid`, `barcode`, `name`, `nameAr`, `categoryId`, `costPrice`, `sellingPrice`, `currentStock`, `minStock`, `unit`, `isActive`, `updatedAt`, `syncStatus`  
* **StockMovements (حركات المخزون):**  
  * `id`, `localUuid`, `productId`, `type` (`IN`, `OUT`, `ADJUST`), `quantity`, `unitCost`, `referenceType` (`SALE`, `PURCHASE`, `ADJUST`, `RETURN`), `referenceId`, `note`, `createdAt`, `syncStatus`  
* **Sales & SaleItems (المبيعات وبنود الفواتير):**  
  * `id`, `localUuid`, `invoiceNumber`, `date`, `subTotal`, `discount`, `tax`, `total`, `paymentMethod`, `status`, `customerName`, `syncStatus` \+ بنود الفاتورة مع `productName` و`costPrice` كـ Snapshot.  
* **Purchases & PurchaseItems (استلام البضاعة والمشتريات):**  
  * `id`, `localUuid`, `referenceNumber`, `date`, `supplierName`, `total`, `notes`, `syncStatus` \+ بنود الاستلام.  
* **SyncOutbox (طابور المزامنة السحابية):**  
  * `id`, `entityType`, `entityUuid`, `operation` (`CREATE`, `UPDATE`), `payloadJson`, `status`, `retryCount`, `createdAt`

# **4\. خارطة التنفيذ العملية (مرحلة بمرحلة)**

## **المرحلة الأولى: النواة المحلية والطباعة (الأولوية القصوى)**

1. إنشاء مشروع Flutter بهيكلة Feature-First:  
   * `products`  
   * `inventory`  
   * `sales`  
   * `invoices`  
   * `reports`  
   * `sync`  
2. بناء جداول Drift متضمنة حقول المزامنة (`localUuid`, `syncStatus`, `updatedAt`) من اليوم الأول لتجنب إعادة هيكلة الجداول لاحقاً.  
3. اختبار الطباعة الحرارية العربية على جهاز SUNMI مبكراً عبر تحويل تصميم الفاتورة إلى صورة (Bitmap) لضبط مقاس الورق (58mm / 80mm) ووضوح الخط العربي.

## **المرحلة الثانية: دورة البيع واستلام البضاعة (Core Transactions)**

1. بناء شاشة البيع السريعة (POS) مع دعم قراءة الباركود وتنفيذ عملية البيع (إنشاء الفاتورة \+ خصم المخزون \+ تسجيل حركة `OUT` \+ إضافة سجل في `SyncOutbox`) داخل Transaction واحدة.  
2. بناء شاشة استلام البضاعة (`Purchases`) لزيادة المخزون وتسجيل حركة `IN` وتحديث التكلفة.  
3. بناء شاشة الأرصدة والتنبيهات للأصناف التي وصلت للحد الأدنى (`minStock`) وتقارير المبيعات اليومية.

## **المرحلة الثالثة: الربط السحابي ولوحة الإدارة (Firebase \+ Angular)**

1. تفعيل خدمة المزامنة الخلفية (Background Sync Worker) لرفع السجلات المعلقة في `SyncOutbox` إلى Cloud Firestore واستقبال تحديثات الأصناف والأسعار.  
2. ربط لوحة تحكم Angular لمتابعة الفروع، إدارة الكتالوج المركزي، ومراقبة التقارير المالية.

# **5\. الخطوة التنفيذية القادمة**

البدء بكتابة الكود الفعلي لطبقة قاعدة البيانات في Drift (الجداول \+ الـ DAOs \+ خدمة الـ Transaction الموحدة للبيع واستلام البضاعة والمزامنة) لاختبارها مباشرة على جهاز SUNMI.