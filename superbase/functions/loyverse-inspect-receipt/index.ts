import { createClient } from "npm:@supabase/supabase-js@2";

// BusinessPilot Step 11C-C — read-only receipt shape inspection.
// Does not write any sales records or return sensitive identifiers.

const cors = {
  "Access-Control-Allow-Origin": "*", // Restrict origins before production.
  "Access-Control-Allow-Headers": "authorization,apikey,x-client-info,content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Content-Type": "application/json; charset=utf-8",
  "Cache-Control": "no-store",
};

function reply(body: Record<string, unknown>, status = 200): Response {
  return new Response(JSON.stringify(body), { status, headers: cors });
}

function getKey(jsonName: string, legacyName: string): string | null {
  const raw = Deno.env.get(jsonName);
  if (raw) {
    try {
      const obj: unknown = JSON.parse(raw);
      if (obj && typeof obj === "object" && !Array.isArray(obj)) {
        const value = (obj as Record<string, unknown>).default;
        if (typeof value === "string" && value.length > 0) return value;
      }
    } catch { /* legacy key may be configured */ }
  }
  return Deno.env.get(legacyName) || null;
}

function isUuid(value: unknown): value is string {
  return typeof value === "string" &&
    /^[a-f\d]{8}-[a-f\d]{4}-[a-f\d]{4}-[a-f\d]{4}-[a-f\d]{12}$/i.test(value);
}

function record(value: unknown): Record<string, unknown> | null {
  return value && typeof value === "object" && !Array.isArray(value)
    ? value as Record<string, unknown> : null;
}

function numberField(obj: Record<string, unknown>, key: string): boolean {
  const value = obj[key];
  return typeof value === "number" && Number.isFinite(value);
}

function nullableDate(obj: Record<string, unknown>, key: string): boolean {
  const value = obj[key];
  return value == null || (typeof value === "string" && !Number.isNaN(Date.parse(value)));
}

Deno.serve(async (req: Request): Promise<Response> => {
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: cors });
  if (req.method !== "POST") return reply({ success: false, error: "Method not allowed" }, 405);

  try {
    const header = req.headers.get("Authorization") || "";
    if (!/^Bearer\s+\S+$/.test(header)) {
      return reply({ success: false, error: "Login required" }, 401);
    }
    const jwt = header.replace(/^Bearer\s+/, "").trim();
    if (jwt.startsWith("sb_")) return reply({ success: false, error: "User token required" }, 401);

    const url = Deno.env.get("SUPABASE_URL");
    const anonKey = getKey("SUPABASE_PUBLISHABLE_KEYS", "SUPABASE_ANON_KEY");
    const adminKey = getKey("SUPABASE_SECRET_KEYS", "SUPABASE_SERVICE_ROLE_KEY");
    if (!url || !anonKey || !adminKey) return reply({ success: false, error: "Server configuration error" }, 503);

    const userDb = createClient(url, anonKey, {
      global: { headers: { Authorization: `Bearer ${jwt}` } },
      auth: { autoRefreshToken: false, persistSession: false },
    });
    const { data: auth, error: authErr } = await userDb.auth.getUser(jwt);
    if (authErr || !auth.user) return reply({ success: false, error: "Session expired" }, 401);

    let input: unknown;
    try { input = await req.json(); } catch { return reply({ success: false, error: "Invalid JSON" }, 400); }
    const businessId = record(input)?.business_id;
    if (!isUuid(businessId)) return reply({ success: false, error: "Valid business_id required" }, 400);

    const { data: business, error: ownerErr } = await userDb
      .from("businesses").select("id")
      .eq("id", businessId).eq("owner_id", auth.user.id).maybeSingle();
    if (ownerErr) return reply({ success: false, error: "Business verification failed" }, 500);
    if (!business) return reply({ success: false, error: "Business access denied" }, 403);

    const admin = createClient(url, adminKey, {
      auth: { autoRefreshToken: false, persistSession: false },
    });
    const { data: token, error: tokenErr } = await admin.rpc("get_loyverse_access_token", {
      p_business_id: businessId,
    });
    if (tokenErr || typeof token !== "string" || token.length === 0) {
      return reply({ success: false, error: "Connected POS token unavailable" }, 409);
    }

    let api: Response;
    try {
      api = await fetch("https://api.loyverse.com/v1.0/receipts?limit=1", {
        headers: { Authorization: `Bearer ${token}`, Accept: "application/json" },
        signal: AbortSignal.timeout(15000),
      });
    } catch {
      return reply({ success: false, error: "Loyverse request timed out or failed" }, 502);
    }
    if (!api.ok) {
      console.error("Receipt inspection Loyverse HTTP status", api.status);
      return reply({ success: false, error: "Loyverse API request failed", loyverse_status: api.status }, 502);
    }

    let payload: unknown;
    try { payload = await api.json(); } catch { return reply({ success: false, error: "Invalid Loyverse JSON" }, 502); }
    const receipts = record(payload)?.receipts;
    if (!Array.isArray(receipts)) return reply({ success: false, error: "Missing receipts array" }, 502);
    if (receipts.length === 0) return reply({ success: true, receipts_returned: 0, database_writes: 0 });

    const receipt = record(receipts[0]);
    if (!receipt) return reply({ success: false, error: "Unexpected receipt structure" }, 502);
    const items = Array.isArray(receipt.line_items) ? receipt.line_items : null;
    const payments = Array.isArray(receipt.payments) ? receipt.payments : null;
    const firstItem = items?.length ? record(items[0]) : null;
    const firstPayment = payments?.length ? record(payments[0]) : null;

    // Only structural booleans, public field names, counts and aggregate totals.
    // No raw receipt, customer, employee, item or payment identifiers are returned.
    return reply({
      success: true,
      receipts_returned: receipts.length,
      database_writes: 0,
      receipt: {
        type: receipt.receipt_type === "SALE" || receipt.receipt_type === "REFUND"
          ? receipt.receipt_type : "UNEXPECTED",
        receipt_number_present: typeof receipt.receipt_number === "string" && receipt.receipt_number.length > 0,
        receipt_date_valid: typeof receipt.receipt_date === "string" && !Number.isNaN(Date.parse(receipt.receipt_date)),
        created_at_valid: nullableDate(receipt, "created_at"),
        updated_at_valid: nullableDate(receipt, "updated_at"),
        cancelled_at_valid: nullableDate(receipt, "cancelled_at"),
        is_cancelled: receipt.cancelled_at != null,
        refund_for_present: typeof receipt.refund_for === "string" && receipt.refund_for.length > 0,
        total_money_valid: numberField(receipt, "total_money") && (receipt.total_money as number) >= 0,
        total_tax_valid: receipt.total_tax == null || numberField(receipt, "total_tax"),
        total_discount_valid: receipt.total_discount == null || numberField(receipt, "total_discount"),
        tip_valid: receipt.tip == null || numberField(receipt, "tip"),
        surcharge_valid: receipt.surcharge == null || numberField(receipt, "surcharge"),
      },
      line_items: {
        array_present: items !== null,
        count: items?.length ?? null,
        all_objects: items?.every((x) => record(x) !== null) ?? false,
        first_item_fields: firstItem ? {
          item_name: typeof firstItem.item_name === "string",
          quantity: numberField(firstItem, "quantity"),
          price: numberField(firstItem, "price"),
          gross_total_money: numberField(firstItem, "gross_total_money"),
          total_money: numberField(firstItem, "total_money"),
          total_discount: numberField(firstItem, "total_discount"),
          total_tax: numberField(firstItem, "total_tax"),
          cost: numberField(firstItem, "cost"),
          item_id: typeof firstItem.item_id === "string",
          variant_id: typeof firstItem.variant_id === "string",
          sku: typeof firstItem.sku === "string",
        } : null,
      },
      payments: {
        array_present: payments !== null,
        count: payments?.length ?? null,
        first_payment_fields: firstPayment ? {
          money_amount: numberField(firstPayment, "money_amount"),
          amount: numberField(firstPayment, "amount"),
          payment_type_id: typeof firstPayment.payment_type_id === "string",
          payment_type_name: typeof firstPayment.payment_type_name === "string",
        } : null,
      },
    });
  } catch {
    console.error("Unexpected receipt inspection failure");
    return reply({ success: false, error: "Unexpected server error" }, 500);
  }
});
