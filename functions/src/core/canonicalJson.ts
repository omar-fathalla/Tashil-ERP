/**
 * Canonical JSON serializer (`hash_v1`, sync-strategy §2.3 & §10.6, core-schema §1.5).
 *
 * Rules:
 * - Object keys sorted lexicographically by UTF-16 code unit.
 * - Top-level server-added fields (`serverReceivedAt`, `flags`) omitted.
 * - Integers only (non-integer floats rejected to match Dart & SQLite int rules).
 * - Date objects serialized as ISO-8601 UTC with milliseconds.
 * - Compact JSON with zero insignificant whitespace.
 */
export const HASH_VERSION = "hash_v1" as const;

export const SERVER_ONLY_FIELDS: ReadonlySet<string> = new Set([
  "serverReceivedAt",
  "flags",
]);

function serializeValue(value: unknown, isTopLevel: boolean): string {
  if (value === null) return "null";

  if (typeof value === "boolean") {
    return value ? "true" : "false";
  }

  if (typeof value === "number") {
    if (!Number.isFinite(value) || !Number.isInteger(value)) {
      throw new RangeError(
        `canonicalJson allows integers only, got non-integer number: ${value}`
      );
    }
    return Object.is(value, -0) ? "0" : String(value);
  }

  if (typeof value === "string") {
    return JSON.stringify(value);
  }

  if (value instanceof Date) {
    return JSON.stringify(value.toISOString());
  }

  if (Array.isArray(value)) {
    const items = value.map((item) => serializeValue(item, false));
    return `[${items.join(",")}]`;
  }

  if (typeof value === "object") {
    const record = value as Record<string, unknown>;
    const keys = Object.keys(record)
      .filter((key) => {
        if (record[key] === undefined) return false;
        if (isTopLevel && SERVER_ONLY_FIELDS.has(key)) return false;
        return true;
      })
      .sort();

    const pairs = keys.map(
      (key) => `${JSON.stringify(key)}:${serializeValue(record[key], false)}`
    );
    return `{${pairs.join(",")}}`;
  }

  throw new TypeError(`Unsupported value type in canonicalJson: ${typeof value}`);
}

export function canonicalJson(value: unknown): string {
  return serializeValue(value, true);
}
