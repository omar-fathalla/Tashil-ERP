import {
  CategorySummary,
  ProductBarcodeSummary,
  ProductSummary,
  UnitSummary,
} from '../models/admin.models';
import { parseBasisPoints, parseMilli, parsePiastres } from './money';

export interface ParsedCsvProductRow {
  readonly rowNumber: number;
  readonly name: string;
  readonly nameEn: string | null;
  readonly sku: string | null;
  readonly categoryId: string | null;
  readonly baseUnitId: string;
  readonly sellingPrice: number;
  readonly vatRateBp: number | null;
  readonly minStockMilli: number;
  readonly barcode: string | null;
  readonly trackStock: boolean;
  readonly allowNegativeStock: boolean;
  readonly isWeighed: boolean;
  readonly isActive: boolean;
  readonly etaItemType: string | null;
  readonly etaItemCode: string | null;
  readonly etaTaxType: string | null;
  readonly etaTaxSubtype: string | null;
}

export interface CsvRowError {
  readonly rowNumber: number;
  readonly field: string;
  readonly message: string;
  readonly rawValue: string;
}

export interface CsvParseResult {
  readonly validRows: readonly ParsedCsvProductRow[];
  readonly errors: readonly CsvRowError[];
  readonly totalDataRows: number;
}

export const PRODUCTS_CSV_TEMPLATE =
  'name,nameEn,sku,baseUnit,category,sellingPrice,vatPercent,minStock,barcode,trackStock,allowNegativeStock,isWeighed,isActive,etaItemType,etaItemCode,etaTaxType,etaTaxSubtype\n' +
  '"قهوة تركي","Turkish Coffee","COF-01","قطعة","مشروبات",35.00,14,5,"6223001234567",true,true,false,true,"GS1","10001234","T1","V009"\n';

function parseCsvMatrix(rawCsv: string): string[][] {
  const input = rawCsv.startsWith('\uFEFF') ? rawCsv.slice(1) : rawCsv;
  const rows: string[][] = [];
  let row: string[] = [];
  let cell = '';
  let inQuotes = false;

  for (let i = 0; i < input.length; i++) {
    const ch = input[i]!;
    if (inQuotes) {
      if (ch === '"') {
        if (input[i + 1] === '"') {
          cell += '"';
          i++;
        } else {
          inQuotes = false;
        }
      } else {
        cell += ch;
      }
    } else if (ch === '"') {
      inQuotes = true;
    } else if (ch === ',') {
      row.push(cell);
      cell = '';
    } else if (ch === '\r') {
      if (input[i + 1] === '\n') {
        i++;
      }
      row.push(cell);
      rows.push(row);
      row = [];
      cell = '';
    } else if (ch === '\n') {
      row.push(cell);
      rows.push(row);
      row = [];
      cell = '';
    } else {
      cell += ch;
    }
  }

  if (cell.length > 0 || row.length > 0) {
    row.push(cell);
    rows.push(row);
  }
  return rows.filter((r) => r.some((value) => value.trim().length > 0));
}

function normalizeHeader(header: string): string {
  return header.trim().toLowerCase().replaceAll(/[\s_-]+/g, '');
}

const HEADER_ALIASES: Readonly<Record<string, string>> = {
  name: 'name',
  'اسم المنتج': 'name',
  nameen: 'nameEn',
  sku: 'sku',
  baseunit: 'baseUnit',
  baseunitid: 'baseUnit',
  unit: 'baseUnit',
  'الوحدة': 'baseUnit',
  category: 'category',
  categoryid: 'category',
  'التصنيف': 'category',
  sellingprice: 'sellingPrice',
  price: 'sellingPrice',
  'السعر': 'sellingPrice',
  vatpercent: 'vatPercent',
  vat: 'vatPercent',
  minstock: 'minStock',
  barcode: 'barcode',
  'الباركود': 'barcode',
  trackstock: 'trackStock',
  allownegativestock: 'allowNegativeStock',
  isweighed: 'isWeighed',
  isactive: 'isActive',
  etaitemtype: 'etaItemType',
  etaitemcode: 'etaItemCode',
  etataxtype: 'etaTaxType',
  etataxsubtype: 'etaTaxSubtype',
};

function parseBooleanCell(raw: string, defaultValue: boolean): boolean | null {
  const norm = raw.trim().toLowerCase();
  if (!norm) {
    return defaultValue;
  }
  if (norm === 'true' || norm === '1' || norm === 'yes' || norm === 'نعم') {
    return true;
  }
  if (norm === 'false' || norm === '0' || norm === 'no' || norm === 'لا') {
    return false;
  }
  return null;
}

function nullableCell(raw: string): string | null {
  const trimmed = raw.trim();
  return trimmed.length > 0 ? trimmed : null;
}

export function parseProductsCsv(
  rawCsv: string,
  options: {
    readonly units: readonly UnitSummary[];
    readonly categories: readonly CategorySummary[];
    readonly existingBarcodes?: readonly ProductBarcodeSummary[];
    readonly existingProducts?: readonly ProductSummary[];
  },
): CsvParseResult {
  const matrix = parseCsvMatrix(rawCsv);
  if (matrix.length === 0) {
    return {
      validRows: [],
      errors: [{ rowNumber: 1, field: 'csv', message: 'ملف CSV فارغ.', rawValue: '' }],
      totalDataRows: 0,
    };
  }

  const headerRow = matrix[0]!;
  const colIndexByKey = new Map<string, number>();
  headerRow.forEach((rawHeader, index) => {
    const canonical =
      HEADER_ALIASES[rawHeader.trim()] ?? HEADER_ALIASES[normalizeHeader(rawHeader)];
    if (canonical && !colIndexByKey.has(canonical)) {
      colIndexByKey.set(canonical, index);
    }
  });

  if (!colIndexByKey.has('name') || !colIndexByKey.has('baseUnit') || !colIndexByKey.has('sellingPrice')) {
    return {
      validRows: [],
      errors: [
        {
          rowNumber: 1,
          field: 'header',
          message: 'يجب أن يحتوي الصف الأول على الأعمدة الإلزامية: name, baseUnit, sellingPrice.',
          rawValue: headerRow.join(','),
        },
      ],
      totalDataRows: Math.max(0, matrix.length - 1),
    };
  }

  const unitByLookup = new Map<string, string>();
  for (const unit of options.units) {
    unitByLookup.set(unit.id, unit.id);
    unitByLookup.set(unit.name.trim().toLowerCase(), unit.id);
  }

  const categoryByLookup = new Map<string, string>();
  for (const cat of options.categories) {
    categoryByLookup.set(cat.id, cat.id);
    categoryByLookup.set(cat.name.trim().toLowerCase(), cat.id);
  }

  const existingBarcodeSet = new Set<string>(
    (options.existingBarcodes ?? []).map((b) => b.barcode.trim()),
  );
  const seenCsvBarcodes = new Set<string>();

  const existingSkuSet = new Set<string>(
    (options.existingProducts ?? [])
      .map((p) => p.sku?.trim().toLowerCase() ?? '')
      .filter((sku) => sku.length > 0),
  );
  const seenCsvSkus = new Set<string>();

  const getCell = (row: readonly string[], key: string): string => {
    const idx = colIndexByKey.get(key);
    return idx === undefined ? '' : (row[idx] ?? '');
  };

  const validRows: ParsedCsvProductRow[] = [];
  const errors: CsvRowError[] = [];

  for (let i = 1; i < matrix.length; i++) {
    const row = matrix[i]!;
    const rowNumber = i + 1;
    let rowHasError = false;

    const addError = (field: string, message: string, rawValue: string) => {
      errors.push({ rowNumber, field, message, rawValue });
      rowHasError = true;
    };

    const name = getCell(row, 'name').trim();
    if (!name || name.length > 200) {
      addError('name', 'اسم المنتج مطلوب ولا يتجاوز 200 حرف.', name);
    }

    const rawSku = getCell(row, 'sku').trim();
    const skuKey = rawSku.toLowerCase();
    if (skuKey.length > 0) {
      if (existingSkuSet.has(skuKey)) {
        addError('sku', 'كود الصنف (SKU) مستخدم بالفعل في الكتالوج الحالي.', rawSku);
      } else if (seenCsvSkus.has(skuKey)) {
        addError('sku', 'كود الصنف (SKU) مكرر داخل ملف CSV.', rawSku);
      } else {
        seenCsvSkus.add(skuKey);
      }
    }

    const rawUnit = getCell(row, 'baseUnit').trim();
    const baseUnitId = unitByLookup.get(rawUnit) ?? unitByLookup.get(rawUnit.toLowerCase()) ?? '';
    if (!baseUnitId) {
      addError('baseUnit', 'الوحدة غير موجودة في وحدات الشركة.', rawUnit);
    }

    const rawCategory = getCell(row, 'category').trim();
    let categoryId: string | null = null;
    if (rawCategory.length > 0) {
      const matched =
        categoryByLookup.get(rawCategory) ??
        categoryByLookup.get(rawCategory.toLowerCase());
      if (!matched) {
        addError('category', 'التصنيف غير موجود في تصنيفات الشركة.', rawCategory);
      } else {
        categoryId = matched;
      }
    }

    const rawPrice = getCell(row, 'sellingPrice').trim();
    const sellingPrice = parsePiastres(rawPrice);
    if (sellingPrice === null) {
      addError('sellingPrice', 'سعر البيع غير صالح (يدعم الأرقام العربية أو الإنجليزية).', rawPrice);
    }

    const rawVat = getCell(row, 'vatPercent').trim();
    let vatRateBp: number | null = null;
    if (rawVat.length > 0) {
      vatRateBp = parseBasisPoints(rawVat);
      if (vatRateBp === null) {
        addError('vatPercent', 'نسبة الضريبة يجب أن تكون بين 0 و 100.', rawVat);
      }
    }

    const rawMinStock = getCell(row, 'minStock').trim();
    const minStockMilli = rawMinStock.length === 0 ? 0 : parseMilli(rawMinStock);
    if (minStockMilli === null) {
      addError('minStock', 'الحد الأدنى للمخزون غير صالح.', rawMinStock);
    }

    const rawBarcode = getCell(row, 'barcode').trim();
    if (rawBarcode.length > 0) {
      if (rawBarcode.includes('/') || rawBarcode.startsWith('__')) {
        addError('barcode', 'صيغة الباركود غير صالحة.', rawBarcode);
      } else if (existingBarcodeSet.has(rawBarcode)) {
        addError('barcode', 'الباركود مستخدم بالفعل لمنتج آخر في الكتالوج.', rawBarcode);
      } else if (seenCsvBarcodes.has(rawBarcode)) {
        addError('barcode', 'الباركود مكرر داخل ملف CSV.', rawBarcode);
      } else {
        seenCsvBarcodes.add(rawBarcode);
      }
    }

    const trackStock = parseBooleanCell(getCell(row, 'trackStock'), true);
    if (trackStock === null) {
      addError('trackStock', 'قيمة منطقية غير صالحة لـ trackStock.', getCell(row, 'trackStock'));
    }

    const allowNegativeStock = parseBooleanCell(getCell(row, 'allowNegativeStock'), true);
    if (allowNegativeStock === null) {
      addError(
        'allowNegativeStock',
        'قيمة منطقية غير صالحة لـ allowNegativeStock.',
        getCell(row, 'allowNegativeStock'),
      );
    }

    const isWeighed = parseBooleanCell(getCell(row, 'isWeighed'), false);
    if (isWeighed === null) {
      addError('isWeighed', 'قيمة منطقية غير صالحة لـ isWeighed.', getCell(row, 'isWeighed'));
    }

    const isActive = parseBooleanCell(getCell(row, 'isActive'), true);
    if (isActive === null) {
      addError('isActive', 'قيمة منطقية غير صالحة لـ isActive.', getCell(row, 'isActive'));
    }

    if (
      !rowHasError &&
      sellingPrice !== null &&
      minStockMilli !== null &&
      trackStock !== null &&
      allowNegativeStock !== null &&
      isWeighed !== null &&
      isActive !== null
    ) {
      validRows.push({
        rowNumber,
        name,
        nameEn: nullableCell(getCell(row, 'nameEn')),
        sku: nullableCell(getCell(row, 'sku')),
        categoryId,
        baseUnitId,
        sellingPrice,
        vatRateBp,
        minStockMilli,
        barcode: rawBarcode.length > 0 ? rawBarcode : null,
        trackStock,
        allowNegativeStock,
        isWeighed,
        isActive,
        etaItemType: nullableCell(getCell(row, 'etaItemType')),
        etaItemCode: nullableCell(getCell(row, 'etaItemCode')),
        etaTaxType: nullableCell(getCell(row, 'etaTaxType')),
        etaTaxSubtype: nullableCell(getCell(row, 'etaTaxSubtype')),
      });
    }
  }

  return {
    validRows,
    errors,
    totalDataRows: matrix.length - 1,
  };
}
