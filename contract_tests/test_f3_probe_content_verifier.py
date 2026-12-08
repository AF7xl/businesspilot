import hashlib
import unittest
from scripts.f3_probe_content_verifier import verify_csv_probe

PAYLOAD = b"date,category,amount\n2026-10-02,Fuel,105.00\n"
HASH = hashlib.sha256(PAYLOAD).hexdigest()

class ProbeVerifierTest(unittest.TestCase):
    def test_clean_fixture_never_enables_processing(self):
        result = verify_csv_probe(PAYLOAD, len(PAYLOAD), HASH, lambda _: "clean")
        self.assertTrue(result.file_bytes_verified)
        self.assertTrue(result.scan_verified)
        self.assertFalse(result.processing_enabled)

    def test_wrong_length_and_hash(self):
        for length, digest in [(1, HASH), (len(PAYLOAD), "a"*64), (len(PAYLOAD), "bad")]:
            result = verify_csv_probe(PAYLOAD, length, digest, lambda _: self.fail("scanner called"))
            self.assertFalse(result.file_bytes_verified)
            self.assertFalse(result.processing_enabled)

    def test_other_content_even_with_matching_hash(self):
        for data in [b"not csv", b"PK\x03\x04", b"x"*4097, b""]:
            result = verify_csv_probe(data, len(data), hashlib.sha256(data).hexdigest(),
                                      lambda _: self.fail("scanner called"))
            self.assertEqual(result.status, "quarantined")

    def test_scanner_failure_is_closed(self):
        def fail(_):
            raise RuntimeError("scanner unavailable")
        for scanner in [fail, lambda _: "unavailable", lambda _: "infected", lambda _: None]:
            result = verify_csv_probe(PAYLOAD, len(PAYLOAD), HASH, scanner)
            self.assertTrue(result.file_bytes_verified)
            self.assertFalse(result.scan_verified)
            self.assertFalse(result.processing_enabled)
            self.assertEqual(result.status, "quarantined")

if __name__ == "__main__":
    unittest.main()
