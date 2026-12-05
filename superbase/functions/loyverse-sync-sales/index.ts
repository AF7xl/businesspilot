import { createClient } from "npm:@supabase/supabase-js@2";

// BusinessPilot Step 11C-E — single-receipt, validated Loyverse import.
// POST { business_id: UUID, dry_run: true } is read-only (default).
// POST { business_id: UUID, dry_run: false } imports ONE latest receipt.
// Do not accept raw receipt JSON from clients. No customer PII is stored.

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

Deno.serve(async (req: Request): Promise<Response> => {
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: CORS });
  if (req.method !== "POST") return respond(405, { success: false, error: "Method not allowed" });
  try {
    const authHeader = req.headers.get("authorization") ?? "";
    if (!/^Bearer [^ ]+$/.test(authHeader)) return respond(401, { success: false, error: "Login required" });
    const jwt = authHeader.slice(7);
    if (jwt.startsWith("sb_")) return respond(401, { success: false, error: "Invalid user session" });
    const url = Deno.env.get("SUPABASE_URL");
    const publicKey = secret("SUPABASE_PUBLISHABLE_KEYS", "SUPABASE_ANON_KEY");
    const backendKey = secret("SUPABASE_SECRET_KEYS", "SUPABASE_SERVICE_ROLE_KEY");
    if (!url || !publicKey || !backendKey) return respond(503, { success: false, error: "Service configuration unavailable" });
    let input: Record<string, unknown>;
    try { input = asObj(await req.json(), "request"); }
    catch { return respond(400, { success: false, error: "Expected JSON object" }); }
    const businessId = input.business_id;
    if (typeof businessId !== "string" || !UUID.test(businessId)) {
      return respond(400, { success: false, error: "Valid business_id required" });
    }
    // Explicit false is required for a write; otherwise default to read-only.
    if (input.dry_run !== undefined && typeof input.dry_run !== "boolean") {
      return respond(400, { success: false, error: "dry_run must be boolean" });
    }
    const dryRun = input.dry_run !== false;
    const userClient = createClient(url, publicKey, {
      global: { headers: { Authorization: `Bearer ${jwt}` } },
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const { data: session, error: authError } = await userClient.auth.getUser(jwt);
    if (authError || !session.user) return respond(401, { success: false, error: "Invalid session" });
    const { data: business, error: ownerError } = await userClient.from("businesses")
      .select("id").eq("id", businessId).eq("owner_id", session.user.id).maybeSingle();
    if (ownerError) {
      console.error("Sales sync ownership lookup error", ownerError.code);
      return respond(500, { success: false, error: "Unable to verify business" });
    }
    if (!business) return respond(403, { success: false, error: "Business access denied" });

    const admin = createClient(url, backendKey, {
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const { data: token, error: tokenError } = await admin.rpc("get_loyverse_access_token", {
      p_business_id: businessId,
    });
    if (tokenError || typeof token !== "string" || !token) {
      console.error("Sales sync token lookup failed", tokenError?.code ?? "empty");
      return respond(409, { success: false, error: "POS token unavailable or expired" });
    }
    const controller = new AbortController();
    const timeout = setTimeout(() => controller.abort(), 15000);
    let externalResponse: Response;
    try {
      externalResponse = await fetch("https://api.loyverse.com/v1.0/receipts?limit=1", {
        method: "GET",
        headers: { Authorization: `Bearer ${token}`, Accept: "application/json" },
        signal: controller.signal,
      });
    } catch {
      return respond(502, { success: false, error: "Loyverse API unavailable" });
    } finally { clearTimeout(timeout); }
    if (!externalResponse.ok) {
      console.error("Loyverse receipts HTTP", externalResponse.status);
      return respond(502, { success: false, error: "Loyverse API rejected request", loyverse_status: externalResponse.status });
    }
    const bodyText = await externalResponse.text();
    if (bodyText.length > MAX_RECEIPT_BYTES) {
      return respond(422, { success: false, error: "Receipt response exceeds pilot limits" });
    }
    let data: Record<string, unknown>;
    try { data = asObj(JSON.parse(bodyText), "API response"); }
    catch { return respond(502, { success: false, error: "Invalid Loyverse response" }); }
    if (!Array.isArray(data.receipts)) return respond(502, { success: false, error: "Missing receipts array" });
    if (data.receipts.length === 0) {
      return respond(200, { success: true, dry_run: dryRun, receipt_found: false, database_writes: 0 });
    }
    if (data.receipts.length !== 1) {
      return respond(502, { success: false, error: "Unexpected receipt count" });
    }
    let normalized: Record<string, unknown>;
    try { normalized = normalizeReceipt(data.receipts[0]); }
    catch (error) {
      // Never return receipt-specific data or raw error values to browser.
      console.error("Sales sync validation failed", error instanceof Error ? error.message.replace(/\[[0-9]+\]/g, "[n]") : "invalid");
      return respond(422, { success: false, error: "Receipt requires mapping review; nothing saved" });
    }
    const lines = normalized.line_items as unknown[];
    const payments = normalized.payments as unknown[];
    const summary = {
      success: true,
      dry_run: dryRun,
      receipt_found: true,
      receipt_type: normalized.receipt_type,
      cancelled: normalized.cancelled_at !== null,
      line_items_count: lines.length,
      payments_count: payments.length,
      total_money: normalized.total_money,
      receipt_date: normalized.receipt_date,
    };
    if (dryRun) return respond(200, { ...summary, normalized: true, database_writes: 0 });

    const { data: savedId, error: saveError } = await admin.rpc("save_pos_receipt_atomic", {
      p_business_id: businessId,
      p_receipt: normalized,
    });
    if (saveError || typeof savedId !== "string" || !UUID.test(savedId)) {
      console.error("Sales sync atomic save failed", saveError?.code ?? "missing_id");
      return respond(500, { success: false, error: "Atomic sales import failed" });
    }
    // Do not expose the external receipt number or raw customer details.
    return respond(200, { ...summary, imported: true, database_writes: 1 });
  } catch {
    console.error("Unexpected single-receipt sales sync error");
    return respond(500, { success: false, error: "Unexpected sales sync error" });
  }
});
