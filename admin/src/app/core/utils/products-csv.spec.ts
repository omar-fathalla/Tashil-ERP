import {
  CategorySummary,
  ProductBarcodeSummary,
  ProductSummary,
  UnitSummary,
} from '../models/admin.models';
import { parseProductsCsv } from './products-csv';

describe('parseProductsCsv', () => {
  const units: readonly UnitSummary[] = [
    { id: '01JUNIT0000000000000000001', companyId: 'c1', name: 'قطعة', etaUnitCode: 'EA', decimals: 0, revision: 1 },
  ];
  const categories: readonly CategorySummary[] = [
    { id: '01JCAT00000000000000000001', companyId: 'c1', name: 'مشروبات', parentId: null, sortOrder: 0, isActive: true, revision: 1 },
  ];

  it('validates a 500-row CSV fixture and produces row-level errors for bad rows', () => {
    const lines = ['name,baseUnit,category,sellingPrice,vatPercent,minStock,barcode'];

    for (let i = 1; i <= 500; i++) {
      if (i === 10) {
        lines.push(',قطعة,مشروبات,12.50,14,1,622000000010');
      } else if (i === 50) {
        lines.push('منتج 50,كيلو مفقود,مشروبات,15.00,14,1,622000000050');
      } else if (i === 150) {
        lines.push('منتج 150,قطعة,مشروبات,invalid-price,14,1,622000000150');
      } else if (i === 300) {
        lines.push('منتج 300,قطعة,مشروبات,25.00,14abc,1,622000000300');
      } else if (i === 499) {
        lines.push('منتج 499,قطعة,مشروبات,30.00,14,1,bad/barcode');
      } else {
        const price = i % 2 === 0 ? '٢٥٫٥٠' : `${(i % 90) + 10}.25`;
        lines.push(`"منتج رقم ${i}",قطعة,مشروبات,${price},١٤,2,622000${String(i).padStart(6, '0')}`);
      }
    }

    const result = parseProductsCsv(lines.join('\n'), { units, categories });

    expect(result.totalDataRows).toBe(500);
    expect(result.validRows).toHaveLength(495);
    expect(result.errors).toHaveLength(5);

    expect(result.errors.map((e) => [e.rowNumber, e.field])).toEqual([
      [11, 'name'],
      [51, 'baseUnit'],
      [151, 'sellingPrice'],
      [301, 'vatPercent'],
      [500, 'barcode'],
    ]);
    expect(result.validRows[0]?.vatRateBp).toBe(1400);
    expect(result.validRows[1]?.sellingPrice).toBe(2550);
  });

  it('flags duplicate barcodes and SKUs both within the CSV file and against existing catalog', () => {
    const existingBarcodes: readonly ProductBarcodeSummary[] = [
      { barcode: '6223001111111', productId: 'p-existing', productUnitId: null, revision: 1 },
    ];
    const existingProducts: readonly ProductSummary[] = [
      {
        id: 'p-existing',
        companyId: 'c1',
        name: 'منتج حالي',
        nameEn: null,
        categoryId: null,
        baseUnitId: units[0]!.id,
        sku: 'SKU-EXIST',
        sellingPrice: 1000,
        vatRateBp: null,
        etaItemType: null,
        etaItemCode: null,
        etaTaxType: null,
        etaTaxSubtype: null,
        minStockMilli: 0,
        trackStock: true,
        allowNegativeStock: true,
        isWeighed: false,
        isActive: true,
        units: [],
        revision: 1,
      },
    ];

    const csv = [
      'name,sku,baseUnit,sellingPrice,barcode',
      'صنف 1,SKU-NEW,قطعة,10.00,6223002222222',
      'صنف 2,sku-new,قطعة,12.00,6223003333333',
      'صنف 3,SKU-3,قطعة,14.00,6223002222222',
      'صنف 4,sku-exist,قطعة,16.00,6223001111111',
    ].join('\n');

    const result = parseProductsCsv(csv, {
      units,
      categories,
      existingBarcodes,
      existingProducts,
    });

    expect(result.validRows).toHaveLength(1);
    expect(result.errors.map((e) => [e.rowNumber, e.field])).toEqual([
      [3, 'sku'],
      [4, 'barcode'],
      [5, 'sku'],
      [5, 'barcode'],
    ]);
  });
});
