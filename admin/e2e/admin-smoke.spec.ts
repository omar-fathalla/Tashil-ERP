import { expect, test } from '@playwright/test';

const AUTH_EMULATOR_URL = 'http://127.0.0.1:9099';
const FIRESTORE_EMULATOR_URL = 'http://127.0.0.1:8080';
const FUNCTIONS_EMULATOR_URL =
  'http://127.0.0.1:5001/tashil-erp-dev/europe-west1';
const EMU_API_KEY = 'demo-tashil-erp-dev';
const PROJECT_ID = 'tashil-erp-dev';

interface SeededEnvironment {
  readonly ownerEmail: string;
  readonly ownerPassword: string;
  readonly ownerIdToken: string;
  readonly cashierEmail: string;
  readonly cashierPassword: string;
  readonly primaryCompanyId: string;
  readonly primaryCompanyName: string;
  readonly secondaryCompanyName: string;
  readonly branchName: string;
}

async function authSignUp(
  email: string,
  password: string,
  displayName: string,
): Promise<{ localId: string; idToken: string }> {
  const response = await fetch(
    `${AUTH_EMULATOR_URL}/identitytoolkit.googleapis.com/v1/accounts:signUp?key=${EMU_API_KEY}`,
    {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        email,
        password,
        displayName,
        returnSecureToken: true,
      }),
    },
  );
  const json = (await response.json()) as {
    localId?: string;
    idToken?: string;
    error?: unknown;
  };
  if (!response.ok || !json.localId || !json.idToken) {
    throw new Error(`Auth signUp failed: ${JSON.stringify(json)}`);
  }
  return { localId: json.localId, idToken: json.idToken };
}

async function authSignIn(email: string, password: string): Promise<string> {
  const response = await fetch(
    `${AUTH_EMULATOR_URL}/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=${EMU_API_KEY}`,
    {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ email, password, returnSecureToken: true }),
    },
  );
  const json = (await response.json()) as { idToken?: string; error?: unknown };
  if (!response.ok || !json.idToken) {
    throw new Error(`Auth signIn failed: ${JSON.stringify(json)}`);
  }
  return json.idToken;
}

async function callCallable<T>(
  name: string,
  idToken: string,
  data: Record<string, unknown>,
): Promise<T> {
  const response = await fetch(`${FUNCTIONS_EMULATOR_URL}/${name}`, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      Authorization: `Bearer ${idToken}`,
    },
    body: JSON.stringify({ data }),
  });
  const json = (await response.json()) as { result?: T; error?: unknown };
  if (!response.ok || json.error || json.result === undefined) {
    throw new Error(`Callable ${name} failed: ${JSON.stringify(json)}`);
  }
  return json.result;
}

async function listFirestoreProducts(
  companyId: string,
  idToken: string,
): Promise<
  readonly {
    name?: { stringValue?: string };
    sellingPrice?: { integerValue?: string };
    revision?: { integerValue?: string };
  }[]
> {
  const response = await fetch(
    `${FIRESTORE_EMULATOR_URL}/v1/projects/${PROJECT_ID}/databases/(default)/documents/companies/${companyId}/products`,
    {
      headers: {
        Authorization: `Bearer ${idToken}`,
      },
    },
  );
  const json = (await response.json()) as {
    documents?: {
      fields?: {
        name?: { stringValue?: string };
        sellingPrice?: { integerValue?: string };
        revision?: { integerValue?: string };
      };
    }[];
  };
  if (!response.ok) {
    throw new Error(`Firestore list products failed: ${JSON.stringify(json)}`);
  }
  return (json.documents ?? []).map((doc) => doc.fields ?? {});
}

async function seedEmulatorScenario(): Promise<SeededEnvironment> {
  const uniqueSuffix = Date.now().toString(36).slice(-5).toUpperCase();
  const ownerEmail = `owner.${uniqueSuffix.toLowerCase()}@tashil.eg`;
  const ownerPassword = 'Password123!';
  const cashierEmail = `cashier.${uniqueSuffix.toLowerCase()}@tashil.eg`;
  const cashierPassword = 'Password123!';

  const owner = await authSignUp(ownerEmail, ownerPassword, 'عمر فتح الله');
  const cashier = await authSignUp(cashierEmail, cashierPassword, 'محمود الكاشير');

  const primaryCompanyName = `متجر النيل ${uniqueSuffix}`;
  const secondaryCompanyName = `شركة الدلتا ${uniqueSuffix}`;
  const branchName = 'الفرع الرئيسي';

  const company1 = await callCallable<{ companyId: string; branchId: string }>(
    'createCompany',
    owner.idToken,
    {
      code: `N${uniqueSuffix}`,
      legalName: `شركة النيل ش.م.م ${uniqueSuffix}`,
      tradeName: primaryCompanyName,
      branchName,
      branchCode: 'MAIN',
      ownerDisplayName: 'عمر فتح الله',
      ownerPin: '1234',
      modules: ['core', 'products', 'inventory', 'cash_shifts', 'pos'],
    },
  );
  const ownerTokenCompany1 = await authSignIn(ownerEmail, ownerPassword);

  await callCallable('upsertMaster', ownerTokenCompany1, {
    collection: 'units',
    id: '01ARZ3NDEKTSV4RRFFQ69G5FAV',
    data: { name: 'قطعة', etaUnitCode: 'EA', decimals: 0 },
  });
  await callCallable('upsertMaster', ownerTokenCompany1, {
    collection: 'categories',
    id: '01ARZ3NDEKTSV4RRFFQ69G5FAW',
    data: { name: 'مشروبات', parentId: null, sortOrder: 1, isActive: true },
  });

  await callCallable('upsertMember', ownerTokenCompany1, {
    displayName: 'محمود الكاشير',
    uid: cashier.localId,
    roleId: 'cashier',
    branchIds: [company1.branchId],
    status: 'active',
  });

  await callCallable<{ companyId: string }>('createCompany', ownerTokenCompany1, {
    code: `D${uniqueSuffix}`,
    legalName: `شركة الدلتا ش.م.م ${uniqueSuffix}`,
    tradeName: secondaryCompanyName,
    branchName: 'فرع الدلتا',
    branchCode: 'DLT',
    ownerDisplayName: 'عمر فتح الله',
    modules: ['core', 'products', 'inventory', 'cash_shifts', 'pos'],
  });

  // Restore active claims to company 1 for deterministic initial login state.
  await callCallable('refreshClaims', ownerTokenCompany1, {
    companyId: company1.companyId,
  });
  const finalOwnerToken = await authSignIn(ownerEmail, ownerPassword);

  return {
    ownerEmail,
    ownerPassword,
    ownerIdToken: finalOwnerToken,
    cashierEmail,
    cashierPassword,
    primaryCompanyId: company1.companyId,
    primaryCompanyName,
    secondaryCompanyName,
    branchName,
  };
}

test.describe('Mini Admin Emulator Smoke Suite', () => {
  let seeded: SeededEnvironment;

  test.beforeAll(async () => {
    seeded = await seedEmulatorScenario();
  });

  test('login, list companies & branches, create/edit product, and verify Firestore emulator data', async ({
    page,
  }) => {
    await page.goto('/');
    await expect(page).toHaveURL(/\/login$/);
    await expect(page.locator('html')).toHaveAttribute('dir', 'rtl');

    // Invalid login renders localized error message
    await page.locator('input[type="email"]').fill(seeded.ownerEmail);
    await page.locator('input[type="password"]').fill('WrongPassword99');
    await page.getByRole('button', { name: 'تسجيل الدخول' }).click();
    await expect(page.getByRole('alert')).toContainText('غير صحيحة');

    // Valid owner login redirects to /overview
    await page.locator('input[type="password"]').fill(seeded.ownerPassword);
    await page.getByRole('button', { name: 'تسجيل الدخول' }).click();
    await expect(page).toHaveURL(/\/overview$/);

    // Overview lists active company, role, and branch
    await expect(page.locator('.overview-page')).toContainText(seeded.primaryCompanyName);
    await expect(page.locator('.overview-page')).toContainText('مالك الشركة');
    await expect(page.locator('.overview-page')).toContainText(seeded.branchName);

    // Company switcher contains both seeded companies
    await page.getByRole('combobox', { name: 'اختيار الشركة النشطة' }).click();
    await expect(page.getByRole('option', { name: seeded.primaryCompanyName })).toBeVisible();
    await expect(page.getByRole('option', { name: seeded.secondaryCompanyName })).toBeVisible();
    await page.keyboard.press('Escape');

    // Navigate to Products & create a product using Arabic-Indic decimals
    await page.locator('a[href="/products"]').click();
    await expect(page).toHaveURL(/\/products$/);

    await page.getByLabel('اسم المنتج').fill('تمر سكري ملكي');
    await page.getByLabel('كود الصنف (SKU)').fill('DATE-01');
    await page.getByLabel('سعر البيع (ج.م)').fill('٤٥٫٥٠');
    await page.getByLabel('نسبة الضريبة المخصصة % (اختياري)').fill('١٤');
    await page.getByRole('button', { name: 'إضافة المنتج' }).click();

    await expect(page.getByRole('status')).toContainText('45.50 ج.م');
    await expect(page.locator('table.data-table')).toContainText('تمر سكري ملكي');
    await expect(page.locator('table.data-table')).toContainText('4550 ق');

    // Verify product document in Firestore emulator REST API directly
    const createdDocs = await listFirestoreProducts(
      seeded.primaryCompanyId,
      seeded.ownerIdToken,
    );
    const createdProduct = createdDocs.find(
      (doc) => doc.name?.stringValue === 'تمر سكري ملكي',
    );
    expect(createdProduct?.sellingPrice?.integerValue).toBe('4550');

    // Edit the product and verify updated price & revision in Firestore emulator
    await page
      .locator('tr', { hasText: 'تمر سكري ملكي' })
      .getByRole('button', { name: 'تعديل' })
      .click();
    await page.getByLabel('اسم المنتج').fill('تمر سكري ممتاز');
    await page.getByLabel('سعر البيع (ج.م)').fill('52.00');
    await page.getByRole('button', { name: 'حفظ تعديلات المنتج' }).click();

    await expect(page.getByRole('status')).toContainText('52.00 ج.م');
    await expect(page.locator('table.data-table')).toContainText('تمر سكري ممتاز');

    const updatedDocs = await listFirestoreProducts(
      seeded.primaryCompanyId,
      seeded.ownerIdToken,
    );
    const updatedProduct = updatedDocs.find(
      (doc) => doc.name?.stringValue === 'تمر سكري ممتاز',
    );
    expect(updatedProduct?.sellingPrice?.integerValue).toBe('5200');
    expect(updatedProduct?.revision?.integerValue).toBe('2');

    // Reload preserves Firestore-backed changes
    await page.reload();
    await expect(page.locator('table.data-table')).toContainText('تمر سكري ممتاز');
    await expect(page.locator('table.data-table')).toContainText('52.00 ج.م');

    // Sign out cleanly
    await page.getByRole('button', { name: 'تسجيل الخروج' }).click();
    await expect(page).toHaveURL(/\/login$/);
  });

  test('enforces real cashier RBAC on Firebase Emulator Auth + Roles', async ({ page }) => {
    await page.goto('/login');
    await page.locator('input[type="email"]').fill(seeded.cashierEmail);
    await page.locator('input[type="password"]').fill(seeded.cashierPassword);
    await page.getByRole('button', { name: 'تسجيل الدخول' }).click();
    await expect(page).toHaveURL(/\/overview$/);

    const nav = page.locator('nav');
    await expect(nav).toContainText('نظرة عامة');
    await expect(nav).not.toContainText('الشركات والفروع');
    await expect(nav).not.toContainText('المستخدمون والأدوار');
    await expect(nav).not.toContainText('المنتجات والأسعار');
    await expect(nav).not.toContainText('أجهزة نقطة البيع');

    for (const restrictedRoute of ['/companies', '/members', '/products', '/devices']) {
      await page.goto(restrictedRoute);
      await expect(page).toHaveURL(/\/overview$/);
    }
  });
});
