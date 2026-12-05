import { createClient } from "npm:@supabase/supabase-js@2";

// BusinessPilot 11E-C: read-only CSV structure preview (no database writes).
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
const ALIASES: Record<string, string[]> = {
  transaction_id: ["receipt_number", "receipt_no", "receipt_id", "invoice_number", "invoice_no", "order_id", "transaction_id", "sale_id", "bill_no"],
  transaction_date: ["receipt_date", "transaction_date", "sale_date", "date", "invoice_date", "order_date", "datetime", "timestamp"],
  total_amount: ["total_money", "total_amount", "total", "grand_total", "net_sales", "sales_amount", "amount", "total_sales"],
  tax_amount: ["tax", "total_tax", "vat", "vat_amount", "tax_amount"],
  discount_amount: ["discount", "total_discount", "discount_amount"],
  currency: ["currency", "currency_code"],
  store: ["store", "store_name", "branch", "location", "outlet"],
  payment_method: ["payment_method", "payment_type", "tender_type"],
  transaction_type: ["transaction_type", "receipt_type", "type"],
  product_name: ["product_name", "item_name", "product", "item", "description"],
  quantity: ["qty", "quantity", "units_sold"],
  unit_price: ["unit_price", "price", "selling_price"],
};
function normalizedHeader(header: string): string {
  return header.trim().toLowerCase().replace(/[^a-z0-9]+/g, "_").replace(/^_+|_+$/g, "");
}
function inspect(csv: string): Record<string, unknown> {
  const cleaned = csv.replace(/^\uFEFF/, "");
  const separator = guessDelimiter(cleaned);
  const rows = parseCsv(cleaned, separator);
  if (rows.length < 2) throw new Error("header_or_data_missing");
  const headers = rows[0].map((name) => name.trim());
  if (headers.length < 2 || headers.some((h) => h.length === 0 || h.length > 120)) {
    throw new Error("invalid_headers");
  }
  const folded = headers.map(normalizedHeader);
  if (new Set(folded).size !== folded.length) throw new Error("duplicate_headers");
  const dataRows = rows.slice(1);
  let invalidWidths = 0;
  let emptyRows = 0;
  for (const row of dataRows) {
    if (row.length !== headers.length) invalidWidths++;
    if (row.every((v) => !v.trim())) emptyRows++;
  }
  const suggestions: Record<string, string> = {};
  const used = new Set<string>();
  for (const [canonical, aliases] of Object.entries(ALIASES)) {
    const found = folded.findIndex((h, i) => !used.has(headers[i]) && aliases.includes(h));
    if (found !== -1) {
      suggestions[canonical] = headers[found];
      used.add(headers[found]);
    }
  }
  const requiredForBasicSales = ["transaction_id", "transaction_date", "total_amount"];
  const missing = requiredForBasicSales.filter((f) => !(f in suggestions));
  return {
    success: true,
    preview_only: true,
    database_writes: 0,
    format: "csv",
    delimiter: separator === "\t" ? "tab" : separator === ";" ? "semicolon" : "comma",
    columns_count: headers.length,
    rows_inspected: dataRows.length,
    columns: headers,
    suggested_mapping: suggestions,
    missing_basic_sales_fields: missing,
    rows_with_column_mismatch: invalidWidths,
    empty_rows: emptyRows,
    structurally_valid: invalidWidths === 0 && emptyRows === 0,
    mapping_confirmation_required: true,
  };
}

Deno.serve(async (req: Request): Promise<Response> => {
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: HEADERS });
  if (req.method !== "POST") return reply(405, { success: false, error: "Method not allowed" });
  try {
    const contentLength = Number(req.headers.get("content-length") || 0);
    if (contentLength > MAX_REQUEST_BYTES) return reply(413, { success: false, error: "request_too_large" });
    const raw = await req.text();
    if (new TextEncoder().encode(raw).length > MAX_REQUEST_BYTES) {
      return reply(413, { success: false, error: "request_too_large" });
    }
    let body: unknown;
    try { body = JSON.parse(raw); } catch { return reply(400, { success: false, error: "invalid_json" }); }
    if (!body || typeof body !== "object" || Array.isArray(body)) {
      return reply(400, { success: false, error: "invalid_request" });
    }
    const data = body as Record<string, unknown>;
    if (typeof data.business_id !== "string" || !UUID.test(data.business_id) ||
        typeof data.csv_text !== "string" ||
        new TextEncoder().encode(data.csv_text).length > MAX_CSV_BYTES) {
      return reply(400, { success: false, error: "invalid_business_or_csv" });
    }
    const authorization = req.headers.get("authorization") || "";
    if (!/^Bearer\s+\S+$/i.test(authorization)) return reply(401, { success: false, error: "authentication_required" });
    const supabaseUrl = Deno.env.get("SUPABASE_URL");
    const publishableKey = key("SUPABASE_PUBLISHABLE_KEYS", "SUPABASE_ANON_KEY");
    if (!supabaseUrl || !publishableKey) return reply(503, { success: false, error: "server_not_configured" });
    const jwt = authorization.replace(/^Bearer\s+/i, "");
    const client = createClient(supabaseUrl, publishableKey, {
      global: { headers: { Authorization: `Bearer ${jwt}` } },
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const { data: identity, error: identityError } = await client.auth.getUser(jwt);
    if (identityError || !identity.user) return reply(401, { success: false, error: "authentication_failed" });
    const { data: business, error: businessError } = await client.from("businesses")
      .select("id").eq("id", data.business_id).eq("owner_id", identity.user.id).maybeSingle();
    if (businessError || !business) return reply(403, { success: false, error: "business_not_accessible" });
    try { return reply(200, inspect(data.csv_text)); }
    catch (error) {
      const allowed = new Set(["too_many_columns", "too_many_rows", "field_too_long", "malformed_csv_quote",
        "unclosed_csv_quote", "header_or_data_missing", "invalid_headers", "duplicate_headers"]);
      const code = error instanceof Error && allowed.has(error.message) ? error.message : "invalid_csv";
      return reply(422, { success: false, error: code, database_writes: 0 });
    }
  } catch {
    return reply(500, { success: false, error: "preview_failed", database_writes: 0 });
  }
});
