
import { createClient } from "npm:@supabase/supabase-js@2";

// BusinessPilot - Step 9J-B
// Secure, read-only Loyverse API connection test.

const headers = {
  "Content-Type": "application/json",
  "Cache-Control": "no-store",
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, apikey, x-client-info, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function respond(
  data: Record<string, unknown>,
  status = 200,
): Response {
  return new Response(JSON.stringify(data), {
    status,
    headers,
  });
}

function isUuid(value: unknown): value is string {
  return typeof value === "string" &&
    /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i
      .test(value);
}

function getBackendKey(): string | null {
  const keysJson = Deno.env.get("SUPABASE_SECRET_KEYS");

  if (keysJson) {
    try {
      const keys = JSON.parse(keysJson);

      if (
        typeof keys.default === "string" &&
        keys.default.length > 0
      ) {
        return keys.default;
      }
    } catch {
      // Fall back to the legacy service role key.
    }
  }

  return Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ??
    null;
}

function getPublicKey(): string | null {
  const keysJson = Deno.env.get(
    "SUPABASE_PUBLISHABLE_KEYS",
  );

  if (keysJson) {
    try {
      const keys = JSON.parse(keysJson);

      if (
        typeof keys.default === "string" &&
        keys.default.length > 0
      ) {
        return keys.default;
      }
    } catch {
      // Fall back to the legacy anon key.
    }
  }

  return Deno.env.get("SUPABASE_ANON_KEY") ?? null;
}

Deno.serve(async (req: Request): Promise<Response> => {
  if (req.method === "OPTIONS") {
    return new Response(null, {
      status: 204,
      headers,
    });
  }

  if (req.method !== "POST") {
    return respond(
      { success: false, error: "Method not allowed" },
      405,
    );
  }

  try {
    // 1. Require an authenticated Supabase user.
    const authorization =
      req.headers.get("Authorization") ?? "";

    if (!authorization.startsWith("Bearer ")) {
      return respond(
        { success: false, error: "Login required" },
        401,
      );
    }

    const jwt = authorization.substring(7).trim();

    if (!jwt || jwt.startsWith("sb_")) {
      return respond(
        { success: false, error: "Invalid user session" },
        401,
      );
    }

    const supabaseUrl = Deno.env.get("SUPABASE_URL");
    const publicKey = getPublicKey();
    const backendKey = getBackendKey();

    if (!supabaseUrl || !publicKey || !backendKey) {
      console.error("Supabase configuration missing");

      return respond(
        { success: false, error: "Server unavailable" },
        503,
      );
    }

    const userClient = createClient(
      supabaseUrl,
      publicKey,
      {
        global: {
          headers: {
            Authorization: `Bearer ${jwt}`,
          },
        },
        auth: {
          autoRefreshToken: false,
          persistSession: false,
        },
      },
    );

    const { data: authData, error: authError } =
      await userClient.auth.getUser(jwt);

    if (authError || !authData.user) {
      return respond(
        { success: false, error: "Session expired" },
        401,
      );
    }

    // 2. Read the requested business ID.
    let body: Record<string, unknown>;

    try {
      const parsed: unknown = await req.json();

      if (
        typeof parsed !== "object" ||
        parsed === null ||
        Array.isArray(parsed)
      ) {
        throw new Error("Invalid body");
      }

      body = parsed as Record<string, unknown>;
    } catch {
      return respond(
        { success: false, error: "Invalid JSON body" },
        400,
      );
    }

    const businessId = body.business_id;

    if (!isUuid(businessId)) {
      return respond(
        {
          success: false,
          error: "Valid business_id required",
        },
        400,
      );
    }

    // 3. Verify business ownership through RLS.
    const { data: business, error: businessError } =
      await userClient
        .from("businesses")
        .select("id")
        .eq("id", businessId)
        .eq("owner_id", authData.user.id)
        .maybeSingle();

    if (businessError) {
      console.error(
        "Business verification failed",
        businessError.code,
      );

      return respond(
        {
          success: false,
          error: "Unable to verify business",
        },
        500,
      );
    }

    if (!business) {
      return respond(
        {
          success: false,
          error: "Business access denied",
        },
        403,
      );
    }

    // 4. Access the protected token only after
    // the user has passed ownership verification.
    const admin = createClient(
      supabaseUrl,
      backendKey,
      {
        auth: {
          autoRefreshToken: false,
          persistSession: false,
        },
      },
    );

    const { data: token, error: tokenError } =
      await admin.rpc("get_loyverse_access_token", {
        p_business_id: businessId,
      });

    if (
      tokenError ||
      typeof token !== "string" ||
      token.length === 0
    ) {
      console.error(
        "Loyverse token retrieval failed",
        tokenError?.code ?? "missing_token",
      );

      return respond(
        {
          success: false,
          error: "Connected POS token unavailable",
        },
        409,
      );
    }

    // 5. Make a small, read-only Loyverse request.
    const endpoint = new URL(
      "https://api.loyverse.com/v1.0/items",
    );

    endpoint.searchParams.set("limit", "1");

    let apiResponse: Response;

    try {
      apiResponse = await fetch(endpoint, {
        method: "GET",
        headers: {
          Authorization: `Bearer ${token}`,
          Accept: "application/json",
        },
        signal: AbortSignal.timeout(15000),
      });
    } catch {
      console.error("Loyverse API network failure");

      return respond(
        {
          success: false,
          error: "Unable to reach Loyverse",
        },
        502,
      );
    }

    if (!apiResponse.ok) {
      console.error(
        "Loyverse API HTTP status",
        apiResponse.status,
      );

      return respond(
        {
          success: false,
          error: "Loyverse API request failed",
          loyverse_status: apiResponse.status,
        },
        502,
      );
    }

    // 6. Validate the response without exposing
    // product details or the access token.
    let result: unknown;

    try {
      result = await apiResponse.json();
    } catch {
      return respond(
        {
          success: false,
          error: "Invalid Loyverse API response",
        },
        502,
      );
    }

    if (
      typeof result !== "object" ||
      result === null ||
      Array.isArray(result)
    ) {
      return respond(
        {
          success: false,
          error: "Unexpected Loyverse response",
        },
        502,
      );
    }

    const data = result as Record<string, unknown>;

    if (!Array.isArray(data.items)) {
      return respond(
        {
          success: false,
          error: "Missing items array in response",
        },
        502,
      );
    }

    // Return only non-sensitive test information.
    return respond({
      success: true,
      provider: "loyverse",
      api_connected: true,
      endpoint: "items",
      returned_items: data.items.length,
      tested_at: new Date().toISOString(),
    });
  } catch {
    console.error("Unexpected Loyverse API test error");

    return respond(
      {
        success: false,
        error: "Unexpected server error",
      },
      500,
    );
  }
});
