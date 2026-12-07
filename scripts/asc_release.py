"""Prepare an iOS version's store listing and (optionally) submit it to App Review.

Usage:
  asc_release.py <bundle id> <version> <build> --whats-new F --description F --notes F \
      [--shots DISPLAY_TYPE=DIR ...] [--submit]

Creates the App Store version with the build (or reuses it), sets What's New
and the description, copies the review details from the live version with the
notes replaced, fills unanswered age-rating questions from the live app info,
replaces each named screenshot set with the PNGs in DIR (sorted by name),
waits until Apple has processed them, and with --submit sends the version to
App Review. Release type AFTER_APPROVAL. Review-detail values are never printed.

Reads APPSTORE_KEY_ID and APPSTORE_ISSUER_ID from the environment or, when
they are not set, from ~/.config/ios-signing/.env (never printed), and the
matching key from ~/.appstoreconnect/private_keys/. Without --shots the
screenshots Apple carried over from the previous version stay as they are.
Same script as tendrite-ios/scripts/asc_release.py.
"""
import argparse
import hashlib
import os
import sys
import time
import urllib.request

import jwt
import requests

parser = argparse.ArgumentParser()
parser.add_argument("bundle")
parser.add_argument("version")
parser.add_argument("build")
parser.add_argument("--whats-new", required=True)
parser.add_argument("--description", required=True)
parser.add_argument("--notes", required=True)
parser.add_argument("--shots", action="append", default=[])
parser.add_argument("--submit", action="store_true")
args = parser.parse_args()



def signing_value(name):
    """The value from the environment, else from the signing .env file."""
    if name in os.environ:
        return os.environ[name]
    with open(os.path.expanduser("~/.config/ios-signing/.env")) as handle:
        for line in handle:
            key, _, value = line.strip().removeprefix("export ").partition("=")
            if key.strip() == name:
                return value.strip().strip('"').strip("'")
    sys.exit(f"{name} is not set and not in ~/.config/ios-signing/.env")


key_id = signing_value("APPSTORE_KEY_ID")
issuer = signing_value("APPSTORE_ISSUER_ID")
key_path = os.path.expanduser(f"~/.appstoreconnect/private_keys/AuthKey_{key_id}.p8")
token = jwt.encode({"iss": issuer, "exp": int(time.time()) + 1200, "aud": "appstoreconnect-v1"},
                   open(key_path).read(), algorithm="ES256", headers={"kid": key_id})
H = {"Authorization": f"Bearer {token}", "Content-Type": "application/json"}
API = "https://api.appstoreconnect.apple.com/v1"
REVIEW_FIELDS = ["contactFirstName", "contactLastName", "contactPhone", "contactEmail",
                 "demoAccountName", "demoAccountPassword", "demoAccountRequired", "notes"]


def call(method, path, **kwargs):
    r = requests.request(method, f"{API}{path}", headers=H, **kwargs)
    if not r.ok:
        sys.exit(f"FAILED {method} {path} {r.status_code} {r.text[:800]}")
    return r.json() if r.text else {}


def rel(kind, ident):
    return {"data": {"type": kind, "id": ident}}


def read(path):
    return open(path).read().strip()


app_id = call("GET", "/apps", params={"filter[bundleId]": args.bundle})["data"][0]["id"]
build = call("GET", "/builds", params={"filter[app]": app_id, "filter[version]": args.build})["data"][0]
if build["attributes"]["processingState"] != "VALID":
    sys.exit(f"build {args.build} is {build['attributes']['processingState']}, not VALID")

versions = call("GET", f"/apps/{app_id}/appStoreVersions", params={"filter[platform]": "IOS"})["data"]
live = next(v for v in versions if v["attributes"]["appStoreState"] == "READY_FOR_SALE")
target = next((v for v in versions if v["attributes"]["versionString"] == args.version), None)

# 1. The version, with the build attached.
if target is None:
    target = call("POST", "/appStoreVersions", json={"data": {
        "type": "appStoreVersions",
        "attributes": {"platform": "IOS", "versionString": args.version, "releaseType": "AFTER_APPROVAL"},
        "relationships": {"app": rel("apps", app_id), "build": rel("builds", build["id"])}}})["data"]
    print("created version", args.version, target["id"])
else:
    call("PATCH", f"/appStoreVersions/{target['id']}/relationships/build", json=rel("builds", build["id"]))
    print("reusing version", args.version, target["id"], target["attributes"]["appStoreState"])

# 2. What's New and description for every locale.
localizations = call("GET", f"/appStoreVersions/{target['id']}/appStoreVersionLocalizations")["data"]
for loc in localizations:
    call("PATCH", f"/appStoreVersionLocalizations/{loc['id']}", json={"data": {
        "type": "appStoreVersionLocalizations", "id": loc["id"],
        "attributes": {"whatsNew": read(args.whats_new), "description": read(args.description)}}})
    print("whatsNew and description set for", loc["attributes"]["locale"])

# 3. Review details copied from the live version, with new notes.
live_detail = call("GET", f"/appStoreVersions/{live['id']}/appStoreReviewDetail").get("data")
own_response = requests.get(f"{API}/appStoreVersions/{target['id']}/appStoreReviewDetail", headers=H)
own = own_response.json().get("data") if own_response.ok else None
attrs = {k: live_detail["attributes"].get(k) for k in REVIEW_FIELDS
         if live_detail and live_detail["attributes"].get(k) is not None}
attrs["notes"] = read(args.notes)
if own:
    call("PATCH", f"/appStoreReviewDetails/{own['id']}", json={"data": {
        "type": "appStoreReviewDetails", "id": own["id"], "attributes": attrs}})
else:
    call("POST", "/appStoreReviewDetails", json={"data": {
        "type": "appStoreReviewDetails", "attributes": attrs,
        "relationships": {"appStoreVersion": rel("appStoreVersions", target["id"])}}})
print("review details set:", sorted(attrs))

# 4. Age rating: an editable app info must have every question answered.
infos = call("GET", f"/apps/{app_id}/appInfos")["data"]
live_info = next((i for i in infos if i["attributes"].get("appStoreState") == "READY_FOR_SALE"), None)
for info in infos:
    if info["attributes"].get("appStoreState") == "READY_FOR_SALE":
        continue
    decl = call("GET", f"/appInfos/{info['id']}/ageRatingDeclaration")["data"]
    missing = [k for k, v in decl["attributes"].items() if v is None]
    if not missing:
        continue
    source = call("GET", f"/appInfos/{live_info['id']}/ageRatingDeclaration")["data"]["attributes"] if live_info else {}
    fill = {k: source[k] for k in missing if source.get(k) is not None}
    if fill:
        call("PATCH", f"/ageRatingDeclarations/{decl['id']}", json={"data": {
            "type": "ageRatingDeclarations", "id": decl["id"], "attributes": fill}})
    print("age rating filled from live:", sorted(fill), "still unanswered:", sorted(set(missing) - set(fill)))


# 5. Screenshots.
def upload_screenshot(set_id, path):
    with open(path, "rb") as handle:
        blob = handle.read()
    reserved = call("POST", "/appScreenshots", json={"data": {"type": "appScreenshots",
        "attributes": {"fileName": os.path.basename(path), "fileSize": len(blob)},
        "relationships": {"appScreenshotSet": rel("appScreenshotSets", set_id)}}})["data"]
    for op in reserved["attributes"]["uploadOperations"]:
        chunk = blob[op["offset"]:op["offset"] + op["length"]]
        headers = {h["name"]: h["value"] for h in op["requestHeaders"]}
        request = urllib.request.Request(op["url"], data=chunk, method=op["method"], headers=headers)
        with urllib.request.urlopen(request) as response:
            response.read()
    call("PATCH", f"/appScreenshots/{reserved['id']}", json={"data": {"type": "appScreenshots",
        "id": reserved["id"], "attributes": {"uploaded": True, "sourceFileChecksum": hashlib.md5(blob).hexdigest()}}})
    return reserved["id"]


uploaded = []
en_us = next(l for l in localizations if l["attributes"]["locale"] == "en-US")
sets = call("GET", f"/appStoreVersionLocalizations/{en_us['id']}/appScreenshotSets")["data"]
for spec in args.shots:
    display_type, folder = spec.split("=", 1)
    files = sorted(os.path.join(folder, f) for f in os.listdir(folder) if f.endswith(".png"))
    shot_set = next((s for s in sets if s["attributes"]["screenshotDisplayType"] == display_type), None)
    if shot_set is None:
        shot_set = call("POST", "/appScreenshotSets", json={"data": {"type": "appScreenshotSets",
            "attributes": {"screenshotDisplayType": display_type},
            "relationships": {"appStoreVersionLocalization": rel("appStoreVersionLocalizations", en_us["id"])}}})["data"]
    for old in call("GET", f"/appScreenshotSets/{shot_set['id']}/appScreenshots")["data"]:
        call("DELETE", f"/appScreenshots/{old['id']}")
    for path in files:
        uploaded.append(upload_screenshot(shot_set["id"], path))
    order = call("GET", f"/appScreenshotSets/{shot_set['id']}/appScreenshots")["data"]
    print(display_type, "now:", [s["attributes"]["fileName"] for s in order])

for attempt in range(40):
    states = {sid: (call("GET", f"/appScreenshots/{sid}")["data"]["attributes"].get("assetDeliveryState") or {})
              for sid in uploaded}
    failed = {sid: s for sid, s in states.items() if s.get("state") == "FAILED"}
    if failed:
        sys.exit(f"screenshot processing failed: {failed}")
    if all(s.get("state") == "COMPLETE" for s in states.values()):
        print("all", len(uploaded), "screenshots processed")
        break
    time.sleep(10)
else:
    sys.exit("screenshots still processing after 400 s; not submitting")

if not args.submit:
    print("prepared, not submitted")
    sys.exit(0)

# 6. Review submission.
open_subs = call("GET", "/reviewSubmissions", params={
    "filter[app]": app_id, "filter[platform]": "IOS", "filter[state]": "READY_FOR_REVIEW"})["data"]
submission = open_subs[0] if open_subs else call("POST", "/reviewSubmissions", json={"data": {
    "type": "reviewSubmissions", "attributes": {"platform": "IOS"},
    "relationships": {"app": rel("apps", app_id)}}})["data"]
call("POST", "/reviewSubmissionItems", json={"data": {
    "type": "reviewSubmissionItems",
    "relationships": {"reviewSubmission": rel("reviewSubmissions", submission["id"]),
                      "appStoreVersion": rel("appStoreVersions", target["id"])}}})
done = call("PATCH", f"/reviewSubmissions/{submission['id']}", json={"data": {
    "type": "reviewSubmissions", "id": submission["id"], "attributes": {"submitted": True}}})["data"]
print("submission", done["id"], done["attributes"]["state"])
state = call("GET", f"/appStoreVersions/{target['id']}")["data"]["attributes"]
print("version", args.version, state["appStoreState"], state["releaseType"])
