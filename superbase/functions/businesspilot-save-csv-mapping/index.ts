import { createClient } from "npm:@supabase/supabase-js@2";

// BusinessPilot Step 11E-G: save ONLY user-confirmed column-mapping metadata.
// No CSV rows, uploaded file bytes, sales, or import jobs are written.
// This is a standalone endpoint; existing Loyverse functions stay untouched.

const HEADERS = {
  "Access-Control-Allow-Origin": "*", // Limit to allowed app origins before production.
  "Access-Control-Allow-Headers": "authorization, apikey, x-client-info, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Content-Type": "application/json; charset=utf-8",
  "Cache-Control": "no-store",
};
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const REQUIRED = ["transaction_id", "transaction_date", "total_amount"];
const ALLOWED = new Set([
  "transaction_id", "transaction_date", "total_amount", "tax_amount",
  "discount_amount", "currency", "store", "payment_method",
  "transaction_type", "product_name", "quantity", "unit_price",
]);
const SOURCE_KEY = "spreadsheet:manual-default";
const TEMPLATE_NAME_MAX = 120;
const REQUEST_MAX_BYTES = 16_384;
function reply(status: number, body: Record<string, unknown>): Response {
  return new Response(JSON.stringify(body), { status, headers: HEADERS });
}
function envKey(kind: "SUPABASE_PUBLISHABLE_KEYS" | "SUPABASE_SECRET_KEYS", legacy: string): string | null {
  const raw = Deno.env.get(kind);
  if (raw) {
    try {
      const parsed = JSON.parse(raw);
      if (typeof parsed.default === "string" && parsed.default) return parsed.default;
    } catch { /* Fallback to legacy environment variable. */ }
  }
  return Deno.env.get(legacy) || null;
}
function isObject(value: unknown): value is Record<string, unknown> {
  return value !== null && typeof value === "object" && !Array.isArray(value);
}
function validate(body: Record<string, unknown>): {
  businessId: string;
  templateName: string;
  mapping: Record<string, string>;
} | null {
  const businessId = body.business_id;
  const name = body.template_name;
  const headers = body.columns;
  const rawMapping = body.column_mapping;
  if (typeof businessId !== "string" || !UUID.test(businessId) ||
      typeof name !== "string" || name !== name.trim() ||
      name.trim().length < 1 || name.length > TEMPLATE_NAME_MAX ||
      /[\x00-\x1f\x7f]/.test(name) ||
      !Array.isArray(headers) || headers.length < 2 || headers.length > 80 ||
      headers.some((h) => typeof h !== "string" || h.trim() !== h ||
        h.length < 1 || h.length > 120) ||
      new Set(headers).size !== headers.length ||
      !isObject(rawMapping) || Object.keys(rawMapping).length < REQUIRED.length ||
      Object.keys(rawMapping).length > ALLOWED.size) return null;
  const validHeaders = new Set<string>(headers as string[]);
  const mapping: Record<string, string> = {};
  const used = new Set<string>();
  for (const [field, col] of Object.entries(rawMapping)) {
    if (!ALLOWED.has(field) || typeof col !== "string" ||
        !validHeaders.has(col) || used.has(col)) return null;
    used.add(col);
    mapping[field] = col;
  }
  if (REQUIRED.some((field) => !Object.hasOwn(mapping, field))) return null;
  return { businessId, templateName: name, mapping };
}

Deno.serve(async (req: Request): Promise<Response> => {
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: HEADERS });
  if (req.method !== "POST") return reply(405, { success: false, error: "Method not allowed" });
  try {
    const headerLength = Number(req.headers.get("content-length") || 0);
    if (headerLength > REQUEST_MAX_BYTES) return reply(413, { success: false, error: "request_too_large" });
    const raw = await req.text();
    if (new TextEncoder().encode(raw).length > REQUEST_MAX_BYTES) {
      return reply(413, { success: false, error: "request_too_large" });
    }
    let body: unknown;
    try { body = JSON.parse(raw); }
    catch { return reply(400, { success: false, error: "invalid_json" }); }
    if (!isObject(body)) return reply(400, { success: false, error: "invalid_request" });
    const input = validate(body);
    if (!input) return reply(422, { success: false, error: "invalid_mapping" });

    const auth = req.headers.get("authorization") || "";
    if (!/^Bearer\s+\S+$/i.test(auth)) {
      return reply(401, { success: false, error: "authentication_required" });
    }
    const jwt = auth.replace(/^Bearer\s+/i, "");
    const url = Deno.env.get("SUPABASE_URL");
    const publicKey = envKey("SUPABASE_PUBLISHABLE_KEYS", "SUPABASE_ANON_KEY");
    const secretKey = envKey("SUPABASE_SECRET_KEYS", "SUPABASE_SERVICE_ROLE_KEY");
    if (!url || !publicKey || !secretKey) {
      return reply(503, { success: false, error: "server_not_configured" });
    }
    const userClient = createClient(url, publicKey, {
      global: { headers: { Authorization: `Bearer ${jwt}` } },
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const { data: identity, error: authError } = await userClient.auth.getUser(jwt);
    if (authError || !identity.user) {
      return reply(401, { success: false, error: "authentication_failed" });
    }
    // Owner check takes place BEFORE any service-role database action.
    const { data: business, error: businessError } = await userClient
      .from("businesses")
      .select("id")
      .eq("id", input.businessId)
      .eq("owner_id", identity.user.id)
      .maybeSingle();
    if (businessError || !business) {
      return reply(403, { success: false, error: "business_not_accessible" });
    }

    const admin = createClient(url, secretKey, {
      auth: { persistSession: false, autoRefreshToken: false },
    });
    // This reserved source represents manually uploaded spreadsheet datasets.
    // Existing sources and Loyverse connections are not modified.
    const { error: sourceCreateError } = await admin
      .from("business_data_sources")
      .upsert({
        business_id: input.businessId,
        source_key: SOURCE_KEY,
        source_kind: "spreadsheet",
        provider: null,
        display_name: "Manual spreadsheet uploads",
      }, { onConflict: "business_id,source_key", ignoreDuplicates: true });
    if (sourceCreateError) return reply(500, { success: false, error: "source_registration_failed" });
    const { data: source, error: sourceReadError } = await admin
      .from("business_data_sources")
      .select("id,source_kind,status")
      .eq("business_id", input.businessId)
      .eq("source_key", SOURCE_KEY)
      .single();
    if (sourceReadError || !source || source.source_kind !== "spreadsheet" || source.status !== "active") {
      return reply(409, { success: false, error: "spreadsheet_source_unavailable" });
    }

    // Create-only: an existing template cannot be silently overwritten.
    // Users can choose a new name; editing/versioning is a separate milestone.
    const { data: template, error: createError } = await admin
      .from("spreadsheet_mapping_templates")
      .insert({
        business_id: input.businessId,
        source_id: source.id,
        name: input.templateName,
        dataset_type: "sales_transactions",
        column_mapping: input.mapping,
        format_options: {},
      })
      .select("id,name,version")
      .single();
    if (createError) {
      if (createError.code === "23505") {
        return reply(409, { success: false, error: "template_name_exists" });
      }
      return reply(500, { success: false, error: "template_save_failed" });
    }
    return reply(200, {
      success: true,
      template_saved: true,
      template_id: template.id,
      template_name: template.name,
      template_version: template.version,
      mapped_fields: Object.keys(input.mapping).length,
      dataset_type: "sales_transactions",
      template_records_created: 1,
      sales_written: 0,
      file_rows_written: 0,
    });
  } catch {
    return reply(500, { success: false, error: "mapping_save_failed" });
  }
});
