# F3 Secure Unified Data Hub
Status: F3.1 deployed to staging and SQL-role tested. F3 is not complete.

## Ordered checkpoints
1. Metadata intent reservation: private registry and authorization/idempotency. Done for tested staging cases.
2. Private original file object: enforce exact authorized object key, no overwrite, actual size/type/hash/scan verification and immutable receipt. Pending.
3. Durable processing job registry: atomic claim, expiry, fencing, retry, cancellation and recovery. Pending.
4. Attractive responsive Data Hub: upload, progress, file list and review handoff, no financial import on upload. Pending.
5. End-to-end staging QA: two real authenticated tenants, HTTP/storage denial, simultaneous retry/quota/lease, malicious/oversized uploads, recovery, no ledger writes. Pending.

## F3.1 API
`public.bp_reserve_upload_intent(p_business_id uuid, p_source_id uuid, p_file_name text, p_media_type text, p_declared_bytes bigint, p_client_sha256 text, p_intent_key uuid)` returns a metadata reservation receipt. The source must be active spreadsheet for the signed-in business owner. It never verifies file bytes or enables processing. UUID intent key is retry identity, not content identity or transaction ID. Limits are staging defaults (50 MiB maximum, 10 active reservations, 15 minutes), subject to measured capacity and policy. No direct client registry writes. Retention/cleanup policy remains open. Registry belongs to private bp_ingest schema, do not expose it. Public invoker wrapper calls explicitly authorized private function.

## Verification and rollback
Migration recorded from actual staging ledger 20261208100257. SQL tests in superbase/tests/f3_upload_intent_registry_rollback.sql run in a transaction and use only synthetic businesses. No actual client JWT or concurrent HTTP testing yet. Security advisory for private table with RLS/no policy is intentional deny-all. Legacy public definer RPC findings still require review. If needed, disable access by revoking wrapper EXECUTE under authorized change; do not drop data or migrations. Production not touched. No real file should be uploaded until F3.2+ acceptance.
