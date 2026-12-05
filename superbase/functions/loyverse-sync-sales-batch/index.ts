import { createClient } from "npm:@supabase/supabase-js@2";

// BusinessPilot 11D-E: bounded, manual, owner-authenticated multi-receipt sync.
// dry_run defaults to true. Explicit dry_run:false is the ONLY write mode.
// Maximum: 2 pages x 10 receipts. An extra page causes a no-write refusal.
// Requires 013-017 migrations. No customer data is sent to the browser.

const CORS = {
  "Access-Control-Allow-Origin": "*", // Restrict to approved origins before production.
  "Access-Control-Allow-Headers": "authorization, apikey, x-client-info, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Content-Type": "application/json; charset=utf-8",
  "Cache-Control": "no-store",
};
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const MAX_AMOUNT = 99999999999999; // Fits NUMERIC(18,4) magnitude (< 10^14).
const MAX_RECEIPT_BYTES = 500_000;

function respond(status: number, body: Record<string, unknown>): Response {
  return new Response(JSON.stringify(body), { status, headers: CORS });
}
function asObj(value: unknown, label: string): Record<string, unknown> {
  if (value === null || typeof value !== "object" || Array.isArray(value)) {
    throw new Error(`${label}: expected object`);
  }
  return value as Record<string, unknown>;
}
function requiredString(value: unknown, label: string, max = 256): string {
  if (typeof value !== "string" || !value.trim() || value.length > max) {
    throw new Error(`${label}: invalid text`);
  }
  return value.trim();
}
function optionalString(value: unknown, label: string, max = 256): string | null {
  if (value === null || value === undefined || value === "") return null;
  if (typeof value !== "string" || value.length > max) throw new Error(`${label}: invalid text`);
  return value;
}
function numberValue(value: unknown, label: string, required = false, nonNegative = false): number | null {
  if (value === null || value === undefined) {
    if (required) throw new Error(`${label}: missing number`);
    return null;
  }
  if (typeof value !== "number" || !Number.isFinite(value) || Math.abs(value) >= MAX_AMOUNT ||
      (nonNegative && value < 0)) throw new Error(`${label}: invalid number`);
  // Database columns are NUMERIC(18,4), and excess precision is not silently accepted.
  if (Math.abs(value * 10000 - Math.round(value * 10000)) > 0.00001) {
    throw new Error(`${label}: more than four decimal places`);
  }
  return value;
}
function dateValue(value: unknown, label: string, required = false): string | null {
  if (value === null || value === undefined || value === "") {
    if (required) throw new Error(`${label}: missing timestamp`);
    return null;
  }
  if (typeof value !== "string" || value.length > 64 ||
      !/^\d{4}-\d\d-\d\d[T ]\d\d:\d\d:\d\d/.test(value) ||
      !Number.isFinite(Date.parse(value))) throw new Error(`${label}: invalid timestamp`);
  return value;
}
function secret(name: "SUPABASE_SECRET_KEYS" | "SUPABASE_PUBLISHABLE_KEYS", legacy: string): string | null {
  const value = Deno.env.get(name);
  if (value) {
    try {
      const obj = JSON.parse(value);
      if (typeof obj.default === "string" && obj.default.length > 0) return obj.default;
    } catch { /* legacy fallback */ }
  }
  return Deno.env.get(legacy) || null;
}
function normalizeReceipt(raw: unknown): Record<string, unknown> {
  const r = asObj(raw, "receipt");
  const receiptNumber = requiredString(r.receipt_number, "receipt_number");
  const receiptType = requiredString(r.receipt_type, "receipt_type", 12);
  if (receiptType !== "SALE" && receiptType !== "REFUND") throw new Error("Unsupported receipt type");
  const lines = r.line_items;
  const payments = r.payments;
  if (!Array.isArray(lines) || lines.length === 0 || lines.length > 500) {
    throw new Error("Invalid line_items array");
  }
  if (!Array.isArray(payments) || payments.length > 100) {
    throw new Error("Invalid payments array");
  }

  // Loyverse line-item total_tax may be absent. Preserve null; do not infer 0.
  const normLines = lines.map((source, i) => {
    const x = asObj(source, `line_items[${i}]`);
    const name = requiredString(x.item_name, `line_items[${i}].item_name`, 1024);
    return {
      item_name: name,
      external_item_id: optionalString(x.item_id, `line_items[${i}].item_id`),
      external_variant_id: optionalString(x.variant_id, `line_items[${i}].variant_id`),
      sku: optionalString(x.sku, `line_items[${i}].sku`),
      quantity: numberValue(x.quantity, `line_items[${i}].quantity`, true),
      price: numberValue(x.price, `line_items[${i}].price`),
      total_money: numberValue(x.total_money, `line_items[${i}].total_money`),
      total_discount: numberValue(x.total_discount, `line_items[${i}].total_discount`),
      total_tax: numberValue(x.total_tax, `line_items[${i}].total_tax`),
      cost: numberValue(x.cost, `line_items[${i}].cost`),
    };
  });
  const normPayments = payments.map((source, i) => {
    const x = asObj(source, `payments[${i}]`);
    return {
      payment_type_id: optionalString(x.payment_type_id, `payments[${i}].payment_type_id`),
      payment_type_name: optionalString(x.payment_type_name, `payments[${i}].payment_type_name`),
      amount: numberValue(x.money_amount, `payments[${i}].money_amount`, true),
    };
  });
  return {
    receipt_number: receiptNumber,
    receipt_type: receiptType,
    receipt_date: dateValue(r.receipt_date, "receipt_date", true),
    source_created_at: dateValue(r.created_at, "created_at"),
    source_updated_at: dateValue(r.updated_at, "updated_at"),
    cancelled_at: dateValue(r.cancelled_at, "cancelled_at"),
    store_id: optionalString(r.store_id, "store_id"),
    pos_device_id: optionalString(r.pos_device_id, "pos_device_id"),
    total_money: numberValue(r.total_money, "total_money", true, true),
    total_tax: numberValue(r.total_tax, "total_tax"),
    total_discount: numberValue(r.total_discount, "total_discount"),
    tip: numberValue(r.tip, "tip"),
    surcharge: numberValue(r.surcharge, "surcharge"),
    related_receipt_number: optionalString(r.refund_for, "refund_for"),
    line_items: normLines,
    payments: normPayments,
  };
}

const PAGE_LIMIT = 10;
const MAX_PAGES = 2;
const WINDOW_DAYS = 30;
const OVERLAP_MS = 5 * 60_000;
const STABILIZATION_MS = 2 * 60_000;
const MAX_PAGE_BYTES = 2_000_000;

Deno.serve(async (req: Request): Promise<Response> => {
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: CORS });
  if (req.method !== "POST") return respond(405, { success: false, error: "Method not allowed" });
  let activeRun: string | null = null;
  let admin: ReturnType<typeof createClient> | null = null;
  let saved = 0;
  let pagesFetched = 0;
  let receiptsFetched = 0;
  const failActiveRun = async (code: string) => {
    if (!activeRun || !admin) return;
    try {
      const { error } = await admin.rpc("fail_receipts_sync", {
        p_run_id: activeRun, p_error_code: code,
      });
      if (error) console.error("Sync run could not be marked failed", error.code);
    } catch { console.error("Sync run failure reporting unavailable"); }
  };
  try {
    const contentLength = Number(req.headers.get("content-length") ?? "0");
    if (contentLength > 4096) return respond(413, { success: false, error: "Request too large" });
    const authHeader = req.headers.get("authorization") ?? "";
    if (!/^Bearer\s+\S+$/i.test(authHeader)) {
      return respond(401, { success: false, error: "Login required" });
    }
    const jwt = authHeader.replace(/^Bearer\s+/i, "").trim();
    if (jwt.startsWith("sb_")) return respond(401, { success: false, error: "User JWT required" });
    let input: Record<string, unknown>;
    try { input = asObj(await req.json(), "request"); }
    catch { return respond(400, { success: false, error: "Expected JSON object" }); }
    if (typeof input.business_id !== "string" || !UUID.test(input.business_id)) {
      return respond(400, { success: false, error: "Valid business_id required" });
    }
    if (input.dry_run !== undefined && typeof input.dry_run !== "boolean") {
      return respond(400, { success: false, error: "dry_run must be boolean" });
    }
    const businessId = input.business_id;
    const dryRun = input.dry_run !== false;
    const url = Deno.env.get("SUPABASE_URL");
    const publicKey = secret("SUPABASE_PUBLISHABLE_KEYS", "SUPABASE_ANON_KEY");
    const backendKey = secret("SUPABASE_SECRET_KEYS", "SUPABASE_SERVICE_ROLE_KEY");
    if (!url || !publicKey || !backendKey) {
      return respond(503, { success: false, error: "Service configuration unavailable" });
    }

    const user = createClient(url, publicKey, {
      global: { headers: { Authorization: `Bearer ${jwt}` } },
      auth: { autoRefreshToken: false, persistSession: false },
    });
    const { data: identity, error: identityError } = await user.auth.getUser(jwt);
    if (identityError || !identity.user) return respond(401, { success: false, error: "Session invalid or expired" });
    const { data: business, error: businessError } = await user.from("businesses")
      .select("id").eq("id", businessId).eq("owner_id", identity.user.id).maybeSingle();
    if (businessError) return respond(500, { success: false, error: "Business verification unavailable" });
    if (!business) return respond(403, { success: false, error: "Business access denied" });

    admin = createClient(url, backendKey, {
      auth: { autoRefreshToken: false, persistSession: false },
    });
    const { data: token, error: tokenError } = await admin.rpc("get_loyverse_access_token", {
      p_business_id: businessId,
    });
    if (tokenError || typeof token !== "string" || !token) {
      return respond(409, { success: false, error: "POS token unavailable" });
    }

    // Checkpoint is backend-only. A successful completed window gives the
    // next start; overlap protects boundary timestamp equality/reprocessing.
    const { data: syncState, error: stateError } = await admin.from("pos_sync_state")
      .select("last_completed_window_end")
      .eq("business_id", businessId).eq("provider", "loyverse")
      .eq("resource", "receipts").maybeSingle();
    if (stateError) return respond(500, { success: false, error: "Sync checkpoint unavailable" });

    const nowMs = Date.now();
    const endMs = nowMs - STABILIZATION_MS;
    const previous = syncState?.last_completed_window_end;
    let startMs = endMs - WINDOW_DAYS * 86400_000;
    if (previous != null) {
      const checkpointMs = Date.parse(String(previous));
      if (!Number.isFinite(checkpointMs) || checkpointMs >= endMs) {
        return respond(409, { success: false, error: "Checkpoint is not ready for a new window" });
      }
      startMs = checkpointMs - OVERLAP_MS;
      if (startMs < endMs - WINDOW_DAYS * 86400_000) {
        // Do not silently lose days by clamping this window.
        return respond(409, { success: false, error: "Checkpoint older than bounded window; smaller windows required" });
      }
    }
    const windowStart = new Date(startMs).toISOString();
    const windowEnd = new Date(endMs).toISOString();
    const receipts: Record<string, unknown>[] = [];
    const seenReceipts = new Set<string>();
    const seenCursors = new Set<string>();
    let cursor: string | null = null;
    let sourceExhausted = false;

    // Fetch and validate ALL pages before touching the database. If API
    // pagination exceeds pilot cap, NO sale writes and NO checkpoint.
    for (let p = 0; p < MAX_PAGES; p++) {
      const endpoint = new URL("https://api.loyverse.com/v1.0/receipts");
      endpoint.searchParams.set("limit", String(PAGE_LIMIT));
      endpoint.searchParams.set("updated_at_min", windowStart);
      endpoint.searchParams.set("updated_at_max", windowEnd);
      if (cursor) endpoint.searchParams.set("cursor", cursor);
      let external: Response;
      try {
        external = await fetch(endpoint, {
          method: "GET",
          headers: { Authorization: `Bearer ${token}`, Accept: "application/json" },
          signal: AbortSignal.timeout(15_000),
        });
      } catch { return respond(502, { success: false, error: "Loyverse request unavailable", database_writes: 0 }); }
      if (!external.ok) {
        console.error("Loyverse batch request HTTP", external.status);
        return respond(502, { success: false, error: "Loyverse receipts request rejected", database_writes: 0 });
      }
      const rawText = await external.text();
      if (rawText.length > MAX_PAGE_BYTES) {
        return respond(422, { success: false, error: "Receipt page too large", database_writes: 0 });
      }
      let payload: Record<string, unknown>;
      try { payload = asObj(JSON.parse(rawText), "Loyverse response"); }
      catch { return respond(502, { success: false, error: "Invalid Loyverse JSON", database_writes: 0 }); }
      if (!Array.isArray(payload.receipts) || payload.receipts.length > PAGE_LIMIT ||
          (payload.cursor != null && typeof payload.cursor !== "string")) {
        return respond(502, { success: false, error: "Unexpected receipt pagination response", database_writes: 0 });
      }
      for (const raw of payload.receipts) {
        let normalized: Record<string, unknown>;
        try { normalized = normalizeReceipt(raw); }
        catch { return respond(422, { success: false, error: "Unsupported receipt mapping; nothing imported", database_writes: 0 }); }
        const receiptNum = String(normalized.receipt_number);
        if (seenReceipts.has(receiptNum)) {
          return respond(502, { success: false, error: "Duplicate receipt across pages; nothing imported", database_writes: 0 });
        }
        const updated = Date.parse(String(normalized.source_updated_at));
        if (!Number.isFinite(updated) || updated < startMs || updated > endMs) {
          return respond(422, { success: false, error: "Receipt update time outside window; nothing imported", database_writes: 0 });
        }
        seenReceipts.add(receiptNum);
        receipts.push(normalized);
      }
      pagesFetched++;
      receiptsFetched += payload.receipts.length;
      const next = typeof payload.cursor === "string" && payload.cursor.length > 0 ? payload.cursor : null;
      if (!next) { sourceExhausted = true; break; }
      if (seenCursors.has(next)) {
        return respond(502, { success: false, error: "Repeated Loyverse cursor; nothing imported", database_writes: 0 });
      }
      seenCursors.add(next);
      cursor = next;
    }
    if (!sourceExhausted) {
      // The last response still has a cursor. No partial saves or checkpoint.
      return respond(409, {
        success: false, error: "More receipts than pilot limit; narrow the sync window",
        pages_fetched: pagesFetched, receipts_fetched: receiptsFetched,
        complete_for_window: false, database_writes: 0,
      });
    }
    const summary = {
      pages_fetched: pagesFetched,
      receipts_fetched: receiptsFetched,
      sale_receipts: receipts.filter((r) => r.receipt_type === "SALE").length,
      refund_receipts: receipts.filter((r) => r.receipt_type === "REFUND").length,
      cancelled_receipts: receipts.filter((r) => r.cancelled_at != null).length,
      line_items: receipts.reduce((n, r) => n + (r.line_items as unknown[]).length, 0),
      payments: receipts.reduce((n, r) => n + (r.payments as unknown[]).length, 0),
      complete_for_window: true,
    };
    if (dryRun) return respond(200, {
      success: true, dry_run: true, ...summary, database_writes: 0,
      note: "Safe validation completed. No records changed.",
    });

    const { data: runId, error: startError } = await admin.rpc("start_receipts_sync", {
      p_business_id: businessId, p_window_start: windowStart, p_window_end: windowEnd,
    });
    if (startError || typeof runId !== "string" || !UUID.test(runId)) {
      console.error("Sync run could not start", startError?.code ?? "missing_id");
      return respond(409, { success: false, error: "Sync run could not start; check active run and checkpoint", database_writes: 0 });
    }
    activeRun = runId;

    for (const receipt of receipts) {
      const { data: saleId, error: saveError } = await admin.rpc("save_pos_receipt_for_sync_run", {
        p_run_id: runId, p_receipt: receipt,
      });
      if (saveError || typeof saleId !== "string" || !UUID.test(saleId)) {
        console.error("Fenced receipt save failure", saveError?.code ?? "invalid_id");
        await failActiveRun("RECEIPT_SAVE_FAILED");
        return respond(500, {
          success: false, error: "Sales sync stopped; some receipts may be saved",
          receipts_saved: saved, checkpoint_advanced: false,
        });
      }
      saved++;
      const { error: heartbeatError } = await admin.rpc("heartbeat_receipts_sync", {
        p_run_id: runId, p_pages_fetched: pagesFetched,
        p_receipts_fetched: receiptsFetched, p_receipts_saved: saved,
      });
      if (heartbeatError) {
        console.error("Sync progress update failed", heartbeatError.code);
        await failActiveRun("PROGRESS_FAILED");
        return respond(500, {
          success: false, error: "Sync progress could not be confirmed",
          receipts_saved: saved, checkpoint_advanced: false,
        });
      }
    }
    if (receipts.length === 0) {
      const { error: heartbeatError } = await admin.rpc("heartbeat_receipts_sync", {
        p_run_id: runId, p_pages_fetched: pagesFetched,
        p_receipts_fetched: 0, p_receipts_saved: 0,
      });
      if (heartbeatError) {
        await failActiveRun("PROGRESS_FAILED");
        return respond(500, { success: false, error: "Empty sync progress failed", checkpoint_advanced: false });
      }
    }
    const { error: finishError } = await admin.rpc("finish_receipts_sync", {
      p_run_id: runId, p_source_exhausted: true,
    });
    if (finishError) {
      console.error("Sync completion failed", finishError.code);
      await failActiveRun("FINALIZE_FAILED");
      return respond(500, {
        success: false, error: "Sync completion not confirmed; inspect run state",
        receipts_saved: saved, checkpoint_advanced: false,
      });
    }
    activeRun = null;
    return respond(200, {
      success: true, dry_run: false, ...summary,
      receipts_saved: saved, checkpoint_advanced: true,
      note: "Run completed. Counts are receipt operations, not newly inserted sales.",
    });
  } catch {
    console.error("Unexpected receipts batch sync failure");
    await failActiveRun("UNEXPECTED_ERROR");
    return respond(500, {
      success: false, error: "Sales synchronization could not be confirmed; inspect run history",
      receipts_saved: saved, checkpoint_advanced: false,
    });
  }
});
