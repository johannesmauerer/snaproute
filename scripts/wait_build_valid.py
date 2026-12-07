"""Wait until an uploaded build finishes processing in App Store Connect.

Usage: PYTHONPATH=<this folder> python3 wait_build_valid.py <bundle id> <version> <build number>

Prints a line whenever the processing state changes, then the internal
TestFlight state once the build is VALID. Exits 0 on VALID, 1 on a failed
build or after an hour. Never prints the key or the token.
"""
import json
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

from asc_build_status import load_env, token

API = "https://api.appstoreconnect.apple.com/v1"


def get(path, params, auth):
    url = f"{API}/{path}?{urllib.parse.urlencode(params)}"
    request = urllib.request.Request(url, headers={"Authorization": f"Bearer {auth}"})
    with urllib.request.urlopen(request, timeout=30) as response:
        return json.load(response)


def find_build(app_id, version, number, auth):
    builds = get("builds", {
        "filter[app]": app_id,
        "filter[version]": number,
        "filter[preReleaseVersion.version]": version,
        "include": "buildBetaDetail",
        "limit": 5,
    }, auth)
    if not builds["data"]:
        return "NOT_LISTED", None
    detail = next((item for item in builds.get("included", []) if item["type"] == "buildBetaDetails"), None)
    internal = detail["attributes"].get("internalBuildState") if detail else None
    return builds["data"][0]["attributes"]["processingState"], internal


def main():
    bundle_id, version, number = sys.argv[1:4]
    env = load_env("~/.config/ios-signing/.env")
    deadline = time.time() + 60 * 60
    app_id = None
    last = None
    while time.time() < deadline:
        try:
            auth = token(env)
            if app_id is None:
                app_id = get("apps", {"filter[bundleId]": bundle_id}, auth)["data"][0]["id"]
            state, internal = find_build(app_id, version, number, auth)
        except (urllib.error.URLError, TimeoutError) as error:
            print(time.strftime("%H:%M"), "request failed, retrying:", error, flush=True)
            time.sleep(30)
            continue
        if state != last:
            print(time.strftime("%H:%M"), number, state, flush=True)
            last = state
        if state == "VALID":
            print(time.strftime("%H:%M"), number, "TestFlight internal:", internal, flush=True)
            return 0
        if state in ("FAILED", "INVALID"):
            return 1
        time.sleep(30)
    print("timed out after an hour", flush=True)
    return 1


if __name__ == "__main__":
    sys.exit(main())
