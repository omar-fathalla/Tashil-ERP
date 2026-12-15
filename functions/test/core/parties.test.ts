import { describe, expect, it } from "vitest";
import {
  buildCashCustomerDoc,
  CASH_CUSTOMER_ID,
  CASH_CUSTOMER_NAME,
  enforceCashCustomerProtection,
  isValidEgyptianPhone,
  normalizeDigitsToAscii,
  normalizeEgyptianPhone,
  normalizeOptionalIdDigits,
  parseAndNormalizePartyPhone,
  validateOfflineCustomerCreate,
} from "../../src/core/parties";
import { isValidUlid, nextUlid } from "../../src/core/ulid";
import {
  enforceSecondaryMasterGuards,
  parseUpsertMasterRequest,
} from "../../src/core/upsertMasterLogic";

describe("Parties domain logic (Step 08, core-schema §4, TAS2-29)", () => {
  const companyId = nextUlid();

  it("reserves a valid Crockford-Base32 ULID for the Cash Customer", () => {
    expect(isValidUlid(CASH_CUSTOMER_ID)).toBe(true);
    const doc = buildCashCustomerDoc({
      companyId,
      actorId: "owner-1",
      now: "SERVER_TS",
    });
    expect(doc.id).toBe(CASH_CUSTOMER_ID);
    expect(doc.name).toBe(CASH_CUSTOMER_NAME);
    expect(doc.phone).toBe("");
    expect(doc.creditLimit).toBe(0);
    expect(doc.isActive).toBe(true);
    expect(doc.isSystem).toBe(true);
    expect(doc.revision).toBe(1);
    expect(doc.deletedAt).toBeNull();
  });

  it("normalizes Egyptian mobile and landline phones to 01xxxxxxxxx", () => {
    expect(normalizeDigitsToAscii("٠١٠١٢٣٤٥٦٧٨")).toBe("01012345678");
    expect(normalizeDigitsToAscii("۰۱۱۱۲۳۴۵۶۷۸")).toBe("01112345678");

    expect(normalizeEgyptianPhone("")).toBe("");
    expect(normalizeEgyptianPhone("   ")).toBe("");
    expect(normalizeEgyptianPhone("+20 100-123-4567")).toBe("01001234567");
    expect(normalizeEgyptianPhone("0020 111 222 3333")).toBe("01112223333");
    expect(normalizeEgyptianPhone("0020 012 3456 7890")).toBe("01234567890");
    expect(normalizeEgyptianPhone("201551234567")).toBe("01551234567");
    expect(normalizeEgyptianPhone("2001551234567")).toBe("01551234567");
    expect(normalizeEgyptianPhone("1001234567")).toBe("01001234567");
    expect(normalizeEgyptianPhone("٠١٠١٢٣٤٥٦٧٨")).toBe("01012345678");
    expect(normalizeEgyptianPhone("+20 2 2345 6789")).toBe("0223456789");
    expect(normalizeEgyptianPhone("0020 2 2345 6789")).toBe("0223456789");

    expect(isValidEgyptianPhone("")).toBe(true);
    expect(isValidEgyptianPhone("01001234567")).toBe(true);
    expect(isValidEgyptianPhone("01112223333")).toBe(true);
    expect(isValidEgyptianPhone("01234567890")).toBe(true);
    expect(isValidEgyptianPhone("01551234567")).toBe(true);
    expect(isValidEgyptianPhone("0223456789")).toBe(true);
    expect(isValidEgyptianPhone("01301234567")).toBe(false);
    expect(isValidEgyptianPhone("0100123")).toBe(false);
    expect(isValidEgyptianPhone("abc")).toBe(false);

    expect(parseAndNormalizePartyPhone("+20 100 123 4567")).toBe("01001234567");
    expect(() => parseAndNormalizePartyPhone("01234")).toThrow();
  });

  it("validates optional ETA taxId (9 digits) and nationalId (14 digits)", () => {
    expect(normalizeOptionalIdDigits(null, "taxId")).toBeNull();
    expect(normalizeOptionalIdDigits("   ", "taxId")).toBeNull();
    expect(normalizeOptionalIdDigits("123-456-789", "taxId")).toBe("123456789");
    expect(normalizeOptionalIdDigits("٢٩٩٠١٠١٠١٠٠١٢٣", "nationalId")).toBe(
      "29901010100123"
    );
    expect(() => normalizeOptionalIdDigits("12345", "taxId")).toThrow();
    expect(() => normalizeOptionalIdDigits("12345", "nationalId")).toThrow();
  });

  it("blocks deleting, deactivating, or setting credit limit on Cash Customer", () => {
    expect(() =>
      enforceCashCustomerProtection({
        docId: CASH_CUSTOMER_ID,
        isDelete: true,
      })
    ).toThrow(/cannot be deleted/i);

    expect(() =>
      enforceCashCustomerProtection({
        docId: CASH_CUSTOMER_ID,
        isDelete: false,
        incomingData: { isActive: false },
      })
    ).toThrow(/cannot be deactivated/i);

    expect(() =>
      enforceCashCustomerProtection({
        docId: CASH_CUSTOMER_ID,
        isDelete: false,
        incomingData: { isActive: true, creditLimit: 5000 },
      })
    ).toThrow(/cannot have a credit limit/i);

    // Non-cash customers pass cleanly.
    expect(() =>
      enforceCashCustomerProtection({
        docId: nextUlid(),
        isDelete: true,
      })
    ).not.toThrow();
  });

  it("normalizes phones & ETA fields in upsertMasterLogic and guards Cash Customer", () => {
    const custId = nextUlid();
    const parsedCustomer = parseUpsertMasterRequest(
      {
        collection: "customers",
        id: custId,
        data: {
          name: "شركة النور للتجارة",
          phone: "+20 100-555-7788",
          buyerType: "B",
          taxId: "123-456-789",
          address: {
            country: "EG",
            governorate: "القاهرة",
            regionCity: "مدينة نصر",
            street: "شارع عباس العقاد",
            buildingNumber: "12",
          },
          creditLimit: 500000,
        },
      },
      companyId
    );
    expect(parsedCustomer.data?.phone).toBe("01005557788");
    expect(parsedCustomer.data?.taxId).toBe("123456789");
    expect((parsedCustomer.data?.address as Record<string, unknown>).country).toBe(
      "EG"
    );

    const supId = nextUlid();
    const parsedSupplier = parseUpsertMasterRequest(
      {
        collection: "suppliers",
        id: supId,
        data: {
          name: "مورد الجملة",
          phone: "٠١١٢٢٣٣٤٤٥٥",
          taxId: "987-654-321",
        },
      },
      companyId
    );
    expect(parsedSupplier.data?.phone).toBe("01122334455");
    expect(parsedSupplier.data?.taxId).toBe("987654321");

    expect(() =>
      enforceSecondaryMasterGuards({
        collection: "customers",
        docId: CASH_CUSTOMER_ID,
        isDelete: true,
        caller: {
          roleId: "owner",
          rolePermissions: [],
          enabledModules: ["core", "parties"],
          branchIds: [],
        },
      })
    ).toThrow(/cannot be deleted/i);
  });

  it("validates offline customer_create payloads for syncPush conversion", () => {
    const custId = nextUlid();
    const valid = validateOfflineCustomerCreate(
      {
        name: "أحمد محمود",
        phone: "٠١٢٣٤٥٦٧٨٩٠",
        buyerType: "P",
        creditLimit: 10000,
        createdBy: nextUlid(),
      },
      custId
    );
    expect(valid.ok).toBe(true);
    if (valid.ok) {
      expect(valid.referenceFields.phone).toBe("01234567890");
      expect(valid.referenceFields.creditLimit).toBe(10000);
      expect(valid.referenceFields.isActive).toBe(true);
    }

    expect(
      validateOfflineCustomerCreate({ name: "عميل نقدي" }, CASH_CUSTOMER_ID)
    ).toEqual({ ok: false, reason: "cannot_overwrite_cash_customer" });

    expect(
      validateOfflineCustomerCreate({ name: "أحمد", phone: "123" }, custId)
    ).toEqual({ ok: false, reason: "invalid_customer_phone" });

    expect(
      validateOfflineCustomerCreate(
        { name: "أحمد", taxId: "123" },
        custId
      )
    ).toEqual({ ok: false, reason: "invalid_customer_eta_id" });

    expect(validateOfflineCustomerCreate({ name: "  " }, custId)).toEqual({
      ok: false,
      reason: "invalid_customer_create_payload",
    });
  });
});
