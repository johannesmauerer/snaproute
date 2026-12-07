"""Shared App Store Connect helpers: read the signing .env and make an API token.

Never prints the key or the token.
"""
import os
import time

import jwt


def load_env(path):
    values = {}
    with open(os.path.expanduser(path)) as handle:
        for line in handle:
            line = line.strip()
            if not line or line.startswith("#") or "=" not in line:
                continue
            key, value = line.split("=", 1)
            if key.startswith("export "):
                key = key[len("export "):]
            values[key.strip()] = value.strip().strip('"').strip("'")
    return values


def token(env):
    key_id = env["APPSTORE_KEY_ID"]
    key_path = os.path.expanduser(f"~/.appstoreconnect/private_keys/AuthKey_{key_id}.p8")
    with open(key_path) as handle:
        private_key = handle.read()
    now = int(time.time())
    claims = {"iss": env["APPSTORE_ISSUER_ID"], "iat": now, "exp": now + 15 * 60,
              "aud": "appstoreconnect-v1"}
    return jwt.encode(claims, private_key, algorithm="ES256", headers={"kid": key_id})
