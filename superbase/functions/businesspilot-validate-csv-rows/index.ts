import { createClient } from "npm:@supabase/supabase-js@2";

// BusinessPilot 11E-K: read-only mapped CSV row validation (no database writes).
// First MVP slice only: CSV text sent from the authenticated Flutter client.
// Does not store files, rows, mapping templates, or import jobs.

const HEADERS = {
  "Access-Control-Allow-Origin": "*", // Restrict to allowed app origins before production.
  "Access-Control-Allow-Headers": "authorization, apikey, x-client-info, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Cache-Control": "no-store",
  "Content-Type": "application/json; charset=utf-8",
};
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const MAX_REQUEST_BYTES = 180_000;
const MAX_CSV_BYTES = 160_000;
const MAX_ROWS = 500;
const MAX_COLUMNS = 80;
const MAX_FIELD_CHARS = 10_000;

function reply(status: number, body: Record<string, unknown>): Response {
  return new Response(JSON.stringify(body), { status, headers: HEADERS });
}
function key(kind: "SUPABASE_PUBLISHABLE_KEYS" | "SUPABASE_SECRET_KEYS", legacy: string): string | null {
  const raw = Deno.env.get(kind);
  if (raw) {
    try {
      const parsed = JSON.parse(raw);
      if (typeof parsed.default === "string" && parsed.default) return parsed.default;
    } catch { /* use legacy env fallback */ }
  }
  return Deno.env.get(legacy) || null;
}

// Standards-oriented delimiter-separated parser: supports escaped quotes,
// embedded newlines and CRLF. It deliberately refuses unclosed quotes.
function parseCsv(input: string, separator: string): string[][] {
  const rows: string[][] = [];
  let fields: string[] = [];
  let current = "";
  let quoted = false;
  let closedQuote = false;
  let atFieldStart = true;
  const finishField = () => {
    fields.push(current);
    if (fields.length > MAX_COLUMNS) throw new Error("too_many_columns");
    current = "";
    quoted = false;
    closedQuote = false;
    atFieldStart = true;
  };
  const finishRow = () => {
    finishField();
    if (!(fields.length === 1 && fields[0].trim() === "")) {
      rows.push(fields);
      if (rows.length > MAX_ROWS + 1) throw new Error("too_many_rows");
    }
    fields = [];
  };
  for (let i = 0; i < input.length; i++) {
    const c = input[i];
    if (quoted) {
      if (c === '"') {
        if (input[i + 1] === '"') {
          current += '"';
          i++;
        } else {
          quoted = false;
          closedQuote = true;
        }
      } else {
        current += c;
      }
    } else if (c === separator || c === "\n" || c === "\r") {
      if (c === separator) finishField();
      else {
        if (c === "\r" && input[i + 1] === "\n") i++;
        finishRow();
      }
    } else if (c === '"' && atFieldStart) {
      quoted = true;
      atFieldStart = false;
    } else {
      if (closedQuote) throw new Error("malformed_csv_quote");
      if (c === '"') throw new Error("malformed_csv_quote");
      current += c;
      atFieldStart = false;
    }
    if (current.length > MAX_FIELD_CHARS) throw new Error("field_too_long");
  }
  if (quoted) throw new Error("unclosed_csv_quote");
  if (fields.length || current.length || closedQuote) finishRow();
  return rows;
}
function guessDelimiter(text: string): string {
  // Only inspect the first logical header line, ignoring delimiters in quotes.
  const counts: Record<string, number> = { ",": 0, ";": 0, "\t": 0 };
  let quoted = false;
  for (let i = 0; i < text.length; i++) {
    const c = text[i];
    if (c === '"') {
      if (quoted && text[i + 1] === '"') i++;
      else quoted = !quoted;
    } else if (!quoted && (c === "\r" || c === "\n")) break;
    else if (!quoted && Object.prototype.hasOwnProperty.call(counts, c)) counts[c]++;
  }
  return Object.keys(counts).sort((a, b) => counts[b] - counts[a])[0];
}
// Exact canonical fields accepted by the current Flutter mapping screen.
const CANONICAL = new Set([
  "transaction_id", "transaction_date", "total_amount", "tax_amount",
  "discount_amount", "currency", "store", "payment_method",
  "transaction_type", "product_name", "quantity", "unit_price",
]);
const REQUIRED = ["transaction_id", "transaction_date", "total_amount"];
const MAX_ISSUES = 20;
const CURRENCY_CODE = /^[A-Z]{3}$/;

function parseMoney(raw: string, decimalSeparator: "." | ","): number | null {
  const value = raw.trim();
  if (!value) return null;
  let canonical: string;
  if (decimalSeparator === ".") {
    if (!/^-?(?:\d+|\d{1,3}(?:,\d{3})+)(?:\.\d{1,4})?$/.test(value)) return null;
    canonical = value.replaceAll(",", "");
  } else {
    if (!/^-?(?:\d+|\d{1,3}(?:\.\d{3})+)(?:,\d{1,4})?$/.test(value)) return null;
    canonical = value.replaceAll(".", "").replace(",", ".");
  }
  const n = Number(canonical);
  // BusinessPilot is not yet a multi-currency FX engine. No conversion is done.
  return Number.isFinite(n) && Math.abs(n) < 1_000_000_000_000 ? n : null;
}
function parseDate(raw: string, format: "ISO" | "DMY" | "MDY"): string | null {
  const str = raw.trim();
  let year: number;
  let month: number;
  let day: number;
  if (format === "ISO") {
    if (!/^\d{4}-\d{2}-\d{2}$/.test(str)) return null;
    [year, month, day] = str.split("-").map(Number);
  } else {
    if (!/^\d{2}\/\d{2}\/\d{4}$/.test(str)) return null;
    const [a, b, y] = str.split("/").map(Number);
    year = y;
    month = format === "DMY" ? b : a;
    day = format === "DMY" ? a : b;
  }
  if (year < 1900 || year > 2200 || month < 1 || month > 12 || day < 1 || day > 31) return null;
  const dt = new Date(Date.UTC(year, month - 1, day));
  if (dt.getUTCFullYear() !== year || dt.getUTCMonth() + 1 !== month || dt.getUTCDate() !== day) return null;
  return `${year.toString().padStart(4, "0")}-${month.toString().padStart(2, "0")}-${day.toString().padStart(2, "0")}`;
}

// Important: rows are interpreted as ONE TRANSACTION PER ROW, not one item
// per row or daily aggregates. CSV exports with other grains need a
// separate import mode, not this validator.
function validateCsv(
  csvText: string,
  mapping: Record<string, unknown>,
  dateFormat: "ISO" | "DMY" | "MDY",
  decimalSeparator: "." | ",",
  defaultCurrency: string,
): Record<string, unknown> {
  const clean = csvText.replace(/^\uFEFF/, "");
  const rows = parseCsv(clean, guessDelimiter(clean));
  if (rows.length < 2) throw new Error("header_or_data_missing");
  const headers = rows[0].map(h => h.trim());
  if (headers.length < 2 || headers.some(h => !h || h.length > 120)) throw new Error("invalid_headers");
  if (new Set(headers).size !== headers.length) throw new Error("duplicate_headers");

  const mapped = new Map<string, number>();
  const usedIndices = new Set<number>();
  for (const [canonical, selected] of Object.entries(mapping)) {
    if (!CANONICAL.has(canonical) || typeof selected !== "string" || !selected.trim()) throw new Error("invalid_mapping");
    const index = headers.indexOf(selected);
    if (index < 0 || usedIndices.has(index)) throw new Error("invalid_mapping");
    usedIndices.add(index);
    mapped.set(canonical, index);
  }
  if (REQUIRED.some(field => !mapped.has(field))) throw new Error("missing_required_mapping");
  if (!CURRENCY_CODE.test(defaultCurrency)) throw new Error("invalid_default_currency");

  let valid = 0;
  let invalid = 0;
  let duplicateWithinFile = 0;
  const seen = new Set<string>();
  const issueList: Array<{ row: number; code: string }> = [];
  const addIssue = (row: number, code: string) => {
    if (issueList.length < MAX_ISSUES) issueList.push({ row, code });
  };
  let sales = 0;
  let refunds = 0;
  for (let index = 1; index < rows.length; index++) {
    const row = rows[index];
    const rowNum = index + 1; // CSV row including header
    let rowError = false;
    const bad = (code: string) => { rowError = true; addIssue(rowNum, code); };
    if (row.length !== headers.length) { bad("column_count_mismatch"); invalid++; continue; }
    const get = (field: string) => mapped.has(field) ? row[mapped.get(field)!].trim() : "";
    const id = get("transaction_id");
    if (!id || id.length > 120) bad("invalid_transaction_id");
    if (id) {
      if (seen.has(id)) { duplicateWithinFile++; bad("duplicate_transaction_id_in_file"); }
      else seen.add(id);
    }
    if (parseDate(get("transaction_date"), dateFormat) === null) bad("invalid_transaction_date");
    const amount = parseMoney(get("total_amount"), decimalSeparator);
    if (amount === null || amount < 0) bad("invalid_total_amount");
    for (const field of ["tax_amount", "discount_amount", "unit_price"]) {
      if (mapped.has(field) && get(field)) {
        const num = parseMoney(get(field), decimalSeparator);
        if (num === null || num < 0) bad(`invalid_${field}`);
      }
    }
    if (mapped.has("quantity") && get("quantity")) {
      const qty = parseMoney(get("quantity"), decimalSeparator);
      if (qty === null || qty < 0) bad("invalid_quantity");
    }
    const cur = get("currency").toUpperCase() || defaultCurrency;
    if (!CURRENCY_CODE.test(cur)) bad("invalid_currency");
    const kind = get("transaction_type").toUpperCase() || "SALE";
    if (kind !== "SALE" && kind !== "REFUND") bad("invalid_transaction_type");
    if (rowError) invalid++;
    else {
      valid++;
      if (kind === "SALE") sales++;
      else refunds++;
    }
  }
  return {
    success: true,
    validation_only: true,
    database_writes: 0,
    dataset_grain: "transaction",
    format: "csv",
    rows_inspected: rows.length - 1,
    valid_rows: valid,
    invalid_rows: invalid,
    duplicate_ids_within_file: duplicateWithinFile,
    sales_valid: sales,
    refunds_valid: refunds,
    issues: issueList,
    all_rows_valid: invalid === 0,
    // No database duplicate lookup or FX/tax conversion in this read-only step.
    database_duplicate_check: "not_performed",
    normalization_applied: { date_format: dateFormat, decimal_separator: decimalSeparator, default_currency: defaultCurrency },
  };
}

Deno.serve(async (req: Request): Promise<Response> => {
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: HEADERS });
  if (req.method !== "POST") return reply(405, { success: false, error: "Method not allowed" });
  try {
    const raw = await req.text();
    if (new TextEncoder().encode(raw).length > MAX_REQUEST_BYTES) return reply(413, { success: false, error: "request_too_large", database_writes: 0 });
    let body: unknown;
    try { body = JSON.parse(raw); } catch { return reply(400, { success: false, error: "invalid_json", database_writes: 0 }); }
    if (!body || typeof body !== "object" || Array.isArray(body)) return reply(400, { success: false, error: "invalid_request", database_writes: 0 });
    const data = body as Record<string, unknown>;
    if (typeof data.business_id !== "string" || !UUID.test(data.business_id) ||
        typeof data.csv_text !== "string" || new TextEncoder().encode(data.csv_text).length > MAX_CSV_BYTES ||
        !data.mapping || typeof data.mapping !== "object" || Array.isArray(data.mapping) ||
        !["ISO", "DMY", "MDY"].includes(data.date_format as string) ||
        ![".", ","].includes(data.decimal_separator as string) ||
        typeof data.default_currency !== "string") {
      return reply(400, { success: false, error: "invalid_validation_request", database_writes: 0 });
    }
    const authorization = req.headers.get("authorization") || "";
    if (!/^Bearer\s+\S+$/i.test(authorization)) return reply(401, { success: false, error: "authentication_required", database_writes: 0 });
    const supabaseUrl = Deno.env.get("SUPABASE_URL");
    const publishableKey = key("SUPABASE_PUBLISHABLE_KEYS", "SUPABASE_ANON_KEY");
    if (!supabaseUrl || !publishableKey) return reply(503, { success: false, error: "server_not_configured", database_writes: 0 });
    const jwt = authorization.replace(/^Bearer\s+/i, "");
    const client = createClient(supabaseUrl, publishableKey, {
      global: { headers: { Authorization: `Bearer ${jwt}` } },
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const { data: identity, error: identityError } = await client.auth.getUser(jwt);
    if (identityError || !identity.user) return reply(401, { success: false, error: "authentication_failed", database_writes: 0 });
    const { data: business, error: businessError } = await client.from("businesses")
      .select("id").eq("id", data.business_id).eq("owner_id", identity.user.id).maybeSingle();
    if (businessError || !business) return reply(403, { success: false, error: "business_not_accessible", database_writes: 0 });
    const allowedErrors = new Set(["too_many_columns", "too_many_rows", "field_too_long", "malformed_csv_quote",
      "unclosed_csv_quote", "header_or_data_missing", "invalid_headers", "duplicate_headers",
      "invalid_mapping", "missing_required_mapping", "invalid_default_currency"]);
    try {
      return reply(200, validateCsv(data.csv_text, data.mapping as Record<string, unknown>,
        data.date_format as "ISO" | "DMY" | "MDY", data.decimal_separator as "." | ",",
        data.default_currency.toUpperCase()));
    } catch (error) {
      const code = error instanceof Error && allowedErrors.has(error.message) ? error.message : "invalid_csv";
      return reply(422, { success: false, error: code, database_writes: 0 });
    }
  } catch {
    return reply(500, { success: false, error: "csv_validation_failed", database_writes: 0 });
  }
});
