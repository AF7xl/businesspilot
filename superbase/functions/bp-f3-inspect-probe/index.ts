// F3.2b synthetic-only staging inspection. No scanner, receipt writes or processing.
const STAGING = "https://jebtzfbywaemiwargyxb.supabase.co";
const MAX = 4096;
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const fixture = new TextEncoder().encode("date,category,amount\n2026-10-02,Fuel,105.00\n");
function reply(status: number, result: string, verified = false) {
  return Response.json({status: result, file_bytes_verified: verified,
    scan_verified: false, processing_enabled: false, synthetic_only: true},
    {status, headers: {"Cache-Control": "no-store"}});
}
async function bounded(response: Response, max: number): Promise<Uint8Array> {
  if (!response.body) throw Error("missing body");
  const reader = response.body.getReader();
  const output = new Uint8Array(max);
  let count = 0;
  try {
    while (true) {
      const {done, value} = await reader.read();
      if (done) return output.slice(0, count);
      if (count + value.length > max) throw Error("limit");
      output.set(value, count); count += value.length;
    }
  } finally { await reader.cancel().catch(() => {}); }
}
Deno.serve(async (req: Request) => {
  if (Deno.env.get("SUPABASE_URL")?.replace(/\/$/, "") !== STAGING)
    return reply(503, "disabled");
  if (req.method !== "POST") return reply(405, "method_not_allowed");
  const auth = req.headers.get("Authorization");
  if (!auth || !/^Bearer [A-Za-z0-9_.-]+$/.test(auth)) return reply(401, "unauthorized");
  const anon = Deno.env.get("SUPABASE_ANON_KEY");
  const admin = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!anon || !admin) return reply(503, "unavailable");
  try {
    const body = JSON.parse(new TextDecoder().decode(await bounded(new Response(req.body), 1024)));
    if (!body || typeof body.business_id !== "string" || typeof body.upload_id !== "string" ||
      !UUID.test(body.business_id) || !UUID.test(body.upload_id) ||
      Object.keys(body).length !== 2) return reply(400, "invalid_request");
    const userHeaders = {apikey: anon, Authorization: auth};
    const user = await fetch(STAGING+"/auth/v1/user", {headers: userHeaders,
      redirect: "error", signal: AbortSignal.timeout(10000)});
    if (!user.ok) return reply(401, "unauthorized");
    const profile = await user.json();
    if (!profile.id || profile.is_anonymous !== false) return reply(403, "denied");
    const status = await fetch(STAGING+"/rest/v1/rpc/bp_storage_probe_status", {
      method: "POST", headers: {...userHeaders, "Content-Type": "application/json"},
      body: JSON.stringify({p_business_id: body.business_id,p_upload_id: body.upload_id}),
      redirect: "error", signal: AbortSignal.timeout(10000)});
    if (!status.ok) return reply(403, "denied");
    const receipt = await status.json();
    if (receipt.upload_id !== body.upload_id || receipt.status !== "quarantined_unverified" ||
      receipt.object_metadata_present !== true || receipt.processing_enabled !== false)
      return reply(409, "not_quarantined");
    // Object path is derived exclusively from authorized canonical UUIDs.
    const object = await fetch(STAGING+"/storage/v1/object/authenticated/bp-f3-probe/"+
      body.business_id+"/"+body.upload_id+"/probe.csv", {
      headers: {apikey:admin,Authorization:"Bearer "+admin},
      redirect:"error",signal:AbortSignal.timeout(10000)});
    if (!object.ok) return reply(409,"storage_unavailable");
    const bytes = await bounded(object, MAX);
    const hash = async (v: Uint8Array) => new Uint8Array(await crypto.subtle.digest("SHA-256",v));
    const actual = await hash(bytes), expected = await hash(fixture);
    if (bytes.length !== fixture.length || !actual.every((v,i)=>v===expected[i]) ||
      !bytes.every((v,i)=>v===fixture[i])) return reply(422,"fixture_mismatch");
    // No scanner configured. Never advertise scan clearance or release.
    return reply(200,"quarantined_scan_pending",true);
  } catch { return reply(503,"verification_unavailable"); }
});
