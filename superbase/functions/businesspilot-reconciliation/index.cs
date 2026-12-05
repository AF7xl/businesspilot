import { createClient } from "npm:@supabase/supabase-js@2";

// BusinessPilot Step 11F-AD: authenticated preview, decision preflight, and gated decision execution.
// Financial execution is DISABLED by default; set BP_RECONCILIATION_EXECUTION_ENABLED=true
// only after live negative tests and a full concurrent-decision race test.
// The database decision RPC rechecks permissions, state and overlaps under a business-row lock.
// Never trust an actor_user_id supplied by a client.
const HEADERS = {
  "Access-Control-Allow-Origin": "*", // Configure allowed production origins before launch.
  "Access-Control-Allow-Headers": "authorization, apikey, x-client-info, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Cache-Control": "no-store",
  "Content-Type": "application/json; charset=utf-8",
};
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const MAX_BYTES = 4096;
const MAX_PAGE = 50;
const reply = (status: number, body: Record<string, unknown>): Response =>
  new Response(JSON.stringify(body), { status, headers: HEADERS });
function envKey(name: "SUPABASE_PUBLISHABLE_KEYS" | "SUPABASE_SECRET_KEYS", fallback: string): string | null {
  const raw = Deno.env.get(name);
  if (raw) {
    try {
      const parsed = JSON.parse(raw);
      if (typeof parsed.default === "string" && parsed.default.length > 0) return parsed.default;
    } catch { /* Allow legacy env fallback. */ }
  }
  return Deno.env.get(fallback) || null;
}
function record(x: unknown): x is Record<string, unknown> {
  return x !== null && typeof x === "object" && !Array.isArray(x);
}
Deno.serve(async (req: Request): Promise<Response> => {
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: HEADERS });
  if (req.method !== "POST") return reply(405, { success: false, error: "Method not allowed" });
  try {
    const declared = Number(req.headers.get("content-length") || "0");
    if (declared > MAX_BYTES) return reply(413, { success: false, error: "request_too_large" });
    const raw = await req.text();
    if (new TextEncoder().encode(raw).length > MAX_BYTES)
      return reply(413, { success: false, error: "request_too_large" });
    let input: unknown;
    try { input = JSON.parse(raw); }
    catch { return reply(400, { success: false, error: "invalid_json" }); }
    if (!record(input)) return reply(422, { success: false, error: "invalid_request" });
    if (input.action !== "preview" && input.action !== "decision_preflight" && input.action !== "decision_execute")
      return reply(422, { success: false, error: "invalid_action", database_writes: 0 });
    if (typeof input.business_id !== "string" || !UUID.test(input.business_id))
      return reply(422, { success: false, error: "invalid_business_id" });
    const page = input.page === undefined ? 0 : input.page;
    const pageSize = input.page_size === undefined ? 20 : input.page_size;
    if (!Number.isSafeInteger(page) || (page as number) < 0 || (page as number) > 100000 ||
        !Number.isSafeInteger(pageSize) || (pageSize as number) < 1 || (pageSize as number) > MAX_PAGE)
      return reply(422, { success: false, error: "invalid_pagination" });
    const auth = req.headers.get("authorization") || "";
    if (!/^Bearer\s+\S+$/i.test(auth))
      return reply(401, { success: false, error: "authentication_required" });
    const token = auth.replace(/^Bearer\s+/i, "");
    const url = Deno.env.get("SUPABASE_URL");
    const anonKey = envKey("SUPABASE_PUBLISHABLE_KEYS", "SUPABASE_ANON_KEY");
    const serviceKey = envKey("SUPABASE_SECRET_KEYS", "SUPABASE_SERVICE_ROLE_KEY");
    if (!url || !anonKey || !serviceKey)
      return reply(503, { success: false, error: "server_not_configured" });
    const userClient = createClient(url, anonKey, {
      global: { headers: { Authorization: `Bearer ${token}` } },
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const { data: identity, error: identityError } = await userClient.auth.getUser(token);
    if (identityError || !identity.user)
      return reply(401, { success: false, error: "authentication_failed" });
    const { data: business, error: businessError } = await userClient.from("businesses")
      .select("id").eq("id", input.business_id).eq("owner_id", identity.user.id).maybeSingle();
    if (businessError || !business)
      return reply(403, { success: false, error: "business_not_accessible" });
    const admin = createClient(url, serviceKey, {
      auth: { persistSession: false, autoRefreshToken: false },
    });
    if (input.action === "decision_execute") {
      // This action is intentionally not available to customers until full verification.
      // Even when disabled, authenticate and verify ownership above to avoid cross-tenant leaks.
      if (Deno.env.get("BP_RECONCILIATION_EXECUTION_ENABLED") !== "true") {
        return reply(409, {
          success: false, error: "decision_execution_disabled", database_writes: 0,
          decision_enabled: false,
        });
      }
      if (typeof input.transaction_id !== "string" || !UUID.test(input.transaction_id))
        return reply(422, { success: false, error: "invalid_transaction_id", database_writes: 0 });
      if (input.decision !== "approved" && input.decision !== "excluded")
        return reply(422, { success: false, error: "invalid_decision", database_writes: 0 });
      if (typeof input.reason !== "string" || input.reason.trim().length < 12 || input.reason.trim().length > 1000)
        return reply(422, { success: false, error: "invalid_reason", database_writes: 0 });
      if (input.confirmation !== "EXECUTE_RECONCILIATION_DECISION" || input.expected_state !== "pending_review")
        return reply(422, { success: false, error: "explicit_confirmation_required", database_writes: 0 });

      // Do NOT implement approval via REST UPDATE: RPC atomically locks business,
      // rechecks review state and candidate overlaps, updates state and appends audit.
      // Never accept caller-supplied actor IDs.
      const { data: outcome, error: decisionError } = await admin.rpc("decide_business_sales_transaction", {
        p_business_id: input.business_id,
        p_transaction_id: input.transaction_id,
        p_actor_user_id: identity.user.id,
        p_decision: input.decision,
        p_reason: input.reason.trim(),
      });
      if (decisionError) {
        // No raw SQL error detail or tenant identifiers to untrusted clients.
        // A DB RPC failure is transaction-atomic; a network timeout may leave outcome uncertain.
        return reply(409, {
          success: false, error: "decision_not_confirmed_check_current_state",
          outcome_uncertain: true,
        });
      }
      if (!record(outcome) || outcome.success !== true || outcome.audit_written !== true ||
          outcome.transaction_id !== input.transaction_id || outcome.new_state !== input.decision) {
        return reply(500, {
          success: false, error: "unexpected_decision_result_verify_database",
          outcome_uncertain: true,
        });
      }
      return reply(200, {
        success: true, action: "decision_execute", decision_enabled: true,
        transaction_id: outcome.transaction_id,
        previous_state: outcome.previous_state, new_state: outcome.new_state,
        audit_written: true, database_transaction_atomic: true,
      });
    }
    if (input.action === "decision_preflight") {
      if (typeof input.transaction_id !== "string" || !UUID.test(input.transaction_id))
        return reply(422, { success: false, error: "invalid_transaction_id", database_writes: 0 });
      if (input.decision !== "approved" && input.decision !== "excluded")
        return reply(422, { success: false, error: "invalid_decision", database_writes: 0 });
      if (typeof input.reason !== "string" || input.reason.trim().length < 12 || input.reason.trim().length > 1000)
        return reply(422, { success: false, error: "invalid_reason", database_writes: 0 });
      const { data: transaction, error: transactionError } = await admin.from("business_sales_transactions")
        .select("id,business_id,source_id,external_transaction_id,transaction_date,transaction_type,currency,total_amount,is_cancelled,reporting_state")
        .eq("business_id", input.business_id).eq("id", input.transaction_id).maybeSingle();
      if (transactionError) return reply(500, { success: false, error: "transaction_read_failed", database_writes: 0 });
      if (!transaction) return reply(404, { success: false, error: "transaction_not_found", database_writes: 0 });
      const reasons: string[] = [];
      if (transaction.reporting_state !== "pending_review") reasons.push("not_pending_review");
      if (input.decision === "approved" && transaction.is_cancelled) reasons.push("cancelled_transaction");
      let overlapCount = 0;
      if (input.decision === "approved" && transaction.reporting_state === "pending_review") {
        const { count, error: overlapError } = await admin.from("business_sales_transactions")
          .select("id", { count: "exact", head: true })
          .eq("business_id", input.business_id)
          .neq("id", input.transaction_id)
          .neq("source_id", transaction.source_id)
          .neq("reporting_state", "excluded")
          .eq("is_cancelled", false)
          .eq("transaction_date", transaction.transaction_date)
          .eq("transaction_type", transaction.transaction_type)
          .eq("currency", transaction.currency)
          .eq("total_amount", transaction.total_amount);
        if (overlapError || count === null) return reply(500, { success: false, error: "overlap_check_failed", database_writes: 0 });
        overlapCount = count;
        if (overlapCount > 0) reasons.push("unresolved_cross_source_candidate");
      }
      return reply(200, {
        success: true, action: "decision_preflight", preview_only: true,
        can_execute: false, decision_enabled: false, database_writes: 0,
        business_id: input.business_id, transaction_id: input.transaction_id,
        proposed_decision: input.decision, current_state: transaction.reporting_state,
        eligible_under_current_rules: reasons.length === 0,
        blocking_reasons: reasons, cross_source_candidate_count: overlapCount,
        warning: "Advisory snapshot only. Recheck atomically at execution. No approval or exclusion was performed."
      });
    }
    const start = (page as number) * (pageSize as number);
    const end = start + (pageSize as number); // fetch one extra for has_more
    const { data: transactions, error: queryError } = await admin.from("business_sales_transactions")
      .select("id,source_id,external_transaction_id,transaction_date,transaction_type,currency,total_amount,is_cancelled,reporting_state")
      .eq("business_id", input.business_id).eq("reporting_state", "pending_review")
      .order("transaction_date", { ascending: false })
      .order("id", { ascending: true })
      .range(start, end);
    if (queryError) return reply(500, { success: false, error: "transaction_read_failed" });
    const rows = transactions ?? [];
    const pageRows = rows.slice(0, pageSize as number);
    const ids = [...new Set(pageRows.map((t) => t.source_id))];
    let sourceLookup = new Map<string, { source_kind: string; provider: string | null; display_name: string }>();
    if (ids.length) {
      const { data: sources, error: sourcesError } = await admin.from("business_data_sources")
        .select("id,source_kind,provider,display_name")
        .eq("business_id", input.business_id).in("id", ids);
      if (sourcesError || !sources || sources.length !== ids.length)
        return reply(500, { success: false, error: "source_read_failed" });
      sourceLookup = new Map(sources.map((s) => [s.id, {
        source_kind: s.source_kind, provider: s.provider, display_name: s.display_name,
      }]));
    }
    return reply(200, {
      success: true, preview_only: true, can_execute: false, database_writes: 0,
      business_id: input.business_id,
      page, page_size: pageSize,
      more_available: rows.length > (pageSize as number),
      rows: pageRows.map((t) => ({
        ...t,
        source: sourceLookup.get(t.source_id) ?? null,
      })),
    });
  } catch {
    return reply(500, { success: false, error: "internal_error" });
  }
});
