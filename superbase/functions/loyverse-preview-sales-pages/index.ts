import { createClient } from "npm:@supabase/supabase-js@2";

// BusinessPilot Step 11D-A: bounded, READ-ONLY receipts pagination preview.
// No DB writes, no receipt/customer identifiers and no token values in responses.
const jsonHeaders: Record<string, string> = {
  "Content-Type": "application/json; charset=utf-8",
  "Cache-Control": "no-store",
  "Access-Control-Allow-Origin": "*", // Restrict to application origins before production.
  "Access-Control-Allow-Headers": "authorization, apikey, x-client-info, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "X-Content-Type-Options": "nosniff",
};

function reply(body: Record<string, unknown>, status = 200): Response {
  return new Response(JSON.stringify(body), { status, headers: jsonHeaders });
}

function envKey(jsonName: string, fallbackName: string): string | null {
  const raw = Deno.env.get(jsonName);
  if (raw) {
    try {
      const parsed: unknown = JSON.parse(raw);
      if (typeof parsed === "object" && parsed !== null && !Array.isArray(parsed)) {
        const candidate = (parsed as Record<string, unknown>).default;
        if (typeof candidate === "string" && candidate.length > 0) return candidate;
      }
    } catch { /* use legacy key */ }
  }
  return Deno.env.get(fallbackName) || null;
}

function uuid(value: unknown): value is string {
  return typeof value === "string" &&
    /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(value);
}

function isObject(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function validMoney(value: unknown): boolean {
  return typeof value === "number" && Number.isFinite(value) && value >= 0;
}

Deno.serve(async (req: Request): Promise<Response> => {
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: jsonHeaders });
  if (req.method !== "POST") return reply({ success: false, error: "Method not allowed" }, 405);

  const authHeader = req.headers.get("Authorization") || "";
  if (!/^Bearer\s+\S+$/i.test(authHeader)) {
    return reply({ success: false, error: "Sign-in required" }, 401);
  }
  const userJwt = authHeader.replace(/^Bearer\s+/i, "").trim();
  if (userJwt.startsWith("sb_")) {
    return reply({ success: false, error: "A user access token is required" }, 401);
  }

  let requestBody: unknown;
  try {
    if (Number(req.headers.get("content-length") || "0") > 4096) {
      return reply({ success: false, error: "Request too large" }, 413);
    }
    requestBody = await req.json();
  } catch {
    return reply({ success: false, error: "Invalid JSON body" }, 400);
  }
  if (!isObject(requestBody) || !uuid(requestBody.business_id)) {
    return reply({ success: false, error: "Valid business_id required" }, 400);
  }
  // There is deliberately no write/commit option in this function.
  const businessId = requestBody.business_id;

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const publicKey = envKey("SUPABASE_PUBLISHABLE_KEYS", "SUPABASE_ANON_KEY");
  const backendKey = envKey("SUPABASE_SECRET_KEYS", "SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseUrl || !publicKey || !backendKey) {
    console.error("Sales preview: missing Supabase configuration");
    return reply({ success: false, error: "Server configuration unavailable" }, 503);
  }

  try {
    const userClient = createClient(supabaseUrl, publicKey, {
      global: { headers: { Authorization: `Bearer ${userJwt}` } },
      auth: { autoRefreshToken: false, persistSession: false },
    });
    const { data: identity, error: identityError } = await userClient.auth.getUser(userJwt);
    if (identityError || !identity.user) {
      return reply({ success: false, error: "Session invalid or expired" }, 401);
    }

    const { data: business, error: businessError } = await userClient
      .from("businesses")
      .select("id")
      .eq("id", businessId)
      .eq("owner_id", identity.user.id)
      .maybeSingle();
    if (businessError) {
      console.error("Sales preview: owner lookup", businessError.code);
      return reply({ success: false, error: "Could not verify business access" }, 500);
    }
    if (!business) return reply({ success: false, error: "Business access denied" }, 403);

    const admin = createClient(supabaseUrl, backendKey, {
      auth: { autoRefreshToken: false, persistSession: false },
    });
    const { data: token, error: tokenError } = await admin.rpc(
      "get_loyverse_access_token", { p_business_id: businessId },
    );
    if (tokenError || typeof token !== "string" || !token) {
      console.error("Sales preview: token lookup", tokenError?.code || "missing");
      return reply({ success: false, error: "POS token unavailable" }, 409);
    }

    // Fixed 30-day updated window. Store snapshot bounds in a future sync-run record.
    const rangeEnd = new Date();
    const rangeStart = new Date(rangeEnd.getTime() - 30 * 86400000);
    const pageLimit = 50;
    const maxPages = 3;
    const seenCursors = new Set<string>();
    let cursor: string | null = null;
    let fetchedPages = 0;
    let receiptsSeen = 0;
    let saleCount = 0;
    let refundCount = 0;
    let cancelledCount = 0;
    let invalidReceiptCount = 0;
    let lineItemsSeen = 0;
    let paymentsSeen = 0;
    let hasMore = false;

    for (let page = 0; page < maxPages; page++) {
      const endpoint = new URL("https://api.loyverse.com/v1.0/receipts");
      endpoint.searchParams.set("limit", String(pageLimit));
      endpoint.searchParams.set("updated_at_min", rangeStart.toISOString());
      endpoint.searchParams.set("updated_at_max", rangeEnd.toISOString());
      if (cursor) endpoint.searchParams.set("cursor", cursor);

      let response: Response;
      try {
        response = await fetch(endpoint, {
          method: "GET",
          headers: { Authorization: `Bearer ${token}`, Accept: "application/json" },
          signal: AbortSignal.timeout(15000),
        });
      } catch {
        console.error("Sales preview: Loyverse request unavailable");
        return reply({ success: false, error: "Loyverse request timed out or failed", pages_fetched: fetchedPages, database_writes: 0 }, 502);
      }
      if (!response.ok) {
        console.error("Sales preview: Loyverse HTTP", response.status);
        return reply({ success: false, error: "Loyverse rejected a receipts request", loyverse_status: response.status, pages_fetched: fetchedPages, database_writes: 0 }, 502);
      }

      let payload: unknown;
      try { payload = await response.json(); } catch {
        return reply({ success: false, error: "Invalid Loyverse JSON response", database_writes: 0 }, 502);
      }
      if (!isObject(payload) || !Array.isArray(payload.receipts) ||
          payload.receipts.length > pageLimit ||
          (payload.cursor != null && typeof payload.cursor !== "string")) {
        return reply({ success: false, error: "Unexpected Loyverse pagination response", database_writes: 0 }, 502);
      }

      // Validate for inspection only. Do not discard a page silently or import it.
      for (const receipt of payload.receipts) {
        receiptsSeen++;
        if (!isObject(receipt)) { invalidReceiptCount++; continue; }
        if (receipt.receipt_type === "SALE") saleCount++;
        else if (receipt.receipt_type === "REFUND") refundCount++;
        else { invalidReceiptCount++; continue; }
        if (receipt.cancelled_at != null) cancelledCount++;
        if (Array.isArray(receipt.line_items)) lineItemsSeen += receipt.line_items.length;
        else invalidReceiptCount++;
        if (Array.isArray(receipt.payments)) paymentsSeen += receipt.payments.length;
        else invalidReceiptCount++;
        if (typeof receipt.receipt_number !== "string" || !receipt.receipt_number.trim() ||
            typeof receipt.receipt_date !== "string" || Number.isNaN(Date.parse(receipt.receipt_date)) ||
            !validMoney(receipt.total_money)) invalidReceiptCount++;
      }
      fetchedPages++;
      const next = typeof payload.cursor === "string" && payload.cursor.length > 0
        ? payload.cursor : null;
      if (!next) { hasMore = false; break; }
      if (seenCursors.has(next)) {
        return reply({ success: false, error: "Loyverse repeated a pagination cursor", database_writes: 0 }, 502);
      }
      seenCursors.add(next);
      cursor = next;
      hasMore = true;
    }

    return reply({
      success: true,
      mode: "preview_only",
      provider: "loyverse",
      window: { updated_at_min: rangeStart.toISOString(), updated_at_max: rangeEnd.toISOString() },
      page_limit: pageLimit,
      max_pages: maxPages,
      pages_fetched: fetchedPages,
      receipts_seen: receiptsSeen,
      sale_receipts: saleCount,
      refund_receipts: refundCount,
      cancelled_receipts: cancelledCount,
      line_items_seen: lineItemsSeen,
      payments_seen: paymentsSeen,
      invalid_receipt_checks: invalidReceiptCount,
      complete_for_window: !hasMore,
      more_pages_available: hasMore,
      database_writes: 0,
      note: hasMore ? "Preview cap reached; more receipts exist. Nothing was imported." : "All returned pages were previewed for this window. Nothing was imported.",
    });
  } catch {
    console.error("Sales preview: unexpected server failure");
    return reply({ success: false, error: "Unexpected server error", database_writes: 0 }, 500);
  }
});
