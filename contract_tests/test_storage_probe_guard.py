"""Offline tests for the staging smoke-test guard; never makes HTTP requests."""
import importlib.util
import json
import tempfile
import unittest
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
spec=importlib.util.spec_from_file_location("probe",ROOT/"scripts/f3_storage_probe.py")
probe=importlib.util.module_from_spec(spec)
spec.loader.exec_module(probe)
class ProbeGuardTests(unittest.TestCase):
    def cfg(self,url,key):
        with tempfile.TemporaryDirectory() as d:
            p=Path(d)/"config.json"
            p.write_text(json.dumps({"SUPABASE_URL":url,"SUPABASE_PUBLISHABLE_KEY":key}))
            return probe.read_config(p)
    def test_staging_only(self):
        self.assertEqual(self.cfg(probe.STAGING_URL,"sb_publishable_test"),"sb_publishable_test")
        with self.assertRaises(probe.ProbeError):
            self.cfg("https://jgukquznqbgurmifowhm.supabase.co","sb_publishable_test")
    def test_no_secret(self):
        with self.assertRaises(probe.ProbeError):
            self.cfg(probe.STAGING_URL,"sb_secret_test")
    def test_fixed_synthetic_payload(self):
        self.assertEqual(probe.PAYLOAD,b"date,category,amount\n2026-10-02,Fuel,105.00\n")
    def test_reject_server_error_as_denial(self):
        with self.assertRaises(probe.ProbeError):
            probe.deny(500,"test")
