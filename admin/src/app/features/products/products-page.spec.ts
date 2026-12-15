import { TestBed } from '@angular/core/testing';
import { AuthService } from '../../core/auth/auth.service';
import { FIREBASE_GATEWAY } from '../../core/firebase/firebase-gateway';
import { TenantContextService } from '../../core/tenant/tenant-context.service';
import { isValidUlid } from '../../core/utils/ulid';
import { DEFAULT_ADMIN_CLAIMS, FakeFirebaseGateway } from '../../../testing/fake-firebase-gateway';
import { ProductsPageComponent } from './products-page';

const BRANCH_ID = '01JBR000000000000000000001';
const UNIT_ID = '01JUNIT0000000000000000001';
const CAT_ID = '01JCAT00000000000000000001';
const PROD_ID = '01JPROD0000000000000000001';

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
        'comp-1': [
          {
            id: PROD_ID,
            companyId: 'comp-1',
            name: 'قهوة تركي',
            nameEn: 'Turkish Coffee',
            categoryId: CAT_ID,
            baseUnitId: UNIT_ID,
            sku: 'COF-01',
            sellingPrice: 3500,
            vatRateBp: null,
            minStockMilli: 5000,
            trackStock: true,
            allowNegativeStock: true,
            isWeighed: false,
            isActive: true,
            units: [],
            revision: 2,
          },
        ],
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

  it('creates a product converting Arabic-Indic decimal price into exact integer piastres', async () => {
    const { fixture, gateway } = await setup();
    const comp = fixture.componentInstance as unknown as {
      productForm: {
        patchValue(v: Partial<{
          name: string;
          categoryId: string;
          baseUnitId: string;
          sku: string;
          sellingPriceText: string;
          minStockText: string;
        }>): void;
      };
      saveProduct(): Promise<void>;
    };

    comp.productForm.patchValue({
      name: 'شاي أخضر',
      categoryId: CAT_ID,
      baseUnitId: UNIT_ID,
      sku: 'TEA-02',
      sellingPriceText: '٢٥٫٥٠',
      minStockText: '3.5',
    });
    await comp.saveProduct();
    fixture.detectChanges();

    const call = gateway.upsertMasterSpy.mock.calls[0]?.[0];
    expect(call?.collection).toBe('products');
    expect(isValidUlid(call!.id)).toBe(true);
    expect(call?.data).toEqual(
      expect.objectContaining({
        name: 'شاي أخضر',
        sellingPrice: 2550,
        minStockMilli: 3500,
        baseUnitId: UNIT_ID,
      }),
    );
    expect(fixture.nativeElement.textContent).toContain('2550 قرش');
  });

  it('assigns barcodes and branch price overrides using exact backend keys and piastres', async () => {
    const { fixture, gateway } = await setup();
    const comp = fixture.componentInstance as unknown as {
      editProduct(p: {
        id: string;
        companyId: string;
        name: string;
        nameEn: string | null;
        categoryId: string | null;
        baseUnitId: string;
        sku: string | null;
        sellingPrice: number;
        vatRateBp: number | null;
        minStockMilli: number;
        trackStock: boolean;
        allowNegativeStock: boolean;
        isWeighed: boolean;
        isActive: boolean;
        units: readonly [];
        revision: number;
      }): void;
      barcodeForm: { setValue(v: { barcode: string }): void };
      addBarcode(): Promise<void>;
      branchPriceForm: { setValue(v: { branchId: string; sellingPriceText: string }): void };
      saveBranchPrice(): Promise<void>;
    };

    comp.editProduct({
      id: PROD_ID,
      companyId: 'comp-1',
      name: 'قهوة تركي',
      nameEn: 'Turkish Coffee',
      categoryId: CAT_ID,
      baseUnitId: UNIT_ID,
      sku: 'COF-01',
      sellingPrice: 3500,
      vatRateBp: null,
      minStockMilli: 5000,
      trackStock: true,
      allowNegativeStock: true,
      isWeighed: false,
      isActive: true,
      units: [],
      revision: 2,
    });

    comp.barcodeForm.setValue({ barcode: '6223001234567' });
    await comp.addBarcode();
    expect(gateway.upsertMasterSpy).toHaveBeenCalledWith({
      collection: 'productBarcodes',
      id: '6223001234567',
      data: {
        productId: PROD_ID,
        productUnitId: null,
      },
    });

    comp.branchPriceForm.setValue({ branchId: BRANCH_ID, sellingPriceText: '٤٠٫٢٥' });
    await comp.saveBranchPrice();
    expect(gateway.upsertMasterSpy).toHaveBeenLastCalledWith({
      collection: 'productBranchPrices',
      id: `${BRANCH_ID}_${PROD_ID}_base`,
      data: {
        branchId: BRANCH_ID,
        productId: PROD_ID,
        productUnitId: null,
        sellingPrice: 4025,
      },
    });
  });

  it('surfaces backend failed-precondition errors nicely when deleting an in-use unit', async () => {
    const { fixture, gateway } = await setup();
    gateway.upsertMasterSpy.mockImplementationOnce(() => {
      throw Object.assign(new Error('Unit in use'), {
        code: 'functions/failed-precondition',
        details: { reason: 'unit_in_use' },
      });
    });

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
