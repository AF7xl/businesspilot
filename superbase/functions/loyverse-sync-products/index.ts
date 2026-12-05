import { createClient } from "npm:@supabase/supabase-js@2";

// BusinessPilot Step 10B-B: manually triggered, read-only Loyverse catalog import.
// The endpoint reads Loyverse and writes ONLY to our own Supabase catalog tables.
// No tokens, authorization codes, or raw API responses are returned to Flutter.

const PAGE_SIZE = 100;
const MAX_PAGES = 5; // Initial safety cap: up to 500 products per run.
const MAX_BODY_BYTES = 2048;

const cors = {
  "Access-Control-Allow-Origin": "*", // Tighten to trusted origins before launch.
  "Access-Control-Allow-Headers": "authorization, apikey, x-client-info, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Content-Type": "application/json; charset=utf-8",
  "Cache-Control": "no-store",
  "X-Content-Type-Options": "nosniff",
};

function response(data: Record<string, unknown>, status = 200): Response {
  return new Response(JSON.stringify(data), { status, headers: cors });
}

function getEnvKey(name: string, legacy: string): string | null {
  const json = Deno.env.get(name);
  if (json) {
    try {
      const keys: unknown = JSON.parse(json);
      if (isObject(keys) && typeof keys.default === "string" && keys.default) {
        return keys.default;
      }
    } catch { /* Legacy fallback below. */ }
  }
  return Deno.env.get(legacy) || null;
}

function isObject(value: unknown): value is Record<string, unknown> {
  return value !== null && typeof value === "object" && !Array.isArray(value);
}
function nonEmpty(value: unknown): value is string {
  return typeof value === "string" && value.trim().length > 0;
}
function optionalText(value: unknown): string | null {
  return typeof value === "string" ? value : null;
}
function optionalDate(value: unknown): string | null {
  if (!nonEmpty(value)) return null;
  const date = new Date(value);
  if (Number.isNaN(date.getTime())) throw new Error("invalid_date");
  return date.toISOString();
}
function optionalMoney(value: unknown): number | null {
  if (value === null || value === undefined) return null;
  if (typeof value !== "number" || !Number.isFinite(value) || value < 0 || value >= 1e14) {
    throw new Error("invalid_amount");
  }
  return value;
}
function uuid(value: unknown): value is string {
  return typeof value === "string" &&
    /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(value);
}

type CatalogItem = Record<string, unknown>;

Deno.serve(async (req: Request): Promise<Response> => {
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: cors });
  if (req.method !== "POST") return response({ success: false, error: "Method not allowed" }, 405);

  const bearer = req.headers.get("authorization") ?? "";
  if (!/^Bearer\s+\S+$/i.test(bearer)) {
    return response({ success: false, error: "Sign in required" }, 401);
  }
  const jwt = bearer.replace(/^Bearer\s+/i, "").trim();
  if (jwt.startsWith("sb_")) return response({ success: false, error: "User session required" }, 401);

  const url = Deno.env.get("SUPABASE_URL");
  const publicKey = getEnvKey("SUPABASE_PUBLISHABLE_KEYS", "SUPABASE_ANON_KEY");
  const secretKey = getEnvKey("SUPABASE_SECRET_KEYS", "SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !publicKey || !secretKey) {
    console.error("Catalog sync: missing server configuration");
    return response({ success: false, error: "Service unavailable" }, 503);
  }

  const userClient = createClient(url, publicKey, {
    global: { headers: { Authorization: `Bearer ${jwt}` } },
    auth: { autoRefreshToken: false, persistSession: false },
  });
  const { data: userData, error: userError } = await userClient.auth.getUser(jwt);
  if (userError || !userData.user) return response({ success: false, error: "Session expired" }, 401);

  let businessId: string;
  try {
    const text = await req.text();
    if (text.length > MAX_BODY_BYTES) return response({ success: false, error: "Request too large" }, 413);
    const body: unknown = JSON.parse(text);
    if (!isObject(body) || !uuid(body.business_id)) {
      return response({ success: false, error: "Valid business_id required" }, 400);
    }
    businessId = body.business_id;
  } catch {
    return response({ success: false, error: "Invalid JSON request" }, 400);
  }

  // User-scoped query: require ownership before using a privileged client.
  const { data: business, error: businessError } = await userClient
    .from("businesses").select("id").eq("id", businessId)
    .eq("owner_id", userData.user.id).maybeSingle();
  if (businessError) return response({ success: false, error: "Unable to verify business" }, 500);
  if (!business) return response({ success: false, error: "Business access denied" }, 403);

  const admin = createClient(url, secretKey, {
    auth: { autoRefreshToken: false, persistSession: false },
  });
  const { data: accessToken, error: tokenError } = await admin.rpc(
    "get_loyverse_access_token", { p_business_id: businessId },
  );
  if (tokenError || !nonEmpty(accessToken)) {
    console.error("Catalog sync: access token unavailable", tokenError?.code ?? "missing");
    return response({ success: false, error: "Loyverse connection token unavailable" }, 409);
  }

  // Fetch and validate ALL pages before touching our local catalog.
  // For this first phase we refuse catalogs larger than MAX_PAGES * PAGE_SIZE.
  const allItems: CatalogItem[] = [];
  const seenItems = new Set<string>();
  const seenVariants = new Set<string>();
  const seenCursors = new Set<string>();
  let cursor: string | null = null;
  let pagesFetched = 0;

  try {
    for (let page = 0; page < MAX_PAGES; page++) {
      const endpoint = new URL("https://api.loyverse.com/v1.0/items");
      endpoint.searchParams.set("limit", String(PAGE_SIZE));
      if (cursor !== null) endpoint.searchParams.set("cursor", cursor);

      let api: Response;
      try {
        api = await fetch(endpoint, {
          method: "GET",
          headers: { Authorization: `Bearer ${accessToken}`, Accept: "application/json" },
          signal: AbortSignal.timeout(15000),
        });
      } catch {
        return response({ success: false, error: "Loyverse request timed out or failed" }, 502);
      }
      if (!api.ok) {
        console.error("Catalog sync: Loyverse HTTP status", api.status);
        return response({
          success: false,
          error: api.status === 401 ? "Loyverse access token rejected" :
            api.status === 429 ? "Loyverse rate limit reached; try again later" :
            "Loyverse item request failed",
          loyverse_status: api.status,
        }, api.status === 429 ? 429 : 502);
      }

      let parsed: unknown;
      try { parsed = await api.json(); } catch {
        return response({ success: false, error: "Loyverse returned invalid JSON" }, 502);
      }
      if (!isObject(parsed) || !Array.isArray(parsed.items) || parsed.items.length > PAGE_SIZE) {
        return response({ success: false, error: "Unexpected Loyverse items response" }, 502);
      }
      pagesFetched++;
      for (const rawItem of parsed.items) {
        if (!isObject(rawItem) || !nonEmpty(rawItem.id) || !nonEmpty(rawItem.item_name) ||
            !Array.isArray(rawItem.variants)) {
          return response({ success: false, error: "Invalid Loyverse product record" }, 502);
        }
        if (seenItems.has(rawItem.id)) {
          return response({ success: false, error: "Duplicate product ID in Loyverse pages" }, 502);
        }
        seenItems.add(rawItem.id);
        for (const rawVariant of rawItem.variants) {
          if (!isObject(rawVariant) || !nonEmpty(rawVariant.variant_id)) {
            return response({ success: false, error: "Invalid Loyverse variant record" }, 502);
          }
          if (seenVariants.has(rawVariant.variant_id)) {
            return response({ success: false, error: "Duplicate variant ID in Loyverse pages" }, 502);
          }
          seenVariants.add(rawVariant.variant_id);
          // Verify values before writing any records.
          optionalMoney(rawVariant.default_price);
          optionalMoney(rawVariant.cost);
        }
        optionalDate(rawItem.created_at);
        optionalDate(rawItem.updated_at);
        allItems.push(rawItem);
      }
      const next = parsed.cursor;
      if (next === undefined || next === null || next === "") {
        cursor = null;
        break;
      }
      if (!nonEmpty(next) || seenCursors.has(next)) {
        return response({ success: false, error: "Invalid Loyverse pagination cursor" }, 502);
      }
      seenCursors.add(next);
      cursor = next;
    }
  } catch {
    return response({ success: false, error: "Product validation failed; no data saved" }, 502);
  }

  if (cursor !== null) {
    return response({
      success: false,
      error: "Catalog exceeds this pilot sync limit (500 products). Nothing saved.",
      pages_fetched: pagesFetched,
    }, 409);
  }

  // Upsert in batches. Unique indexes make repeated successful syncs idempotent.
  // An error during these writes can leave a partial catalog; rerunning upserts is safe.
  const now = new Date().toISOString();
  let productCount = 0;
  let variantCount = 0;
  for (let start = 0; start < allItems.length; start += PAGE_SIZE) {
    const chunk = allItems.slice(start, start + PAGE_SIZE);
    const productRows = chunk.map((item) => ({
      business_id: businessId,
      provider: "loyverse",
      external_item_id: item.id as string,
      name: (item.item_name as string).trim(),
      category_id: optionalText(item.category_id),
      description: optionalText(item.description),
      source_data: item,
      is_deleted: item.deleted_at !== undefined && item.deleted_at !== null,
      source_created_at: optionalDate(item.created_at),
      source_updated_at: optionalDate(item.updated_at),
      last_seen_at: now,
      updated_at: now,
    }));
    const { data: stored, error: productError } = await admin
      .from("pos_products")
      .upsert(productRows, { onConflict: "business_id,provider,external_item_id" })
      .select("id, external_item_id");
    if (productError || !stored || stored.length !== productRows.length) {
      console.error("Catalog sync: product write failed", productError?.code ?? "count_mismatch");
      return response({ success: false, error: "Product save failed; retry is safe", partial_write_possible: true }, 500);
    }
    productCount += stored.length;
    const ids = new Map<string, string>();
    for (const item of stored) ids.set(item.external_item_id, item.id);

    const variantRows: Record<string, unknown>[] = [];
    for (const item of chunk) {
      const productId = ids.get(item.id as string);
      if (!productId) return response({ success: false, error: "Product mapping failure", partial_write_possible: true }, 500);
      for (const raw of item.variants as unknown[]) {
        const variant = raw as Record<string, unknown>;
        variantRows.push({
          business_id: businessId,
          product_id: productId,
          provider: "loyverse",
          external_variant_id: variant.variant_id as string,
          sku: optionalText(variant.sku),
          barcode: optionalText(variant.barcode),
          option1_value: optionalText(variant.option1_value),
          option2_value: optionalText(variant.option2_value),
          option3_value: optionalText(variant.option3_value),
          default_price: optionalMoney(variant.default_price),
          cost: optionalMoney(variant.cost),
          source_data: variant,
          is_deleted: variant.deleted_at !== undefined && variant.deleted_at !== null,
          last_seen_at: now,
          updated_at: now,
        });
      }
    }
    for (let at = 0; at < variantRows.length; at += PAGE_SIZE) {
      const batch = variantRows.slice(at, at + PAGE_SIZE);
      const { error } = await admin.from("pos_product_variants")
        .upsert(batch, { onConflict: "business_id,provider,external_variant_id" });
      if (error) {
        console.error("Catalog sync: variant write failed", error.code);
        return response({ success: false, error: "Variant save failed; retry is safe", partial_write_possible: true }, 500);
      }
      variantCount += batch.length;
    }
  }

  // Intentionally do NOT set pos_connections.last_synced_at here:
  // this is a catalog-only test, not a completed full POS data sync.
  // Deletions and concurrent-run locking are deferred to the production sync worker.
  return response({
    success: true,
    provider: "loyverse",
    products_processed: productCount,
    variants_processed: variantCount,
    pages_fetched: pagesFetched,
    completed_at: now,
    scope: "products_only",
    message: "Catalog records saved. No changes made in Loyverse.",
  });
});
