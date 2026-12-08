"""F3.2a: staging-only synthetic Storage HTTP smoke test, no business files.
Uses the local publishable/anon key and an interactive staging account login.
No secret/service-role key is accepted. No token or password is printed.
"""
import argparse
import base64
import getpass
import json
import ssl
import sys
import uuid
import warnings
from pathlib import Path
from urllib.error import HTTPError, URLError
from urllib.request import (Request, build_opener, HTTPRedirectHandler,
                            HTTPSHandler)

STAGING_URL = "https://jebtzfbywaemiwargyxb.supabase.co"
BUCKET = "bp-f3-probe"
PAYLOAD = b"date,category,amount\n2026-10-02,Fuel,105.00\n"

class ProbeError(Exception):
    pass

class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None

def check(ok, label):
    if not ok:
        raise ProbeError(label)

def read_config(path):
    data = json.loads(Path(path).read_text(encoding="utf-8-sig"))
    check(data.get("SUPABASE_URL", "").rstrip("/") == STAGING_URL,
          "Refused: configuration is not BusinessPilot staging.")
    key = data.get("SUPABASE_PUBLISHABLE_KEY", "")
    check(isinstance(key, str) and bool(key), "Missing publishable key.")
    if not key.startswith("sb_publishable_"):
        try:
            body = key.split(".")[1]
            role = json.loads(base64.urlsafe_b64decode(body+"="*(-len(body)%4)))["role"]
        except (IndexError, KeyError, ValueError, TypeError):
            raise ProbeError("Use the staging publishable key, not a secret key.") from None
        check(role == "anon", "Refused: only the anon/publishable key may be used.")
    return key

def safe_uuid(value):
    try:
        canonical = str(uuid.UUID(value))
    except (ValueError, AttributeError, TypeError):
        raise ProbeError("Unexpected identity from server.") from None
    check(value == canonical, "Unexpected noncanonical identity from server.")
    return canonical

class Client:
    def __init__(self, key):
        self.key = key
        self.token = None
        self.opener = build_opener(NoRedirect(), HTTPSHandler(context=ssl.create_default_context()))

    def request(self, method, path, data=None, content_type="application/json", authenticated=True, extra=None):
        headers = {"apikey": self.key, "Accept": "application/json"}
        if authenticated and self.token:
            headers["Authorization"] = "Bearer "+self.token
        if data is not None:
            headers["Content-Type"] = content_type
        if extra:
            headers.update(extra)
        req = Request(STAGING_URL+path, data=data, headers=headers, method=method)
        try:
            with self.opener.open(req, timeout=45) as response:
                return response.status, response.read(32768)
        except HTTPError as error:
            with error:
                return error.code, error.read(32768)

    def json_request(self, method, path, body=None, authenticated=True):
        payload = None if body is None else json.dumps(body).encode("utf-8")
        code, raw = self.request(method,path,payload,authenticated=authenticated)
        check(200 <= code < 300, f"HTTP {code}: {path.split('?')[0]}")
        try:
            return json.loads(raw)
        except ValueError:
            raise ProbeError("Invalid JSON response.") from None

    def rpc(self, name, args):
        return self.json_request("POST","/rest/v1/rpc/"+name,args)

def deny(code, label):
    # Not a passing denial if the server crashed, redirected, or was throttled.
    check(code in (400,401,403,404,409), f"{label}: expected denial, received HTTP {code}.")
    print(f"PASS {label} (HTTP {code})")

def run(client):
    email = input("Staging login email: ").strip()
    warnings.simplefilter("error", getpass.GetPassWarning)
    password = getpass.getpass("Staging password (hidden): ")
    try:
        auth = client.json_request("POST","/auth/v1/token?grant_type=password",
                                   {"email":email,"password":password},authenticated=False)
    finally:
        del password
    client.token = auth.get("access_token")
    check(isinstance(client.token,str) and bool(client.token), "Staging login failed.")
    del auth
    print("PASS authenticated staging session")
    businesses = client.json_request("GET","/rest/v1/businesses?select=id&limit=2")
    check(isinstance(businesses,list) and len(businesses)==1,
          "Expected exactly one owned staging business; no upload performed.")
    business = safe_uuid(businesses[0]["id"])
    intent = str(uuid.uuid4())
    args = {"p_business_id":business,"p_intent_key":intent}
    r = client.rpc("bp_prepare_storage_probe",args)
    upload = safe_uuid(r["upload_id"])
    expected_key = f"{business}/{upload}/probe.csv"
    check(r.get("object_key")==expected_key and r.get("bucket")==BUCKET and
          r.get("status")=="reserved" and r.get("synthetic_only") is True and
          r.get("processing_enabled") is False and r.get("file_bytes_verified") is False,
          "Unsafe or invalid reservation receipt.")
    replay=client.rpc("bp_prepare_storage_probe",args)
    check(replay.get("upload_id")==upload and replay.get("replayed") is True,
          "Reservation retry returned another identity.")
    print("PASS reservation and identical retry")
    status_args={"p_business_id":business,"p_upload_id":upload}
    initial=client.rpc("bp_storage_probe_status",status_args)
    check(initial.get("object_metadata_present") is False, "Unexpected preexisting object.")
    prefix="/storage/v1/object/"+BUCKET+"/"
    wrong_path=f"{business}/{str(uuid.uuid4())}/probe.csv"
    code,_=client.request("POST",prefix+wrong_path,PAYLOAD,"text/csv",extra={"x-upsert":"false"})
    deny(code,"unreserved path rejected")
    code,_=client.request("POST",prefix+expected_key,PAYLOAD,"text/csv",extra={"x-upsert":"false"})
    check(200<=code<300,f"Reserved synthetic upload failed (HTTP {code}).")
    print("PASS synthetic file transferred")
    received=client.rpc("bp_storage_probe_status",status_args)
    check(received.get("upload_id")==upload and
          received.get("object_metadata_present") is True and
          received.get("status")=="quarantined_unverified" and
          received.get("file_bytes_verified") is False and
          received.get("scan_verified") is False and
          received.get("processing_enabled") is False,
          "Object not safely quarantined.")
    print("PASS quarantine receipt; no scan or processing claimed")
    code,_=client.request("POST",prefix+expected_key,PAYLOAD,"text/csv",extra={"x-upsert":"false"})
    deny(code,"duplicate object rejected")
    code,_=client.request("POST",prefix+expected_key,PAYLOAD,"text/csv",extra={"x-upsert":"true"})
    deny(code,"overwrite rejected")
    code,_=client.request("GET","/storage/v1/object/authenticated/"+BUCKET+"/"+expected_key)
    deny(code,"client download rejected")
    code,_=client.request("GET","/storage/v1/object/public/"+BUCKET+"/"+expected_key,authenticated=False)
    deny(code,"public download rejected")
    final=client.rpc("bp_storage_probe_status",status_args)
    check(final==received,"Quarantine receipt changed unexpectedly.")
    print("F3_STORAGE_HTTP_PROBE_PASS")
    print("One fixed synthetic CSV remains quarantined in staging for inspection.")
    print("No financial posting or processing requested.")

def main():
    parser=argparse.ArgumentParser()
    parser.add_argument("--config",default="config/staging.json",help="Existing local staging dart-define JSON")
    args=parser.parse_args()
    try:
        path=args.config
        if not Path(path).is_file():
            path=input("Path to your existing staging JSON config: ").strip().strip('"')
        key=read_config(path)
        run(Client(key))
        return 0
    except ProbeError as error:
        print("F3_STORAGE_HTTP_PROBE_FAIL:",str(error),file=sys.stderr)
        return 1
    except (OSError,ValueError,TypeError,KeyError,URLError,getpass.GetPassWarning) as error:
        print("F3_STORAGE_HTTP_PROBE_FAIL:",type(error).__name__,file=sys.stderr)
        return 1

if __name__=="__main__":
    sys.exit(main())
