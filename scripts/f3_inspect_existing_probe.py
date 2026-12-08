"""Read-only authenticated check of existing F3 synthetic quarantine object.
No uploads, no financial writes, no credentials printed.
"""
import argparse
import getpass
import sys
import warnings
from pathlib import Path
from f3_storage_probe import Client, read_config, check, deny, safe_uuid, ProbeError

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--config", required=True)
    parser.add_argument("--upload-id", required=True)
    args = parser.parse_args()
    try:
        upload = safe_uuid(args.upload_id)
        client = Client(read_config(Path(args.config)))
        endpoint = "/functions/v1/bp-f3-inspect-probe"
        import json
        request = lambda body, authenticated=True: client.request(
            "POST", endpoint, json.dumps(body).encode(), authenticated=authenticated)
        deny(request({"business_id":upload,"upload_id":upload},False)[0], "unauthenticated inspection denied")
        email = input("Staging login email: ").strip()
        warnings.simplefilter("error", getpass.GetPassWarning)
        password = getpass.getpass("Staging password (hidden): ")
        try:
            auth = client.json_request("POST","/auth/v1/token?grant_type=password",
                                       {"email":email,"password":password},authenticated=False)
        finally:
            del password
        client.token = auth.get("access_token")
        check(isinstance(client.token,str) and bool(client.token),"Missing session")
        del auth
        businesses = client.json_request("GET","/rest/v1/businesses?select=id&limit=2")
        check(isinstance(businesses,list) and len(businesses)==1,"Expected one owned staging business")
        business = safe_uuid(businesses[0]["id"])
        import uuid
        deny(request({"business_id":str(uuid.uuid4()),"upload_id":upload})[0], "unowned business denied")
        deny(request({"business_id":business,"upload_id":str(uuid.uuid4())})[0], "unknown upload denied")
        code, raw = request({"business_id":business,"upload_id":upload})
        check(code==200,f"Inspection HTTP {code}")
        result = json.loads(raw)
        check(result == {"status":"quarantined_scan_pending","file_bytes_verified":True,
                         "scan_verified":False,"processing_enabled":False,"synthetic_only":True},
              "Unexpected inspection result")
        print("F3_SERVER_BYTES_INSPECTION_PASS")
        print("Malware scan remains pending; processing disabled.")
        return 0
    except (ProbeError, OSError, ValueError, TypeError, KeyError, getpass.GetPassWarning) as exc:
        print("F3_SERVER_BYTES_INSPECTION_FAIL:", str(exc) if isinstance(exc,ProbeError) else type(exc).__name__)
        return 1

if __name__ == "__main__":
    sys.exit(main())
