# F3 Secure Unified Data Hub
Status: F3.1 verified; F3.2a quarantine probe deployed and awaiting actual authenticated HTTP smoke test. F3 is not complete.

## Ordered checkpoints
1. Metadata intent reservation: private registry and authorization/idempotency. Done for tested staging cases.
2. Private original file object: F3.2a staging quarantine probe SQL policy tests passed; actual HTTP smoke pending. F3.2b actual byte/hash/type/scan verification and immutable receipt pending.
3. Durable processing job registry: atomic claim, expiry, fencing, retry, cancellation and recovery. Pending.
4. Attractive responsive Data Hub: upload, progress, file list and review handoff, no financial import on upload. Pending.
5. End-to-end staging QA: two real authenticated tenants, HTTP/storage denial, simultaneous retry/quota/lease, malicious/oversized uploads, recovery, no ledger writes. Pending.

## F3.1 API
`public.bp_reserve_upload_intent(p_business_id uuid, p_source_id uuid, p_file_name text, p_media_type text, p_declared_bytes bigint, p_client_sha256 text, p_intent_key uuid)` returns a metadata reservation receipt. The source must be active spreadsheet for the signed-in business owner. It never verifies file bytes or enables processing. UUID intent key is retry identity, not content identity or transaction ID. Limits are staging defaults (50 MiB maximum, 10 active reservations, 15 minutes), subject to measured capacity and policy. No direct client registry writes. Retention/cleanup policy remains open. Registry belongs to private bp_ingest schema, do not expose it. Public invoker wrapper calls explicitly authorized private function.

## Verification and rollback
Migration recorded from actual staging ledger 20261208100257. SQL tests in superbase/tests/f3_upload_intent_registry_rollback.sql run in a transaction and use only synthetic businesses. No actual client JWT or concurrent HTTP testing yet. Security advisory for private table with RLS/no policy is intentional deny-all. Legacy public definer RPC findings still require review. If needed, disable access by revoking wrapper EXECUTE under authorized change; do not drop data or migrations. Production not touched. No real file should be uploaded until F3.2+ acceptance.

## F3.2a staging smoke test (synthetic only)
Run from project root: `python scripts/f3_storage_probe.py`. Uses config/staging.json or asks for the actual local config path. Only BusinessPilot-staging URL and publishable/anon key accepted. Enter your existing staging email and password locally; never send credentials in chat. Expected final line F3_STORAGE_HTTP_PROBE_PASS. Send only PASS/FAIL output. Script transfers a fixed tiny CSV and checks actual Storage permissions. No real customer files. Metadata presence is not verified bytes or malware safety. Bucket cap 4096 bytes, no read/update/delete by client; declared fingerprint gate can be spoofed by a client, so quarantine is mandatory. Test uses one synthetic object and persistent dedicated source/intent; cleanup later through Storage API, no SQL object deletion. Stop on failure. F3.2b actual byte verification and scanning still required before general uploads; no processing or financial posting.
