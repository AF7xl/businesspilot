import { createClient } from "npm:@supabase/supabase-js@2";

// BusinessPilot 11E-Q: securely prepare import-job metadata after full CSV validation.
// No sales rows, uploaded bytes, or external systems are changed.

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


const MAX_BODY_BYTES = 180_000;
const UUID_RX = UUID;
const allowedErrors = new Set([
  "too_many_columns", "too_many_rows", "field_too_long", "malformed_csv_quote",
  "unclosed_csv_quote", "header_or_data_missing", "invalid_headers", "duplicate_headers",
  "invalid_mapping", "missing_required_mapping", "invalid_default_currency",
]);

function object(value: unknown): value is Record<string, unknown> {
  return value !== null && typeof value === "object" && !Array.isArray(value);
}
function digestHex(bytes: Uint8Array): Promise<string> {
  return crypto.subtle.digest("SHA-256", bytes).then((digest) =>
    Array.from(new Uint8Array(digest)).map((x) => x.toString(16).padStart(2, "0")).join(""));
}


// Step 11E-T: inspect a prepared CSV job with normalized data, WITHOUT writes.
// Execution is intentionally not exposed in this endpoint.
Deno.serve(async (req: Request): Promise<Response> => {
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: HEADERS });
  if (req.method !== "POST") return reply(405, { success: false, error: "Method not allowed" });
  try {
    const raw = await req.text();
    if (new TextEncoder().encode(raw).length > MAX_BODY_BYTES) return reply(413, { success: false, error: "request_too_large" });
    let input: unknown;
    try { input = JSON.parse(raw); } catch { return reply(400, { success: false, error: "invalid_json" }); }
    if (!object(input)) return reply(400, { success: false, error: "invalid_request" });
    const { business_id, job_id, csv_text, date_format, decimal_separator, default_currency } = input;
    if (typeof business_id !== "string" || !UUID_RX.test(business_id) ||
        typeof job_id !== "string" || !UUID_RX.test(job_id) ||
        typeof csv_text !== "string" || !csv_text.length ||
        new TextEncoder().encode(csv_text).length > MAX_CSV_BYTES ||
        !["ISO", "DMY", "MDY"].includes(date_format as string) ||
        ![".", ","].includes(decimal_separator as string) ||
        typeof default_currency !== "string" || !CURRENCY_CODE.test(default_currency)) {
      return reply(400, { success: false, error: "invalid_preview_request", database_sales_writes: 0 });
    }
    const bearer = req.headers.get("authorization") || "";
    if (!/^Bearer\s+\S+$/i.test(bearer)) return reply(401, { success: false, error: "authentication_required" });
    const url = Deno.env.get("SUPABASE_URL");
    const anonKey = key("SUPABASE_PUBLISHABLE_KEYS", "SUPABASE_ANON_KEY");
    const secretKey = key("SUPABASE_SECRET_KEYS", "SUPABASE_SERVICE_ROLE_KEY");
    if (!url || !anonKey || !secretKey) return reply(503, { success: false, error: "server_not_configured" });
    const jwt = bearer.replace(/^Bearer\s+/i, "");
    const userClient = createClient(url, anonKey, {
      global: { headers: { Authorization: `Bearer ${jwt}` } },
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const { data: identity, error: authError } = await userClient.auth.getUser(jwt);
    if (authError || !identity.user) return reply(401, { success: false, error: "authentication_failed" });
    const { data: business, error: businessError } = await userClient.from("businesses")
      .select("id").eq("id", business_id).eq("owner_id", identity.user.id).maybeSingle();
    if (businessError || !business) return reply(403, { success: false, error: "business_not_accessible" });
    const admin = createClient(url, secretKey, { auth: { persistSession: false, autoRefreshToken: false } });
    const { data: job, error: jobError } = await admin.from("spreadsheet_import_jobs")
      .select("id,business_id,source_id,mapping_template_id,dataset_type,original_format,status,total_rows,file_sha256,import_key,imported_rows")
      .eq("id", job_id).eq("business_id", business_id).eq("dataset_type", "sales_transactions")
      .eq("original_format", "csv").maybeSingle();
    if (jobError || !job) return reply(404, { success: false, error: "prepared_job_not_found", database_sales_writes: 0 });
    if (job.status !== "created" || job.imported_rows !== 0) {
      return reply(409, { success: false, error: "job_not_ready", database_sales_writes: 0 });
    }
    const hash = await digestHex(new TextEncoder().encode(csv_text));
    if (hash !== job.file_sha256) {
      return reply(409, { success: false, error: "file_does_not_match_job", database_sales_writes: 0 });
    }
    // The locale options must match the exact prepared job's idempotency key.
    const importIdentity = `${hash}|${job.mapping_template_id}|${date_format}|${decimal_separator}|${default_currency}`;
    const expectedKey = `csv_${await digestHex(new TextEncoder().encode(importIdentity))}`;
    if (expectedKey !== job.import_key) {
      return reply(409, { success: false, error: "format_or_template_does_not_match_job", database_sales_writes: 0 });
    }
    const { data: template, error: templateError } = await admin.from("spreadsheet_mapping_templates")
      .select("id,business_id,source_id,dataset_type,is_active,column_mapping")
      .eq("id", job.mapping_template_id).eq("business_id", business_id)
      .eq("source_id", job.source_id).eq("dataset_type", "sales_transactions")
      .eq("is_active", true).maybeSingle();
    if (templateError || !template || !object(template.column_mapping)) {
      return reply(409, { success: false, error: "mapping_template_unavailable", database_sales_writes: 0 });
    }
    const { data: source, error: sourceError } = await admin.from("business_data_sources")
      .select("id").eq("id", job.source_id).eq("business_id", business_id)
      .eq("source_kind", "spreadsheet").eq("status", "active").maybeSingle();
    if (sourceError || !source) return reply(409, { success: false, error: "source_unavailable", database_sales_writes: 0 });
    let validation: Record<string, unknown>;
    let normalized: Array<Record<string, unknown>>;
    try {
      validation = validateCsv(csv_text, template.column_mapping as Record<string, unknown>,
        date_format as "ISO" | "DMY" | "MDY", decimal_separator as "." | ",", default_currency);
      if (validation.all_rows_valid !== true || validation.invalid_rows !== 0 || validation.duplicate_ids_within_file !== 0) {
        return reply(422, { success: false, error: "invalid_csv_rows", invalid_rows: validation.invalid_rows,
          issues: validation.issues, database_sales_writes: 0 });
      }
      const rawRows = parseCsv(csv_text.replace(/^\uFEFF/, ""), guessDelimiter(csv_text.replace(/^\uFEFF/, "")));
      const headers = rawRows[0].map(h => h.trim());
      const map = template.column_mapping as Record<string, string>;
      normalized = rawRows.slice(1).map(row => {
        const get = (field: string): string => {
          const h = map[field];
          return typeof h === "string" && headers.includes(h) ? row[headers.indexOf(h)].trim() : "";
        };
        const type = get("transaction_type").toUpperCase() || "SALE";
        const decimal = decimal_separator as "." | ",";
        return {
          external_transaction_id: get("transaction_id"),
          transaction_date: parseDate(get("transaction_date"), date_format as "ISO" | "DMY" | "MDY"),
          transaction_type: type,
          total_amount: parseMoney(get("total_amount"), decimal),
          tax_amount: get("tax_amount") ? parseMoney(get("tax_amount"), decimal) : null,
          discount_amount: get("discount_amount") ? parseMoney(get("discount_amount"), decimal) : null,
          currency: get("currency").toUpperCase() || default_currency,
          store_name: get("store") || null,
          payment_method: get("payment_method") || null,
        };
      });
    } catch (e) {
      const code = e instanceof Error && allowedErrors.has(e.message) ? e.message : "invalid_csv";
      return reply(422, { success: false, error: code, database_sales_writes: 0 });
    }
    if (normalized.length < 1 || normalized.length > 100 || normalized.length !== job.total_rows) {
      return reply(422, { success: false, error: "batch_size_or_row_count_mismatch", database_sales_writes: 0 });
    }
    // Data stays inside the function. Return aggregates only; no customer/receipt IDs.
    const countByCurrency: Record<string, number> = {};
    for (const row of normalized) {
      const currency = row.currency as string;
      countByCurrency[currency] = (countByCurrency[currency] ?? 0) + 1;
    }
    return reply(200, {
      success: true,
      preview_only: true,
      import_enabled: false,
      database_sales_writes: 0,
      job_status: job.status,
      normalized_rows: normalized.length,
      sales: normalized.filter(r => r.transaction_type === "SALE").length,
      refunds: normalized.filter(r => r.transaction_type === "REFUND").length,
      currency_counts: countByCurrency,
      reporting_state_on_future_import: "pending_review",
      database_duplicate_check: "not_performed",
      dataset_grain: "transaction",
    });
  } catch {
    return reply(500, { success: false, error: "preview_failed", database_sales_writes: 0 });
  }
});
