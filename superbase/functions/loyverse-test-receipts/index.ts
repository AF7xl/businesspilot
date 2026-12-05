import { createClient } from "npm:@supabase/supabase-js@2";

// BusinessPilot Step 11B: Read-only Loyverse receipt diagnostics.
// Never stores receipt data, receipt IDs, customer data, or tokens.
const CORS = {
  "Access-Control-Allow-Origin": "*", // Restrict to trusted web origins before launch.
  "Access-Control-Allow-Headers": "authorization, apikey, x-client-info, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Content-Type": "application/json; charset=utf-8",
  "Cache-Control": "no-store",
  "X-Content-Type-Options": "nosniff",
};

function json(data: Record<string, unknown>, status = 200): Response {
  return new Response(JSON.stringify(data), { status, headers: CORS });
}

function keyFromEnvironment(
  jsonVar: string,
  plainVar: string,
): string | null {
  const named = Deno.env.get(jsonVar);
  if (named) {
    try {
      const parsed: unknown = JSON.parse(named);
      if (parsed !== null && typeof parsed === "object" && !Array.isArray(parsed)) {
        const value = (parsed as Record<string, unknown>).default;
        if (typeof value === "string" && value.length > 0) return value;
      }
    } catch { /* Try the legacy variable. */ }
  }
  return Deno.env.get(plainVar) || null;
}

function isUUID(value: unknown): value is string {
  return typeof value === "string" &&
    /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(value);
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return value !== null && typeof value === "object" && !Array.isArray(value);
}

function optionalMoney(value: unknown): number | null {
  return typeof value === "number" && Number.isFinite(value) ? value : null;
}

Deno.serve(async (req: Request): Promise<Response> => {
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: CORS });
  if (req.method !== "POST") {
    return json({ success: false, error: "Method not allowed" }, 405);
  }

  const authHeader = req.headers.get("Authorization") || "";
  const jwt = authHeader.match(/^Bearer (\S+)$/i)?.[1];
  if (!jwt || jwt.startsWith("sb_")) {
    return json({ success: false, error: "Login required" }, 401);
  }

  const url = Deno.env.get("SUPABASE_URL");
  const publicKey = keyFromEnvironment("SUPABASE_PUBLISHABLE_KEYS", "SUPABASE_ANON_KEY");
  const secretKey = keyFromEnvironment("SUPABASE_SECRET_KEYS", "SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !publicKey || !secretKey) {
    console.error("Receipt test: Supabase environment incomplete");
    return json({ success: false, error: "Service configuration unavailable" }, 503);
  }

  let body: unknown;
  try { body = await req.json(); }
  catch { return json({ success: false, error: "Invalid JSON request" }, 400); }
  if (!isRecord(body) || !isUUID(body.business_id)) {
    return json({ success: false, error: "Valid business_id required" }, 400);
  }
  const businessId = body.business_id;

  try {
    const userClient = createClient(url, publicKey, {
      global: { headers: { Authorization: `Bearer ${jwt}` } },
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const { data: auth, error: authError } = await userClient.auth.getUser(jwt);
    if (authError || !auth.user) {
      return json({ success: false, error: "Session invalid or expired" }, 401);
    }

    // This must run under the user's RLS context, never using the admin client.
    const { data: business, error: ownerError } = await userClient
      .from("businesses")
      .select("id")
      .eq("id", businessId)
      .eq("owner_id", auth.user.id)
      .maybeSingle();
    if (ownerError) {
      console.error("Receipt test: ownership lookup", ownerError.code);
      return json({ success: false, error: "Unable to verify business" }, 500);
    }
    if (!business) return json({ success: false, error: "Business access denied" }, 403);

    const admin = createClient(url, secretKey, {
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const { data: token, error: tokenError } = await admin.rpc(
      "get_loyverse_access_token", { p_business_id: businessId },
    );
    if (tokenError || typeof token !== "string" || !token) {
      console.error("Receipt test: token unavailable", tokenError?.code ?? "missing_token");
      return json({ success: false, error: "Connected POS token unavailable" }, 409);
    }

    // Diagnostic: one page, one receipt, no raw data returned or persisted.
    const loyverseUrl = new URL("https://api.loyverse.com/v1.0/receipts");
    loyverseUrl.searchParams.set("limit", "1");

    let response: Response;
    try {
      response = await fetch(loyverseUrl, {
        method: "GET",
        headers: { Authorization: `Bearer ${token}`, Accept: "application/json" },
        signal: AbortSignal.timeout(15000),
      });
    } catch {
      console.error("Receipt test: upstream request/network failure");
      return json({ success: false, error: "Unable to reach Loyverse" }, 502);
    }
    if (!response.ok) {
      console.error("Receipt test: upstream HTTP status", response.status);
      return json({
        success: false,
        error: "Loyverse receipts request failed",
        loyverse_status: response.status,
      }, 502);
    }

    let responseBody: unknown;
    try { responseBody = await response.json(); }
    catch { return json({ success: false, error: "Invalid Loyverse JSON response" }, 502); }
    if (!isRecord(responseBody) || !Array.isArray(responseBody.receipts)) {
      return json({ success: false, error: "Unexpected Loyverse receipts response" }, 502);
    }

    const receipts = responseBody.receipts;
    if (receipts.length > 1 || (receipts.length === 1 && !isRecord(receipts[0]))) {
      return json({ success: false, error: "Unexpected receipt page contents" }, 502);
    }

    const receipt = receipts.length === 1 ? receipts[0] as Record<string, unknown> : null;
    const type = receipt?.receipt_type;
    const validType = type === "SALE" || type === "REFUND";
    // Avoid treating malformed payloads as validated sales data.
    if (receipt && !validType) {
      return json({ success: false, error: "Unrecognized receipt type" }, 502);
    }

    return json({
      success: true,
      provider: "loyverse",
      api_connected: true,
      endpoint: "receipts",
      receipts_returned: receipts.length,
      has_more_pages: typeof responseBody.cursor === "string" && responseBody.cursor.length > 0,
      sample: receipt ? {
        receipt_type: type,
        total_money: optionalMoney(receipt.total_money),
        total_tax: optionalMoney(receipt.total_tax),
        total_discount: optionalMoney(receipt.total_discount),
        has_receipt_date: typeof receipt.receipt_date === "string",
        is_cancelled: receipt.cancelled_at != null,
        line_items_count: Array.isArray(receipt.line_items) ? receipt.line_items.length : null,
        payments_count: Array.isArray(receipt.payments) ? receipt.payments.length : null,
        has_refund_reference: typeof receipt.refund_for === "string" && receipt.refund_for.length > 0,
      } : null,
      database_writes: 0,
      tested_at: new Date().toISOString(),
    });
  } catch {
    console.error("Receipt test: unexpected backend exception");
    return json({ success: false, error: "Unexpected server error" }, 500);
  }
});
