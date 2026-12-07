import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, x-client-info, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Cache-Control": "no-store",
};
const respond = (status: number, body: Record<string, unknown>) =>
  new Response(JSON.stringify(body), {
    status, headers: { ...cors, "Content-Type": "application/json" },
  });
const uuid = /^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$/;
const hex = (a: Uint8Array) => Array.from(a, b => b.toString(16).padStart(2, "0")).join("");

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: cors });
  if (req.method !== "POST") return respond(405, { error: "method_not_allowed" });
  const base = Deno.env.get("SUPABASE_URL");
  const secretKeys = Deno.env.get("SUPABASE_SECRET_KEYS");
  let service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  if (secretKeys) {
    try {
      const parsed = JSON.parse(secretKeys);
      if (typeof parsed.default === "string" && parsed.default) {
        service = parsed.default;
      }
    } catch {
      // Legacy service role credentials remain supported.
    }
  }
  const anon = Deno.env.get("SUPABASE_ANON_KEY") ??
    Deno.env.get("SUPABASE_PUBLISHABLE_KEY");
  const clientId = Deno.env.get("LOYVERSE_CLIENT_ID");
  const clientSecret = Deno.env.get("LOYVERSE_CLIENT_SECRET");
  if (!base || !service || !anon || !clientId || !clientSecret) {
    return respond(503, {
      error: "integration_not_configured",
      message: "Loyverse connection is being prepared. You can upload a file in the meantime.",
    });
  }
  const token = /^Bearer (.+)$/i.exec(req.headers.get("authorization") ?? "")?.[1];
  if (!token) return respond(401, { error: "sign_in_required" });
  let businessId: string;
  try {
    const body = await req.json();
    businessId = body?.business_id;
    if (typeof businessId !== "string" || !uuid.test(businessId)) throw Error();
  } catch {
    return respond(400, { error: "invalid_request" });
  }

  const authClient = createClient(base, anon, {
    auth: { autoRefreshToken: false, persistSession: false },
  });
  const { data: { user }, error: userError } = await authClient.auth.getUser(token);
  if (userError || !user) return respond(401, { error: "sign_in_required" });

  const admin = createClient(base, service, {
    auth: { autoRefreshToken: false, persistSession: false },
  });
  const { data: business, error: ownerError } = await admin
    .from("businesses").select("id").eq("id", businessId)
    .eq("owner_id", user.id).maybeSingle();
  if (ownerError) return respond(503, { error: "temporarily_unavailable" });
  if (!business) return respond(403, { error: "business_access_denied" });

  const { data: existing, error: connectionError } = await admin
    .from("pos_connections").select("id,status")
    .eq("business_id", businessId).eq("provider", "loyverse")
    .limit(1).maybeSingle();
  if (connectionError) return respond(503, { error: "temporarily_unavailable" });
  if (existing) return respond(409, {
    error: "connection_exists",
    message: existing.status === "connected"
      ? "Loyverse is already connected."
      : "A Loyverse connection already exists. Please contact support to reconnect safely.",
  });

  // OAuth state is unpredictable, short lived and stored only as SHA256 hash.
  const state = hex(crypto.getRandomValues(new Uint8Array(32)));
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(state));
  const stateHash = hex(new Uint8Array(digest));
  const { error: stateError } = await admin.from("pos_oauth_states").insert({
    business_id: businessId, initiated_by: user.id,
    provider: "loyverse", state_hash: stateHash,
    expires_at: new Date(Date.now() + 10 * 60 * 1000).toISOString(),
  });
  if (stateError) return respond(503, { error: "connection_start_failed" });

  const redirect = base.replace(/\/$/, "") + "/functions/v1/loyverse-callback";
  const url = new URL("https://api.loyverse.com/oauth/authorize");
  url.searchParams.set("client_id", clientId);
  url.searchParams.set("response_type", "code");
  url.searchParams.set("redirect_uri", redirect);
  url.searchParams.set("scope", "ITEMS_READ RECEIPTS_READ STORES_READ");
  url.searchParams.set("state", state);
  return respond(200, {
    success: true, provider: "loyverse", authorization_url: url.toString(),
    expires_in_seconds: 600,
  });
});
