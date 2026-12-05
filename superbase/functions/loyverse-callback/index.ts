
import { createClient } from "npm:@supabase/supabase-js@2";

// BusinessPilot - Loyverse OAuth Callback
// Step 9H: Safe token expiry diagnostics

const commonHeaders = {
  "Content-Type": "text/plain; charset=utf-8",
  "Cache-Control": "no-store",
  "Referrer-Policy": "no-referrer",
  "X-Content-Type-Options": "nosniff",
};

function reply(
  message: string,
  status = 200,
): Response {
  return new Response(message, {
    status,
    headers: commonHeaders,
  });
}

function toHex(bytes: Uint8Array): string {
  return Array.from(bytes)
    .map((byte) =>
      byte.toString(16).padStart(2, "0")
    )
    .join("");
}

async function hashState(
  state: string,
): Promise<string> {
  const digest = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(state),
  );

  return toHex(new Uint8Array(digest));
}

// Get the privileged Supabase backend key.
// Never send this key to Flutter or the browser.

function getBackendKey(): string | null {
  const configured = Deno.env.get(
    "SUPABASE_SECRET_KEYS",
  );

  if (configured) {
    try {
      const keys = JSON.parse(configured);

      if (
        typeof keys.default === "string" &&
        keys.default.length > 0
      ) {
        return keys.default;
      }
    } catch {
      // Use the existing legacy key if available.
    }
  }

  return (
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ??
    null
  );
}

Deno.serve(
  async (req: Request): Promise<Response> => {
    if (req.method !== "GET") {
      return reply(
        "Method not allowed.",
        405,
      );
    }

    const requestUrl = new URL(req.url);

    const oauthError =
      requestUrl.searchParams.get("error");

    if (oauthError) {
      return reply(
        "BusinessPilot: Loyverse authorization " +
          "was denied or cancelled. " +
          "No account was connected.",
        400,
      );
    }

    const state =
      requestUrl.searchParams.get("state");

    const code =
      requestUrl.searchParams.get("code");

    // Validate state and authorization code format.

    if (
      !state ||
      !/^[a-f0-9]{64}$/.test(state) ||
      !code ||
      code.length > 4096
    ) {
      return reply(
        "BusinessPilot: Invalid authorization request.",
        400,
      );
    }

    const supabaseUrl =
      Deno.env.get("SUPABASE_URL");

    const backendKey = getBackendKey();

    const clientId =
      Deno.env.get("LOYVERSE_CLIENT_ID");

    const clientSecret =
      Deno.env.get("LOYVERSE_CLIENT_SECRET");

    if (
      !supabaseUrl ||
      !backendKey ||
      !clientId ||
      !clientSecret
    ) {
      console.error(
        "Callback configuration incomplete",
      );

      return reply(
        "BusinessPilot: Connection service unavailable.",
        503,
      );
    }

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

    try {
      // Step 1: Hash and verify the OAuth state.

      const stateHash =
        await hashState(state);

      const {
        data: pending,
        error: lookupError,
      } = await admin
        .from("pos_oauth_states")
        .select(
          "provider,expires_at,used_at",
        )
        .eq("state_hash", stateHash)
        .maybeSingle();

      if (lookupError) {
        console.error(
          "OAuth state lookup failed",
          lookupError.code,
        );

        return reply(
          "BusinessPilot: Unable to verify authorization.",
          500,
        );
      }

      if (
        !pending ||
        pending.provider !== "loyverse" ||
        pending.used_at !== null ||
        !pending.expires_at ||
        Number.isNaN(
          Date.parse(pending.expires_at),
        ) ||
        Date.parse(pending.expires_at) <=
          Date.now()
      ) {
        return reply(
          "BusinessPilot: Authorization expired, " +
            "invalid or already used. " +
            "Please start again.",
          400,
        );
      }

      // Step 2: Exchange authorization code
      // for tokens using Loyverse's API.

      const redirectUri =
        `${supabaseUrl}/functions/v1/loyverse-callback`;

      const form = new URLSearchParams({
        client_id: clientId,
        client_secret: clientSecret,
        redirect_uri: redirectUri,
        code: code,
        grant_type: "authorization_code",
      });

      let tokenResponse: Response;

      try {
        tokenResponse = await fetch(
          "https://api.loyverse.com/oauth/token",
          {
            method: "POST",
            headers: {
              "Content-Type":
                "application/x-www-form-urlencoded",
              "Accept": "application/json",
            },
            body: form.toString(),
            signal: AbortSignal.timeout(15000),
          },
        );
      } catch {
        console.error(
          "Loyverse token request failed",
        );

        return reply(
          "BusinessPilot: Loyverse could not be reached. " +
            "Please start the connection again.",
          502,
        );
      }

      if (!tokenResponse.ok) {
        console.error(
          "Loyverse token exchange HTTP status",
          tokenResponse.status,
        );

        return reply(
          "BusinessPilot: Loyverse authorization failed. " +
            "Please start the connection again.",
          400,
        );
      }

      // Step 3: Parse the response safely.

      let tokenData: Record<string, unknown>;

      try {
        const parsed: unknown =
          await tokenResponse.json();

        if (
          typeof parsed !== "object" ||
          parsed === null ||
          Array.isArray(parsed)
        ) {
          return reply(
            "BusinessPilot: Invalid Loyverse response.",
            502,
          );
        }

        tokenData =
          parsed as Record<string, unknown>;
      } catch {
        return reply(
          "BusinessPilot: Invalid Loyverse response.",
          502,
        );
      }

      const accessToken =
        tokenData.access_token;

      const refreshToken =
        tokenData.refresh_token;

      const tokenType =
        tokenData.token_type;

      const expiresIn =
        tokenData.expires_in;

      // Step 4: Safe diagnostics.
      // Only report booleans and expiry metadata.
      // Never log access or refresh tokens.

      const hasAccessToken =
        typeof accessToken === "string" &&
        accessToken.length > 0;

      const hasRefreshToken =
        typeof refreshToken === "string" &&
        refreshToken.length > 0;

      const tokenTypeIsBearer =
        typeof tokenType === "string" &&
        tokenType.toLowerCase() === "bearer";

      const expiresInIsInteger =
        typeof expiresIn === "number" &&
        Number.isInteger(expiresIn);

      const expiresInIsPositive =
        typeof expiresIn === "number" &&
        Number.isFinite(expiresIn) &&
        expiresIn > 0;

      const expiresInWithinCurrentLimit =
        typeof expiresIn === "number" &&
        Number.isFinite(expiresIn) &&
        expiresIn <= 2678400;

      const expiresInIsValid =
        expiresInIsInteger &&
        expiresInIsPositive &&
        expiresInWithinCurrentLimit;

      console.info(
        "Loyverse token validation:",
        {
          hasAccessToken,
          hasRefreshToken,
          tokenTypeIsBearer,

          expiresInType:
            typeof expiresIn,

          expiresInValue:
            typeof expiresIn === "number" &&
            Number.isFinite(expiresIn)
              ? expiresIn
              : null,

          expiresInIsInteger,
          expiresInIsPositive,
          expiresInWithinCurrentLimit,
          expiresInIsValid,

          scopeType:
            typeof tokenData.scope,
        },
      );

      // Step 5: Validate the token metadata.

      if (
        !hasAccessToken ||
        !hasRefreshToken ||
        !tokenTypeIsBearer ||
        !expiresInIsValid
      ) {
        console.error(
          "Invalid Loyverse token metadata",
        );

        return reply(
          "BusinessPilot: Loyverse returned " +
            "incomplete authorization data.",
          502,
        );
      }

      // Step 6: Verify read-only scopes
      // if the token response includes them.

      if (
        typeof tokenData.scope === "string"
      ) {
        const granted = new Set(
          tokenData.scope
            .trim()
            .toUpperCase()
            .split(/\s+/),
        );

        if (
          !granted.has("RECEIPTS_READ") ||
          !granted.has("ITEMS_READ")
        ) {
          console.error(
            "Required Loyverse scopes missing",
          );

          return reply(
            "BusinessPilot: Required read-only " +
              "permissions were not granted.",
            403,
          );
        }
      }

      // TypeScript now knows these are valid types.
      // A further explicit check keeps the RPC
      // arguments safely typed.

      if (
        typeof accessToken !== "string" ||
        typeof refreshToken !== "string" ||
        typeof expiresIn !== "number"
      ) {
        return reply(
          "BusinessPilot: Invalid token data.",
          502,
        );
      }

      // Step 7: Finalize via the database.
      // The SQL function atomically consumes state
      // and stores tokens in Supabase Vault.

      const {
        data: connectionId,
        error: finalizeError,
      } = await admin.rpc(
        "finalize_loyverse_connection",
        {
          p_state_hash: stateHash,
          p_access_token: accessToken,
          p_refresh_token: refreshToken,
          p_expires_in: expiresIn,
        },
      );

      if (
        finalizeError ||
        !connectionId
      ) {
        console.error(
          "OAuth finalization failed",
          finalizeError?.code ??
            "no_connection_id",
        );

        return reply(
          "BusinessPilot: Authorization was received, " +
            "but the connection could not be saved.",
          500,
        );
      }

      // Never include tokens in the response.

      return reply(
        "BusinessPilot: Loyverse connected successfully! " +
          "You can now return to your BusinessPilot dashboard.",
        200,
      );
    } catch {
      console.error(
        "Unexpected OAuth callback failure",
      );

      return reply(
        "BusinessPilot: An unexpected connection " +
          "error occurred.",
        500,
      );
    }
  },
);
