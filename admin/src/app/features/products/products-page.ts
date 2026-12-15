import {
  ChangeDetectionStrategy,
  Component,
  computed,
  effect,
  inject,
  signal,
  untracked,
} from '@angular/core';
import { AbstractControl, FormBuilder, ReactiveFormsModule, ValidationErrors, Validators } from '@angular/forms';
import { MatButtonModule } from '@angular/material/button';
import { MatCardModule } from '@angular/material/card';
import { MatChipsModule } from '@angular/material/chips';
import { MatFormFieldModule } from '@angular/material/form-field';
import { MatInputModule } from '@angular/material/input';
import { MatProgressBarModule } from '@angular/material/progress-bar';
import { MatSelectModule } from '@angular/material/select';
import { MatSlideToggleModule } from '@angular/material/slide-toggle';
import { MatTabsModule } from '@angular/material/tabs';
import { FIREBASE_GATEWAY } from '../../core/firebase/firebase-gateway';
import {
  CategorySummary,
  ProductBarcodeSummary,
  ProductBranchPriceSummary,
  ProductSummary,
  ProductUnitOption,
  UnitSummary,
} from '../../core/models/admin.models';
import { TenantContextService } from '../../core/tenant/tenant-context.service';
import { mapCallableErrorMessage } from '../../core/utils/callable-errors';
import {
  formatBasisPointsForInput,
  formatMilli,
  formatPiastres,
  formatPiastresForInput,
  parseBasisPoints,
  parseMilli,
  parsePiastres,
} from '../../core/utils/money';
import {
  CsvParseResult,
  parseProductsCsv,
  PRODUCTS_CSV_TEMPLATE,
} from '../../core/utils/products-csv';
import { nextUlid } from '../../core/utils/ulid';

function piastresValidator(control: AbstractControl<string>): ValidationErrors | null {
  return parsePiastres(control.value) === null ? { invalidPiastres: true } : null;
}

function optionalPiastresValidator(control: AbstractControl<string>): ValidationErrors | null {
  const trimmed = control.value.trim();
  if (trimmed.length === 0) {
    return null;
  }
  return parsePiastres(trimmed) === null ? { invalidPiastres: true } : null;
}

function optionalBasisPointsValidator(control: AbstractControl<string>): ValidationErrors | null {
  const trimmed = control.value.trim();
  if (trimmed.length === 0) {
    return null;
  }
  return parseBasisPoints(trimmed) === null ? { invalidBasisPoints: true } : null;
}

function milliValidator(control: AbstractControl<string>): ValidationErrors | null {
  return parseMilli(control.value) === null ? { invalidMilli: true } : null;
}

function positiveMilliValidator(control: AbstractControl<string>): ValidationErrors | null {
  const parsed = parseMilli(control.value);
  return parsed === null || parsed <= 0 ? { invalidPositiveMilli: true } : null;
}

function nullableTrimmed(value: string): string | null {
  const trimmed = value.trim();
  return trimmed.length > 0 ? trimmed : null;
}

@Component({
  selector: 'tashil-products-page',
  imports: [
    ReactiveFormsModule,
    MatButtonModule,
    MatCardModule,
    MatChipsModule,
    MatFormFieldModule,
    MatInputModule,
    MatProgressBarModule,
    MatSelectModule,
    MatSlideToggleModule,
    MatTabsModule,
  ],
  templateUrl: './products-page.html',
  styleUrl: './products-page.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class ProductsPageComponent {
  private readonly fb = inject(FormBuilder);
  private readonly gateway = inject(FIREBASE_GATEWAY);
  protected readonly tenant = inject(TenantContextService);

  protected readonly products = signal<readonly ProductSummary[]>([]);
  protected readonly categories = signal<readonly CategorySummary[]>([]);
  protected readonly units = signal<readonly UnitSummary[]>([]);
  protected readonly barcodes = signal<readonly ProductBarcodeSummary[]>([]);
  protected readonly branchPrices = signal<readonly ProductBranchPriceSummary[]>([]);
  protected readonly productUnits = signal<readonly ProductUnitOption[]>([]);

  protected readonly searchQuery = signal('');
  protected readonly loading = signal(false);
  protected readonly savingProduct = signal(false);
  protected readonly savingBarcode = signal(false);
  protected readonly savingBranchPrice = signal(false);
  protected readonly savingCategory = signal(false);
  protected readonly savingUnit = signal(false);
  protected readonly importingCsv = signal(false);
  protected readonly csvImportProgress = signal<{ current: number; total: number } | null>(null);

  protected readonly canEditCatalog = computed(() =>
    this.tenant.hasAnyPermission(['products.edit']),
  );
  protected readonly canChangePrices = computed(() =>
    this.tenant.hasAnyPermission(['products.price_change']),
  );

  protected readonly csvText = signal('');
  protected readonly csvPreview = signal<CsvParseResult | null>(null);

  protected readonly editingProductId = signal<string | null>(null);
  protected readonly editingCategoryId = signal<string | null>(null);
  protected readonly editingUnitId = signal<string | null>(null);
  protected readonly selectedBranchPriceProductId = signal<string | null>(null);

  protected readonly statusMessage = signal<string | null>(null);
  protected readonly errorMessage = signal<string | null>(null);

  protected readonly categoryNames = computed<ReadonlyMap<string, string>>(() => {
    const map = new Map<string, string>();
    for (const cat of this.categories()) {
      map.set(cat.id, cat.name);
    }
    return map;
  });

  protected readonly unitNames = computed<ReadonlyMap<string, string>>(() => {
    const map = new Map<string, string>();
    for (const unit of this.units()) {
      map.set(unit.id, unit.name);
    }
    return map;
  });

  protected readonly barcodesByProduct = computed<
    ReadonlyMap<string, readonly ProductBarcodeSummary[]>
  >(() => {
    const map = new Map<string, ProductBarcodeSummary[]>();
    for (const item of this.barcodes()) {
      const existing = map.get(item.productId) ?? [];
      existing.push(item);
      map.set(item.productId, existing);
    }
    return map;
  });

  protected readonly editingProductUnits = computed<readonly ProductUnitOption[]>(() =>
    this.productUnits(),
  );

  protected readonly filteredProducts = computed<readonly ProductSummary[]>(() => {
    const q = this.searchQuery().trim().toLowerCase();
    const list = this.products();
    if (!q) {
      return list;
    }
    const barcodeMap = this.barcodesByProduct();
    return list.filter((product) => {
      if (
        product.name.toLowerCase().includes(q) ||
        (product.nameEn && product.nameEn.toLowerCase().includes(q)) ||
        (product.sku && product.sku.toLowerCase().includes(q))
      ) {
        return true;
      }
      const productBarcodes = barcodeMap.get(product.id) ?? [];
      return productBarcodes.some((b) => b.barcode.toLowerCase().includes(q));
    });
  });

  protected readonly selectedProductForBranchPricing = computed<ProductSummary | null>(() => {
    const id = this.selectedBranchPriceProductId();
    if (!id) {
      return null;
    }
    return this.products().find((p) => p.id === id) ?? null;
  });

  protected readonly branchPricesForSelectedProduct = computed<
    readonly ProductBranchPriceSummary[]
  >(() => {
    const id = this.selectedBranchPriceProductId();
    if (!id) {
      return [];
    }
    return this.branchPrices().filter((bp) => bp.productId === id);
  });

  protected readonly productForm = this.fb.nonNullable.group({
    name: ['', [Validators.required, Validators.maxLength(200)]],
    nameEn: ['', [Validators.maxLength(200)]],
    categoryId: [''],
    baseUnitId: ['', [Validators.required]],
    sku: ['', [Validators.maxLength(64)]],
    sellingPriceText: ['0.00', [Validators.required, piastresValidator]],
    vatPercentText: ['', [optionalBasisPointsValidator]],
    minStockText: ['0', [Validators.required, milliValidator]],
    etaItemType: ['', [Validators.maxLength(32)]],
    etaItemCode: ['', [Validators.maxLength(64)]],
    etaTaxType: ['', [Validators.maxLength(32)]],
    etaTaxSubtype: ['', [Validators.maxLength(32)]],
    trackStock: [true],
    allowNegativeStock: [true],
    isWeighed: [false],
    isActive: [true],
  });

  protected readonly packagingUnitForm = this.fb.nonNullable.group({
    name: ['', [Validators.required, Validators.maxLength(80)]],
    factorMilliText: ['12', [Validators.required, positiveMilliValidator]],
    sellingPriceText: ['', [optionalPiastresValidator]],
    isDefaultSale: [false],
    isDefaultPurchase: [false],
  });

  protected readonly barcodeForm = this.fb.nonNullable.group({
    barcode: ['', [Validators.required, Validators.maxLength(64)]],
    productUnitId: [''],
  });

  protected readonly branchPriceForm = this.fb.nonNullable.group({
    branchId: ['', [Validators.required]],
    productUnitId: [''],
    sellingPriceText: ['0.00', [Validators.required, piastresValidator]],
  });

  protected readonly categoryForm = this.fb.nonNullable.group({
    name: ['', [Validators.required, Validators.maxLength(120)]],
    parentId: [''],
    sortOrder: [0, [Validators.required, Validators.min(0)]],
    isActive: [true],
  });

  protected readonly unitForm = this.fb.nonNullable.group({
    name: ['', [Validators.required, Validators.maxLength(80)]],
    etaUnitCode: ['', [Validators.maxLength(20)]],
    decimals: [0, [Validators.required, Validators.min(0), Validators.max(3)]],
  });

  constructor() {
    effect(() => {
      const companyId = this.tenant.selectedCompanyId();
      if (!companyId) {
        untracked(() => this.clearCatalog());
        return;
      }
      void untracked(() => this.loadCatalog(companyId));
    });
  }

  protected formatPrice(piastres: number): string {
    return formatPiastres(piastres);
  }

  protected formatFactor(factorMilli: number): string {
    return formatMilli(factorMilli);
  }

  protected previewProductPiastres(): number | null {
    return parsePiastres(this.productForm.controls.sellingPriceText.value);
  }

  protected branchName(branchId: string): string {
    return this.tenant.branches().find((b) => b.id === branchId)?.name ?? branchId;
  }

  protected productUnitLabel(product: ProductSummary, productUnitId: string | null): string {
    if (!productUnitId) {
      return 'الوحدة الأساسية';
    }
    return product.units.find((u) => u.id === productUnitId)?.name ?? productUnitId;
  }

  protected async refresh(): Promise<void> {
    const companyId = this.tenant.selectedCompanyId();
    if (companyId) {
      await this.loadCatalog(companyId);
    }
  }

  protected editProduct(product: ProductSummary): void {
    this.editingProductId.set(product.id);
    this.selectedBranchPriceProductId.set(product.id);
    this.productUnits.set([...product.units]);
    this.productForm.reset({
      name: product.name,
      nameEn: product.nameEn ?? '',
      categoryId: product.categoryId ?? '',
      baseUnitId: product.baseUnitId,
      sku: product.sku ?? '',
      sellingPriceText: formatPiastresForInput(product.sellingPrice),
      vatPercentText:
        product.vatRateBp !== null ? formatBasisPointsForInput(product.vatRateBp) : '',
      minStockText: formatMilli(product.minStockMilli),
      etaItemType: product.etaItemType ?? '',
      etaItemCode: product.etaItemCode ?? '',
      etaTaxType: product.etaTaxType ?? '',
      etaTaxSubtype: product.etaTaxSubtype ?? '',
      trackStock: product.trackStock,
      allowNegativeStock: product.allowNegativeStock,
      isWeighed: product.isWeighed,
      isActive: product.isActive,
    });
    this.barcodeForm.reset({ barcode: '', productUnitId: '' });
    const defaultBranchId =
      this.tenant.selectedBranchId() !== 'all' && this.tenant.selectedBranchId()
        ? this.tenant.selectedBranchId()
        : (this.tenant.branches()[0]?.id ?? '');
    this.branchPriceForm.reset({
      branchId: defaultBranchId,
      productUnitId: '',
      sellingPriceText: formatPiastresForInput(product.sellingPrice),
    });
    this.errorMessage.set(null);
    this.statusMessage.set(null);
  }

  protected resetProductForm(): void {
    this.editingProductId.set(null);
    this.productUnits.set([]);
    this.productForm.reset({
      name: '',
      nameEn: '',
      categoryId: '',
      baseUnitId: this.units()[0]?.id ?? '',
      sku: '',
      sellingPriceText: '0.00',
      vatPercentText: '',
      minStockText: '0',
      etaItemType: '',
      etaItemCode: '',
      etaTaxType: '',
      etaTaxSubtype: '',
      trackStock: true,
      allowNegativeStock: true,
      isWeighed: false,
      isActive: true,
    });
  }

  protected addPackagingUnit(): void {
    this.packagingUnitForm.markAllAsTouched();
    if (this.packagingUnitForm.invalid) {
      return;
    }

    const raw = this.packagingUnitForm.getRawValue();
    const name = raw.name.trim();
    const factorMilli = parseMilli(raw.factorMilliText);
    const priceTrimmed = raw.sellingPriceText.trim();
    const sellingPrice = priceTrimmed.length === 0 ? null : parsePiastres(priceTrimmed);

    if (factorMilli === null || factorMilli <= 0 || (priceTrimmed.length > 0 && sellingPrice === null)) {
      this.errorMessage.set('بيانات وحدة التعبئة غير صالحة.');
      return;
    }

    const normalizedName = name.toLowerCase();
    if (this.productUnits().some((u) => u.name.trim().toLowerCase() === normalizedName)) {
      this.errorMessage.set(`وحدة التعبئة "${name}" مضافة بالفعل لهذا المنتج.`);
      return;
    }

    const nextUnit: ProductUnitOption = {
      id: nextUlid(),
      name,
      factorMilli,
      sellingPrice,
      isDefaultSale: raw.isDefaultSale,
      isDefaultPurchase: raw.isDefaultPurchase,
    };

    this.productUnits.update((list) => [...list, nextUnit]);
    this.packagingUnitForm.reset({
      name: '',
      factorMilliText: '12',
      sellingPriceText: '',
      isDefaultSale: false,
      isDefaultPurchase: false,
    });
    this.errorMessage.set(null);
  }

  protected removePackagingUnit(unitId: string): void {
    const productId = this.editingProductId();
    const hasBarcodeRef = this.barcodes().some(
      (b) => b.productUnitId === unitId && (!productId || b.productId === productId),
    );
    const hasPriceRef = this.branchPrices().some(
      (bp) => bp.productUnitId === unitId && (!productId || bp.productId === productId),
    );
    if (hasBarcodeRef || hasPriceRef) {
      this.errorMessage.set(
        'لا يمكن إزالة وحدة التعبئة لوجود باركود أو سعر فرع مرتبط بها. أزل الربط أولاً.',
      );
      return;
    }
    this.productUnits.update((list) => list.filter((u) => u.id !== unitId));
  }

  protected async saveProduct(): Promise<void> {
    if (this.savingProduct()) {
      return;
    }
    this.productForm.markAllAsTouched();
    if (this.productForm.invalid) {
      return;
    }

    const companyId = this.tenant.selectedCompanyId();
    if (!companyId) {
      return;
    }

    const raw = this.productForm.getRawValue();
    const sellingPrice = parsePiastres(raw.sellingPriceText);
    const minStockMilli = parseMilli(raw.minStockText);
    const vatTrimmed = raw.vatPercentText.trim();
    const vatRateBp = vatTrimmed.length === 0 ? null : parseBasisPoints(vatTrimmed);

    if (
      sellingPrice === null ||
      minStockMilli === null ||
      (vatTrimmed.length > 0 && vatRateBp === null)
    ) {
      this.errorMessage.set('صيغة السعر أو الضريبة أو الحد الأدنى للمخزون غير صالحة.');
      return;
    }

    const editingId = this.editingProductId();
    const existing = editingId ? this.products().find((p) => p.id === editingId) : undefined;
    const targetId = editingId ?? nextUlid();

    this.savingProduct.set(true);
    this.errorMessage.set(null);
    this.statusMessage.set(null);

    try {
      await this.gateway.upsertMaster({
        collection: 'products',
        id: targetId,
        ...(existing ? { expectedRevision: existing.revision } : {}),
        data: {
          name: raw.name.trim(),
          nameEn: nullableTrimmed(raw.nameEn),
          categoryId: nullableTrimmed(raw.categoryId),
          baseUnitId: raw.baseUnitId,
          sku: nullableTrimmed(raw.sku),
          sellingPrice,
          vatRateBp,
          etaItemType: nullableTrimmed(raw.etaItemType),
          etaItemCode: nullableTrimmed(raw.etaItemCode),
          etaTaxType: nullableTrimmed(raw.etaTaxType),
          etaTaxSubtype: nullableTrimmed(raw.etaTaxSubtype),
          minStockMilli,
          trackStock: raw.trackStock,
          allowNegativeStock: raw.allowNegativeStock,
          isWeighed: raw.isWeighed,
          isActive: raw.isActive,
          units: this.productUnits().map((u) => ({ ...u })),
        },
      });
      await this.loadCatalog(companyId);
      this.resetProductForm();
      this.statusMessage.set(
        editingId
          ? `تم تحديث المنتج بسعر ${formatPiastres(sellingPrice)} (${sellingPrice} قرش).`
          : `تمت إضافة المنتج بسعر ${formatPiastres(sellingPrice)} (${sellingPrice} قرش).`,
      );
    } catch (error) {
      this.errorMessage.set(mapCallableErrorMessage(error));
    } finally {
      this.savingProduct.set(false);
    }
  }

  protected async archiveProduct(product: ProductSummary): Promise<void> {
    const companyId = this.tenant.selectedCompanyId();
    if (!companyId) {
      return;
    }
    this.errorMessage.set(null);
    this.statusMessage.set(null);
    try {
      await this.gateway.upsertMaster({
        collection: 'products',
        id: product.id,
        expectedRevision: product.revision,
        delete: true,
      });
      if (this.editingProductId() === product.id) {
        this.resetProductForm();
      }
      if (this.selectedBranchPriceProductId() === product.id) {
        this.selectedBranchPriceProductId.set(null);
      }
      await this.loadCatalog(companyId);
      this.statusMessage.set(`تمت أرشفة المنتج "${product.name}".`);
    } catch (error) {
      this.errorMessage.set(mapCallableErrorMessage(error));
    }
  }

  protected async addBarcode(): Promise<void> {
    const productId = this.editingProductId();
    const companyId = this.tenant.selectedCompanyId();
    if (!productId || !companyId || this.savingBarcode()) {
      return;
    }
    this.barcodeForm.markAllAsTouched();
    if (this.barcodeForm.invalid) {
      return;
    }

    const barcode = this.barcodeForm.controls.barcode.value.trim();
    const unitId = nullableTrimmed(this.barcodeForm.controls.productUnitId.value);
    if (!barcode || barcode.includes('/') || barcode.startsWith('__')) {
      this.errorMessage.set('صيغة الباركود غير صالحة.');
      return;
    }

    this.savingBarcode.set(true);
    this.errorMessage.set(null);
    this.statusMessage.set(null);

    try {
      await this.gateway.upsertMaster({
        collection: 'productBarcodes',
        id: barcode,
        data: {
          productId,
          productUnitId: unitId,
        },
      });
      this.barcodeForm.reset({ barcode: '', productUnitId: '' });
      await this.loadCatalog(companyId);
      this.statusMessage.set(`تم ربط الباركود ${barcode} بالمنتج.`);
    } catch (error) {
      this.errorMessage.set(mapCallableErrorMessage(error));
    } finally {
      this.savingBarcode.set(false);
    }
  }

  protected async removeBarcode(item: ProductBarcodeSummary): Promise<void> {
    const companyId = this.tenant.selectedCompanyId();
    if (!companyId) {
      return;
    }
    this.errorMessage.set(null);
    this.statusMessage.set(null);
    try {
      await this.gateway.upsertMaster({
        collection: 'productBarcodes',
        id: item.barcode,
        expectedRevision: item.revision,
        delete: true,
      });
      await this.loadCatalog(companyId);
      this.statusMessage.set(`تمت إزالة الباركود ${item.barcode}.`);
    } catch (error) {
      this.errorMessage.set(mapCallableErrorMessage(error));
    }
  }

  protected selectProductForBranchPrice(product: ProductSummary): void {
    this.selectedBranchPriceProductId.set(product.id);
    const defaultBranchId =
      this.tenant.selectedBranchId() !== 'all' && this.tenant.selectedBranchId()
        ? this.tenant.selectedBranchId()
        : (this.tenant.branches()[0]?.id ?? '');
    this.branchPriceForm.reset({
      branchId: defaultBranchId,
      productUnitId: '',
      sellingPriceText: formatPiastresForInput(product.sellingPrice),
    });
  }

  protected async saveBranchPrice(): Promise<void> {
    const product = this.selectedProductForBranchPricing();
    const companyId = this.tenant.selectedCompanyId();
    if (!product || !companyId || this.savingBranchPrice()) {
      return;
    }
    this.branchPriceForm.markAllAsTouched();
    if (this.branchPriceForm.invalid) {
      return;
    }

    const raw = this.branchPriceForm.getRawValue();
    const sellingPrice = parsePiastres(raw.sellingPriceText);
    if (sellingPrice === null) {
      return;
    }

    const productUnitId = nullableTrimmed(raw.productUnitId);
    const unitKey = productUnitId ?? 'base';
    const docId = `${raw.branchId}_${product.id}_${unitKey}`;
    const existing = this.branchPrices().find((bp) => bp.id === docId);

    this.savingBranchPrice.set(true);
    this.errorMessage.set(null);
    this.statusMessage.set(null);

    try {
      await this.gateway.upsertMaster({
        collection: 'productBranchPrices',
        id: docId,
        ...(existing ? { expectedRevision: existing.revision } : {}),
        data: {
          branchId: raw.branchId,
          productId: product.id,
          productUnitId,
          sellingPrice,
        },
      });
      await this.loadCatalog(companyId);
      this.statusMessage.set(
        `تم تحديث سعر الفرع لـ "${product.name}" إلى ${formatPiastres(sellingPrice)}.`,
      );
    } catch (error) {
      this.errorMessage.set(mapCallableErrorMessage(error));
    } finally {
      this.savingBranchPrice.set(false);
    }
  }

  protected async deleteBranchPrice(item: ProductBranchPriceSummary): Promise<void> {
    const companyId = this.tenant.selectedCompanyId();
    if (!companyId) {
      return;
    }
    try {
      await this.gateway.upsertMaster({
        collection: 'productBranchPrices',
        id: item.id,
        expectedRevision: item.revision,
        delete: true,
      });
      await this.loadCatalog(companyId);
      this.statusMessage.set('تمت إزالة سعر الفرع المخصص واستعادة السعر الأساسي.');
    } catch (error) {
      this.errorMessage.set(mapCallableErrorMessage(error));
    }
  }

  protected onCsvInput(raw: string): void {
    this.csvText.set(raw);
    this.previewCsv(raw);
  }

  protected async onCsvFileSelected(event: Event): Promise<void> {
    const input = event.target as HTMLInputElement | null;
    const file = input?.files?.[0];
    if (!file) {
      return;
    }
    const text = await file.text();
    this.onCsvInput(text);
  }

  protected downloadCsvTemplate(): void {
    const blob = new Blob([`\uFEFF${PRODUCTS_CSV_TEMPLATE}`], {
      type: 'text/csv;charset=utf-8',
    });
    const url = URL.createObjectURL(blob);
    const link = document.createElement('a');
    link.href = url;
    link.download = 'tashil-products-template.csv';
    link.click();
    URL.revokeObjectURL(url);
  }

  protected previewCsv(raw: string = this.csvText()): CsvParseResult {
    const result = parseProductsCsv(raw, {
      units: this.units(),
      categories: this.categories(),
      existingBarcodes: this.barcodes(),
      existingProducts: this.products(),
    });
    this.csvPreview.set(result);
    return result;
  }

  protected async importValidCsvRows(): Promise<void> {
    const companyId = this.tenant.selectedCompanyId();
    if (!companyId || this.importingCsv()) {
      return;
    }

    const preview = this.csvPreview() ?? this.previewCsv();
    if (preview.validRows.length === 0) {
      this.errorMessage.set('لا توجد صفوف صالحة للاستيراد.');
      return;
    }

    this.importingCsv.set(true);
    this.csvImportProgress.set({ current: 0, total: preview.validRows.length });
    this.errorMessage.set(null);
    this.statusMessage.set(null);

    let importedCount = 0;
    const runtimeErrors = [...preview.errors];

    try {
      for (let idx = 0; idx < preview.validRows.length; idx++) {
        const row = preview.validRows[idx]!;
        const productId = nextUlid();
        let productCreated = false;

        try {
          await this.gateway.upsertMaster({
            collection: 'products',
            id: productId,
            data: {
              name: row.name,
              nameEn: row.nameEn,
              categoryId: row.categoryId,
              baseUnitId: row.baseUnitId,
              sku: row.sku,
              sellingPrice: row.sellingPrice,
              vatRateBp: row.vatRateBp,
              etaItemType: row.etaItemType,
              etaItemCode: row.etaItemCode,
              etaTaxType: row.etaTaxType,
              etaTaxSubtype: row.etaTaxSubtype,
              minStockMilli: row.minStockMilli,
              trackStock: row.trackStock,
              allowNegativeStock: row.allowNegativeStock,
              isWeighed: row.isWeighed,
              isActive: row.isActive,
              units: [],
            },
          });
          productCreated = true;
          importedCount++;
        } catch (error) {
          runtimeErrors.push({
            rowNumber: row.rowNumber,
            field: 'server',
            message: mapCallableErrorMessage(error),
            rawValue: row.name,
          });
        }

        if (productCreated && row.barcode) {
          try {
            await this.gateway.upsertMaster({
              collection: 'productBarcodes',
              id: row.barcode,
              data: { productId, productUnitId: null },
            });
          } catch (error) {
            runtimeErrors.push({
              rowNumber: row.rowNumber,
              field: 'barcode',
              message: `تم إنشاء المنتج، ولكن تعذر ربط الباركود (${mapCallableErrorMessage(error)}) — لا تعِد استيراد نفس الصف.`,
              rawValue: row.barcode,
            });
          }
        }

        this.csvImportProgress.set({ current: idx + 1, total: preview.validRows.length });
      }

      this.csvPreview.set({
        validRows: [],
        errors: runtimeErrors,
        totalDataRows: preview.totalDataRows,
      });
      await this.loadCatalog(companyId);
      const barcodeFailures = runtimeErrors.length - preview.errors.length;
      if (barcodeFailures > 0) {
        this.errorMessage.set(
          `تم إنشاء ${importedCount} منتج، ولكن فشل ربط الباركود في ${barcodeFailures} صفوف. راجع تقرير الأخطاء أسفل الاستيراد.`,
        );
      } else {
        this.statusMessage.set(
          `تم استيراد ${importedCount} منتج بنجاح (إجمالي الصفوف: ${preview.totalDataRows}).`,
        );
      }
    } finally {
      this.importingCsv.set(false);
      this.csvImportProgress.set(null);
    }
  }

  protected editCategory(category: CategorySummary): void {
    this.editingCategoryId.set(category.id);
    this.categoryForm.reset({
      name: category.name,
      parentId: category.parentId ?? '',
      sortOrder: category.sortOrder,
      isActive: category.isActive,
    });
  }

  protected resetCategoryForm(): void {
    this.editingCategoryId.set(null);
    this.categoryForm.reset({ name: '', parentId: '', sortOrder: 0, isActive: true });
  }

  protected async saveCategory(): Promise<void> {
    const companyId = this.tenant.selectedCompanyId();
    if (!companyId || this.savingCategory()) {
      return;
    }
    this.categoryForm.markAllAsTouched();
    if (this.categoryForm.invalid) {
      return;
    }

    const raw = this.categoryForm.getRawValue();
    const editingId = this.editingCategoryId();
    const existing = editingId ? this.categories().find((c) => c.id === editingId) : undefined;

    this.savingCategory.set(true);
    this.errorMessage.set(null);
    this.statusMessage.set(null);

    try {
      await this.gateway.upsertMaster({
        collection: 'categories',
        id: editingId ?? nextUlid(),
        ...(existing ? { expectedRevision: existing.revision } : {}),
        data: {
          name: raw.name.trim(),
          parentId: nullableTrimmed(raw.parentId),
          sortOrder: Math.trunc(raw.sortOrder),
          isActive: raw.isActive,
        },
      });
      await this.loadCatalog(companyId);
      this.resetCategoryForm();
      this.statusMessage.set(editingId ? 'تم تحديث التصنيف.' : 'تمت إضافة التصنيف.');
    } catch (error) {
      this.errorMessage.set(mapCallableErrorMessage(error));
    } finally {
      this.savingCategory.set(false);
    }
  }

  protected async deleteCategory(category: CategorySummary): Promise<void> {
    const companyId = this.tenant.selectedCompanyId();
    if (!companyId) {
      return;
    }
    this.errorMessage.set(null);
    this.statusMessage.set(null);
    try {
      await this.gateway.upsertMaster({
        collection: 'categories',
        id: category.id,
        expectedRevision: category.revision,
        delete: true,
      });
      if (this.editingCategoryId() === category.id) {
        this.resetCategoryForm();
      }
      await this.loadCatalog(companyId);
      this.statusMessage.set(`تم حذف التصنيف "${category.name}".`);
    } catch (error) {
      this.errorMessage.set(mapCallableErrorMessage(error));
    }
  }

  protected editUnit(unit: UnitSummary): void {
    this.editingUnitId.set(unit.id);
    this.unitForm.reset({
      name: unit.name,
      etaUnitCode: unit.etaUnitCode ?? '',
      decimals: unit.decimals,
    });
  }

  protected resetUnitForm(): void {
    this.editingUnitId.set(null);
    this.unitForm.reset({ name: '', etaUnitCode: '', decimals: 0 });
  }

  protected async saveUnit(): Promise<void> {
    const companyId = this.tenant.selectedCompanyId();
    if (!companyId || this.savingUnit()) {
      return;
    }
    this.unitForm.markAllAsTouched();
    if (this.unitForm.invalid) {
      return;
    }

    const raw = this.unitForm.getRawValue();
    const editingId = this.editingUnitId();
    const existing = editingId ? this.units().find((u) => u.id === editingId) : undefined;

    this.savingUnit.set(true);
    this.errorMessage.set(null);
    this.statusMessage.set(null);

    try {
      await this.gateway.upsertMaster({
        collection: 'units',
        id: editingId ?? nextUlid(),
        ...(existing ? { expectedRevision: existing.revision } : {}),
        data: {
          name: raw.name.trim(),
          etaUnitCode: nullableTrimmed(raw.etaUnitCode),
          decimals: Math.trunc(raw.decimals),
        },
      });
      await this.loadCatalog(companyId);
      this.resetUnitForm();
      this.statusMessage.set(editingId ? 'تم تحديث الوحدة.' : 'تمت إضافة الوحدة.');
    } catch (error) {
      this.errorMessage.set(mapCallableErrorMessage(error));
    } finally {
      this.savingUnit.set(false);
    }
  }

  protected async deleteUnit(unit: UnitSummary): Promise<void> {
    const companyId = this.tenant.selectedCompanyId();
    if (!companyId) {
      return;
    }
    this.errorMessage.set(null);
    this.statusMessage.set(null);
    try {
      await this.gateway.upsertMaster({
        collection: 'units',
        id: unit.id,
        expectedRevision: unit.revision,
        delete: true,
      });
      if (this.editingUnitId() === unit.id) {
        this.resetUnitForm();
      }
      await this.loadCatalog(companyId);
      this.statusMessage.set(`تم حذف الوحدة "${unit.name}".`);
    } catch (error) {
      this.errorMessage.set(mapCallableErrorMessage(error));
    }
  }

  private async loadCatalog(companyId: string): Promise<void> {
    this.loading.set(true);
    this.errorMessage.set(null);

    try {
      const [products, categories, units, barcodes, branchPrices] = await Promise.all([
        this.gateway.listProducts(companyId),
        this.gateway.listCategories(companyId),
        this.gateway.listUnits(companyId),
        this.gateway.listProductBarcodes(companyId),
        this.gateway.listBranchProductPrices(companyId, this.tenant.resolvedBranchScope()),
      ]);
      this.products.set(products);
      this.categories.set(categories);
      this.units.set(units);
      this.barcodes.set(barcodes);
      this.branchPrices.set(branchPrices);

      if (!this.productForm.controls.baseUnitId.value && units.length > 0) {
        this.productForm.controls.baseUnitId.setValue(units[0]!.id);
      }
    } catch (error) {
      this.errorMessage.set(mapCallableErrorMessage(error, 'تعذر تحميل كتالوج المنتجات.'));
    } finally {
      this.loading.set(false);
    }
  }

  private clearCatalog(): void {
    this.products.set([]);
    this.categories.set([]);
    this.units.set([]);
    this.barcodes.set([]);
    this.branchPrices.set([]);
    this.productUnits.set([]);
  }
}
