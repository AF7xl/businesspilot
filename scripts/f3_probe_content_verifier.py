"""F3.2b reference verifier. Trusted server input only; no storage or ledger writes.
A clean scanner result is necessary but never authorizes processing here.
"""
from dataclasses import dataclass
import csv
import hashlib
import hmac
import io
import re
from typing import Callable, Literal

MAX_PROBE_BYTES = 4096

@dataclass(frozen=True)
class Verification:
    status: str
    reason: str
    sha256: str | None = None
    file_bytes_verified: bool = False
    scan_verified: bool = False
    processing_enabled: bool = False

def verify_csv_probe(
    payload: bytes,
    declared_bytes: int,
    declared_sha256: str,
    scanner: Callable[[bytes], Literal["clean", "infected", "unavailable"]],
) -> Verification:
    """Bounded synthetic CSV only. Scanner must be trusted infrastructure.
    Not a general CSV/XLSX parser and not a malware scanner itself.
    """
    if type(payload) is not bytes or not 1 <= len(payload) <= MAX_PROBE_BYTES:
        return Verification("quarantined", "size_limit")
    if type(declared_bytes) is not int or declared_bytes != len(payload):
        return Verification("quarantined", "length_mismatch")
    digest = hashlib.sha256(payload).hexdigest()
    if not isinstance(declared_sha256, str) or not re.fullmatch("[0-9a-f]{64}", declared_sha256):
        return Verification("quarantined", "invalid_hash")
    if not hmac.compare_digest(digest, declared_sha256):
        return Verification("quarantined", "hash_mismatch")
    # This narrow fixture gate deliberately rejects arbitrary customer content.
    if payload != b"date,category,amount\n2026-10-02,Fuel,105.00\n":
        return Verification("quarantined", "not_synthetic_fixture")
    try:
        rows = list(csv.reader(io.StringIO(payload.decode("utf-8")), strict=True))
    except (UnicodeError, csv.Error):
        return Verification("quarantined", "invalid_csv")
    if rows != [["date", "category", "amount"], ["2026-10-02", "Fuel", "105.00"]]:
        return Verification("quarantined", "invalid_csv")
    try:
        verdict = scanner(payload)
    except Exception:
        verdict = "unavailable"
    if verdict != "clean":
        return Verification("quarantined", "infected" if verdict == "infected" else "scan_unavailable",
                            digest, True)
    return Verification("verified_fixture", "clean", digest, True, True)
