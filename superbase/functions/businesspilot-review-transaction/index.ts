
import { createClient } from "npm:@supabase/supabase-js@2";

const jsonHeaders = {
  "Content-Type": "application/json",
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function respond(status: number, body: Record<string, unknown>) {
  return new Response(JSON.stringify(body), {
    status,
    headers: jsonHeaders,
  });
}

const uuidPattern =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response(null, { status: 204, headers: jsonHeaders });
  }

  if (req.method !== "POST") {
    return respond(405, { error: "Method not allowed" });
  }

  try {
    const url = Deno.env.get("SUPABASE_URL");
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");

    if (!url || !serviceKey) {
      return respond(500, { error: "Backend configuration unavailable" });
    }

    const authorization = req.headers.get("authorization") ?? "";
    const match = /^Bearer\s+(\S+)$/i.exec(authorization);

    if (!match) {
      return respond(401, { error: "Please sign in again" });
    }

    const token = match[1];
    const admin = createClient(url, serviceKey, {
      auth: {
        autoRefreshToken: false,
        persistSession: false,
      },
    });

    // Verify the real user JWT with Supabase Auth.
    const { data: authData, error: authError } =
      await admin.auth.getUser(token);

    const userId = authData.user?.id;
    if (authError || !userId) {
      return respond(401, { error: "Invalid or expired session" });
    }

    let body: Record<string, unknown>;
    try {
      const parsed: unknown = await req.json();
      if (!parsed || typeof parsed !== "object" ||
          Array.isArray(parsed)) {
        return respond(400, { error: "Invalid request body" });
      }
      body = parsed as Record<string, unknown>;
    } catch {
      return respond(400, { error: "Invalid JSON" });
    }

    const businessId = body.business_id;
    const transactionId = body.transaction_id;
    const decision = body.decision;
    const reason = body.reason;
    const dryRun = body.dry_run === true;

    if (typeof businessId !== "string" ||
        typeof transactionId !== "string" ||
        !uuidPattern.test(businessId) ||
        !uuidPattern.test(transactionId)) {
      return respond(400, { error: "Invalid business or transaction ID" });
    }

    if (decision !== "approved" && decision !== "excluded") {
      return respond(400, { error: "Invalid review decision" });
    }

    if (typeof reason !== "string" ||
        reason.trim().length < 12 ||
        reason.trim().length > 1000) {
      return respond(400, {
        error: "Please provide a reason between 12 and 1000 characters",
      });
    }

    if (body.dry_run !== true && body.dry_run !== false) {
      return respond(400, { error: "dry_run must be true or false" });
    }

    // Explicit confirmation is required before a real write.
    if (!dryRun && body.confirm !== true) {
      return respond(400, {
        error: "Explicit confirmation is required",
      });
    }

    // Check that this authenticated user owns the business.
    const { data: business, error: businessError } = await admin
      .from("businesses")
      .select("id")
      .eq("id", businessId)
      .eq("owner_id", userId)
      .maybeSingle();

    if (businessError) {
      return respond(500, { error: "Ownership check failed" });
    }

    if (!business) {
      return respond(403, { error: "Business access denied" });
    }

    // Verify that the transaction belongs to the same business.
    const { data: transaction, error: transactionError } = await admin
      .from("business_sales_transactions")
      .select("id,reporting_state,is_cancelled")
      .eq("business_id", businessId)
      .eq("id", transactionId)
      .maybeSingle();

    if (transactionError) {
      return respond(500, { error: "Transaction lookup failed" });
    }

    if (!transaction) {
      return respond(404, { error: "Transaction not found" });
    }

    if (transaction.reporting_state !== "pending_review") {
      return respond(409, {
        error: "This transaction has already been reviewed",
      });
    }

    if (decision === "approved" && transaction.is_cancelled) {
      return respond(409, {
        error: "Cancelled transactions cannot be approved",
      });
    }

    if (dryRun) {
      return respond(200, {
        success: true,
        dry_run: true,
        database_writes: 0,
        business_access: "verified",
        transaction_found: true,
        transaction_pending_review: true,
        requested_decision: decision,
        final_decision_not_executed: true,
        message:
          "Preliminary checks passed. No transaction was modified. " +
          "A real decision will still undergo database validation.",
      });
    }

    // Existing database function handles locking, duplicate
    // guards, state changes and audit logging atomically.
    const { data: result, error: decisionError } = await admin.rpc(
      "decide_business_sales_transaction",
      {
        p_business_id: businessId,
        p_transaction_id: transactionId,
        p_actor_user_id: userId,
        p_decision: decision,
        p_reason: reason.trim(),
      },
    );

    if (decisionError) {
      // Do not expose raw database diagnostics to the client.
      return respond(409, {
        error:
          "Review could not be completed. The transaction may have " +
          "changed or another matching transaction may need review.",
      });
    }

    if (result?.success !== true ||
        result?.audit_written !== true ||
        result?.transaction_id !== transactionId ||
        result?.new_state !== decision) {
      // Outcome is uncertain: do not retry blindly.
      return respond(500, {
        error:
          "Review result could not be confirmed. Refresh the transaction " +
          "and audit history before attempting another decision.",
      });
    }

    return respond(200, {
      success: true,
      dry_run: false,
      transaction_id: result.transaction_id,
      previous_state: result.previous_state,
      new_state: result.new_state,
      audit_written: true,
    });
  } catch {
    return respond(500, {
      error: "Request failed. Please check the review status before retrying.",
    });
  }
});
