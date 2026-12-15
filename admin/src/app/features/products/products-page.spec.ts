import { TestBed } from '@angular/core/testing';
import { AuthService } from '../../core/auth/auth.service';
import { FIREBASE_GATEWAY } from '../../core/firebase/firebase-gateway';
import { ProductSummary } from '../../core/models/admin.models';
import { TenantContextService } from '../../core/tenant/tenant-context.service';
import { isValidUlid } from '../../core/utils/ulid';
import { DEFAULT_ADMIN_CLAIMS, FakeFirebaseGateway } from '../../../testing/fake-firebase-gateway';
import { ProductsPageComponent } from './products-page';

const BRANCH_ID = '01JBR000000000000000000001';
const UNIT_ID = '01JUNIT0000000000000000001';
const CAT_ID = '01JCAT00000000000000000001';
const PROD_ID = '01JPROD0000000000000000001';
const PACK_UNIT_ID = '01JPACK0000000000000000001';

const EXISTING_PRODUCT: ProductSummary = {
  id: PROD_ID,
  companyId: 'comp-1',
  name: 'قهوة تركي',
  nameEn: 'Turkish Coffee',
  categoryId: CAT_ID,
  baseUnitId: UNIT_ID,
  sku: 'COF-01',
  sellingPrice: 3500,
  vatRateBp: 1400,
  etaItemType: 'GS1',
  etaItemCode: '10001234',
  etaTaxType: 'T1',
  etaTaxSubtype: 'V009',
  minStockMilli: 5000,
  trackStock: true,
  allowNegativeStock: true,
  isWeighed: false,
  isActive: true,
  units: [
    {
      id: PACK_UNIT_ID,
      name: 'كرتونة',
      factorMilli: 12000,
      sellingPrice: 40000,
      isDefaultSale: false,
      isDefaultPurchase: true,
    },
  ],
  revision: 2,
};

describe('ProductsPageComponent', () => {
  async function setup() {
    const gateway = new FakeFirebaseGateway({
      initialSession: {
        uid: 'u1',
        email: 'owner@tashil.eg',
        displayName: 'عمر',
        claims: DEFAULT_ADMIN_CLAIMS,
      },
      memberships: [
        {
          companyId: 'comp-1',
          memberId: 'mem-1',
          companyName: 'متجر النيل',
          roleId: 'owner',
          status: 'active',
        },
      ],
      companies: {
        'comp-1': {
          id: 'comp-1',
          code: 'NILE01',
          legalName: 'شركة النيل',
          tradeName: 'متجر النيل',
          status: 'active',
          pricesIncludeVat: true,
          defaultVatRateBp: 1400,
          maxOfflineHours: 24,
          permissionsVersion: 1,
        },
      },
      branchesByCompany: {
        'comp-1': [
          {
            id: BRANCH_ID,
            companyId: 'comp-1',
            name: 'الفرع الرئيسي',
            code: 'MAIN',
            kind: 'store',
            isActive: true,
            address: null,
          },
        ],
      },
      categoriesByCompany: {
        'comp-1': [
          {
            id: CAT_ID,
            companyId: 'comp-1',
            name: 'مشروبات',
            parentId: null,
            sortOrder: 0,
            isActive: true,
            revision: 1,
          },
        ],
      },
      unitsByCompany: {
        'comp-1': [
          {
            id: UNIT_ID,
            companyId: 'comp-1',
            name: 'قطعة',
            etaUnitCode: 'EA',
            decimals: 0,
            revision: 1,
          },
        ],
      },
      productsByCompany: {
        'comp-1': [EXISTING_PRODUCT],
      },
    });

    TestBed.configureTestingModule({
      imports: [ProductsPageComponent],
      providers: [{ provide: FIREBASE_GATEWAY, useValue: gateway }],
    });

    await TestBed.inject(AuthService).waitUntilReady();
    TestBed.inject(TenantContextService);
    TestBed.tick();
    await new Promise((resolve) => setTimeout(resolve, 0));

    const fixture = TestBed.createComponent(ProductsPageComponent);
    fixture.detectChanges();
    await new Promise((resolve) => setTimeout(resolve, 0));
    fixture.detectChanges();
    return { fixture, gateway };
  }

  it('creates a product converting Arabic-Indic price and VAT percent into integer piastres and basis points', async () => {
    const { fixture, gateway } = await setup();
    const comp = fixture.componentInstance as unknown as {
      productForm: {
        patchValue(v: Partial<{
          name: string;
          categoryId: string;
          baseUnitId: string;
          sku: string;
          sellingPriceText: string;
          vatPercentText: string;
          minStockText: string;
        }>): void;
      };
      packagingUnitForm: {
        setValue(v: {
          name: string;
          factorMilliText: string;
          sellingPriceText: string;
          isDefaultSale: boolean;
          isDefaultPurchase: boolean;
        }): void;
      };
      addPackagingUnit(): void;
      saveProduct(): Promise<void>;
    };

    comp.productForm.patchValue({
      name: 'شاي أخضر',
      categoryId: CAT_ID,
      baseUnitId: UNIT_ID,
      sku: 'TEA-02',
      sellingPriceText: '٢٥٫٥٠',
      vatPercentText: '١٤',
      minStockText: '3.5',
    });
    comp.packagingUnitForm.setValue({
      name: 'علبة',
      factorMilliText: '6',
      sellingPriceText: '140.00',
      isDefaultSale: false,
      isDefaultPurchase: true,
    });
    comp.addPackagingUnit();

    await comp.saveProduct();
    fixture.detectChanges();

    const call = gateway.upsertMasterSpy.mock.calls[0]?.[0];
    expect(call?.collection).toBe('products');
    expect(isValidUlid(call!.id)).toBe(true);
    expect(call?.data).toEqual(
      expect.objectContaining({
        name: 'شاي أخضر',
        sellingPrice: 2550,
        vatRateBp: 1400,
        minStockMilli: 3500,
        baseUnitId: UNIT_ID,
        units: [
          expect.objectContaining({
            name: 'علبة',
            factorMilli: 6000,
            sellingPrice: 14000,
          }),
        ],
      }),
    );
  });

  it('preserves existing ETA fields when editing a product and supports unit-targeted barcodes/branch prices', async () => {
    const { fixture, gateway } = await setup();
    const comp = fixture.componentInstance as unknown as {
      editProduct(p: ProductSummary): void;
      productForm: {
        patchValue(v: Partial<{ name: string }>): void;
      };
      saveProduct(): Promise<void>;
      barcodeForm: { setValue(v: { barcode: string; productUnitId: string }): void };
      addBarcode(): Promise<void>;
      branchPriceForm: {
        setValue(v: { branchId: string; productUnitId: string; sellingPriceText: string }): void;
      };
      saveBranchPrice(): Promise<void>;
    };

    comp.editProduct(EXISTING_PRODUCT);
    comp.productForm.patchValue({ name: 'قهوة تركي ممتازة' });
    await comp.saveProduct();

    expect(gateway.upsertMasterSpy).toHaveBeenCalledWith(
      expect.objectContaining({
        collection: 'products',
        id: PROD_ID,
        expectedRevision: 2,
        data: expect.objectContaining({
          name: 'قهوة تركي ممتازة',
          etaItemType: 'GS1',
          etaItemCode: '10001234',
          etaTaxType: 'T1',
          etaTaxSubtype: 'V009',
          units: EXISTING_PRODUCT.units,
        }),
      }),
    );

    comp.editProduct(EXISTING_PRODUCT);
    comp.barcodeForm.setValue({ barcode: '6223001234567', productUnitId: PACK_UNIT_ID });
    await comp.addBarcode();
    expect(gateway.upsertMasterSpy).toHaveBeenCalledWith({
      collection: 'productBarcodes',
      id: '6223001234567',
      data: {
        productId: PROD_ID,
        productUnitId: PACK_UNIT_ID,
      },
    });

    comp.branchPriceForm.setValue({
      branchId: BRANCH_ID,
      productUnitId: PACK_UNIT_ID,
      sellingPriceText: '٣٨٠٫٥٠',
    });
    await comp.saveBranchPrice();
    expect(gateway.upsertMasterSpy).toHaveBeenLastCalledWith({
      collection: 'productBranchPrices',
      id: `${BRANCH_ID}_${PROD_ID}_${PACK_UNIT_ID}`,
      data: {
        branchId: BRANCH_ID,
        productId: PROD_ID,
        productUnitId: PACK_UNIT_ID,
        sellingPrice: 38050,
      },
    });
  });

  it('imports validated CSV rows through upsertMaster', async () => {
    const { fixture, gateway } = await setup();
    const comp = fixture.componentInstance as unknown as {
      onCsvInput(raw: string): void;
      importValidCsvRows(): Promise<void>;
    };

    comp.onCsvInput(
      'name,baseUnit,category,sellingPrice,vatPercent,barcode\n' +
        '"عصير مانجو","قطعة","مشروبات",18.50,14,"622100000001"\n' +
        '"منتج خاطئ","وحدة غير موجودة","مشروبات",bad,14,""\n',
    );
    await comp.importValidCsvRows();

    const productCalls = gateway.upsertMasterSpy.mock.calls.filter(
      ([req]) => req.collection === 'products',
    );
    const barcodeCalls = gateway.upsertMasterSpy.mock.calls.filter(
      ([req]) => req.collection === 'productBarcodes',
    );
    expect(productCalls).toHaveLength(1);
    expect(productCalls[0]![0].data).toEqual(
      expect.objectContaining({
        name: 'عصير مانجو',
        sellingPrice: 1850,
        vatRateBp: 1400,
      }),
    );
    expect(barcodeCalls).toHaveLength(1);
    expect(barcodeCalls[0]![0].id).toBe('622100000001');
  });

  it('reports explicit partial failure when product succeeds in CSV import but barcode link fails', async () => {
    const { fixture, gateway } = await setup();
    const originalUpsert = gateway.upsertMaster.bind(gateway);
    gateway.upsertMaster = async (req) => {
      gateway.upsertMasterSpy(req);
      if (req.collection === 'productBarcodes') {
        throw Object.assign(new Error('Barcode already exists'), {
          code: 'functions/already-exists',
        });
      }
      return originalUpsert(req);
    };

    const comp = fixture.componentInstance as unknown as {
      onCsvInput(raw: string): void;
      importValidCsvRows(): Promise<void>;
      csvPreview(): { errors: readonly { field: string; message: string }[] } | null;
    };

    comp.onCsvInput(
      'name,baseUnit,sellingPrice,barcode\n' + '"شاي سيلاني","قطعة",22.00,"622100000099"\n',
    );
    await comp.importValidCsvRows();
    fixture.detectChanges();

    const errors = comp.csvPreview()?.errors ?? [];
    expect(errors).toHaveLength(1);
    expect(errors[0]?.field).toBe('barcode');
    expect(errors[0]?.message).toContain('تم إنشاء المنتج، ولكن تعذر ربط الباركود');
    expect(errors[0]?.message).toContain('لا تعِد استيراد نفس الصف');
    expect(fixture.nativeElement.textContent).toContain('فشل ربط الباركود');
  });

  it('blocks removing a packaging unit while barcodes reference it', async () => {
    const { fixture } = await setup();
    const comp = fixture.componentInstance as unknown as {
      editProduct(p: ProductSummary): void;
      barcodes: { set(v: readonly { barcode: string; productId: string; productUnitId: string | null; revision: number }[]): void };
      removePackagingUnit(id: string): void;
      productUnits(): readonly { id: string }[];
    };

    comp.editProduct(EXISTING_PRODUCT);
    comp.barcodes.set([
      {
        barcode: '6223009999999',
        productId: PROD_ID,
        productUnitId: PACK_UNIT_ID,
        revision: 1,
      },
    ]);
    comp.removePackagingUnit(PACK_UNIT_ID);
    fixture.detectChanges();

    expect(comp.productUnits().some((u) => u.id === PACK_UNIT_ID)).toBe(true);
    expect(fixture.nativeElement.textContent).toContain('لا يمكن إزالة وحدة التعبئة');
  });

  it('surfaces backend failed-precondition errors cleanly when deleting an in-use unit', async () => {
    const { fixture, gateway } = await setup();
    const originalUpsert = gateway.upsertMaster.bind(gateway);
    gateway.upsertMaster = async (req) => {
      gateway.upsertMasterSpy(req);
      if (req.collection === 'units' && req.delete) {
        throw Object.assign(new Error('Unit in use'), {
          code: 'functions/failed-precondition',
          details: { reason: 'unit_in_use' },
        });
      }
      return originalUpsert(req);
    };

    const comp = fixture.componentInstance as unknown as {
      deleteUnit(u: {
        id: string;
        companyId: string;
        name: string;
        etaUnitCode: string | null;
        decimals: number;
        revision: number;
      }): Promise<void>;
    };

    await comp.deleteUnit({
      id: UNIT_ID,
      companyId: 'comp-1',
      name: 'قطعة',
      etaUnitCode: 'EA',
      decimals: 0,
      revision: 1,
    });
    fixture.detectChanges();

    expect(fixture.nativeElement.textContent).toContain(
      'لا يمكن حذف هذه الوحدة لوجود منتجات مرتبطة بها.',
    );
  });
});
