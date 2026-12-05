import { createClient } from "npm:@supabase/supabase-js@2";

// BusinessPilot Step 11E-I: owner-scoped, read-only template listing.
// Does not retrieve CSV file bytes, create jobs, or import any records.
const HEADERS = {
  "Access-Control-Allow-Origin": "*", // Tighten app origins before production.
  "Access-Control-Allow-Headers": "authorization, apikey, x-client-info, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Content-Type": "application/json; charset=utf-8",
  "Cache-Control": "no-store",
};
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const SOURCE_KEY = "spreadsheet:manual-default";
const MAX_BYTES = 4096;
const MAX_TEMPLATES = 50; // Explicit cap: do not silently imply all templates were loaded.

function reply(status: number, value: Record<string, unknown>): Response {
  return new Response(JSON.stringify(value), { status, headers: HEADERS });
}
function getKey(kind: "SUPABASE_PUBLISHABLE_KEYS" | "SUPABASE_SECRET_KEYS", legacy: string): string | null {
  const value = Deno.env.get(kind);
  if (value) {
    try {
      const parsed = JSON.parse(value);
      if (typeof parsed.default === "string" && parsed.default) return parsed.default;
    } catch { /* Legacy environment fallback. */ }
  }
  return Deno.env.get(legacy) || null;
}
function isRecord(x: unknown): x is Record<string, unknown> {
  return x !== null && typeof x === "object" && !Array.isArray(x);
}
Deno.serve(async (req: Request): Promise<Response> => {
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: HEADERS });
  if (req.method !== "POST") return reply(405, { success: false, error: "Method not allowed" });
  try {
    if (Number(req.headers.get("content-length") || "0") > MAX_BYTES)
      return reply(413, { success: false, error: "request_too_large" });
    const raw = await req.text();
    if (new TextEncoder().encode(raw).length > MAX_BYTES)
      return reply(413, { success: false, error: "request_too_large" });
    let input: unknown;
    try { input = JSON.parse(raw); }
    catch { return reply(400, { success: false, error: "invalid_json" }); }
    if (!isRecord(input) || typeof input.business_id !== "string" || !UUID.test(input.business_id))
      return reply(422, { success: false, error: "invalid_business_id" });
    const businessId = input.business_id;
    const bearer = req.headers.get("authorization") || "";
    if (!/^Bearer\s+\S+$/i.test(bearer))
      return reply(401, { success: false, error: "authentication_required" });
    const jwt = bearer.replace(/^Bearer\s+/i, "");
    const url = Deno.env.get("SUPABASE_URL");
    const publicKey = getKey("SUPABASE_PUBLISHABLE_KEYS", "SUPABASE_ANON_KEY");
    const secretKey = getKey("SUPABASE_SECRET_KEYS", "SUPABASE_SERVICE_ROLE_KEY");
    if (!url || !publicKey || !secretKey)
      return reply(503, { success: false, error: "server_not_configured" });

    const userClient = createClient(url, publicKey, {
      global: { headers: { Authorization: `Bearer ${jwt}` } },
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const { data: identity, error: authError } = await userClient.auth.getUser(jwt);
    if (authError || !identity.user)
      return reply(401, { success: false, error: "authentication_failed" });
    const { data: business, error: businessError } = await userClient
      .from("businesses").select("id")
      .eq("id", businessId).eq("owner_id", identity.user.id).maybeSingle();
    if (businessError || !business)
      return reply(403, { success: false, error: "business_not_accessible" });

    const admin = createClient(url, secretKey, {
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const { data: source, error: sourceError } = await admin
      .from("business_data_sources")
      .select("id,status,source_kind")
      .eq("business_id", businessId).eq("source_key", SOURCE_KEY).maybeSingle();
    if (sourceError) return reply(500, { success: false, error: "source_lookup_failed" });
    if (!source) return reply(200, {
      success: true, templates: [], templates_returned: 0,
      more_available: false, database_writes: 0,
    });
    if (source.source_kind !== "spreadsheet" || source.status !== "active")
      return reply(409, { success: false, error: "spreadsheet_source_unavailable" });

    // Fetch one extra row to detect truncation; this milestone deliberately
    // disallows silent truncation and does not implement pagination yet.
    const { data: templates, error: queryError } = await admin
      .from("spreadsheet_mapping_templates")
      .select("id,name,dataset_type,column_mapping,format_options,version,is_active,created_at")
      .eq("business_id", businessId).eq("source_id", source.id)
      .eq("dataset_type", "sales_transactions").eq("is_active", true)
      .order("created_at", { ascending: false })
      .order("id", { ascending: true })
      .limit(MAX_TEMPLATES + 1);
    if (queryError || !templates)
      return reply(500, { success: false, error: "template_list_failed" });
    if (templates.length > MAX_TEMPLATES)
      return reply(409, { success: false, error: "too_many_templates_for_pilot" });
    return reply(200, {
      success: true,
      templates: templates.map((t) => ({
        id: t.id, name: t.name, dataset_type: t.dataset_type,
        column_mapping: t.column_mapping, format_options: t.format_options,
        version: t.version, created_at: t.created_at,
      })),
      templates_returned: templates.length,
      more_available: false,
      database_writes: 0,
    });
  } catch {
    return reply(500, { success: false, error: "template_listing_failed" });
  }
});
