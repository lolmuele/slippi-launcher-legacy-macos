#!/usr/bin/env python3
"""Recover the Launcher's build-time config from the official app.

Usage: python3 -I extract-env.py "Slippi Launcher.app" > launcher/.env

Upstream's CI writes a private .env (Firebase web config and Slippi's server
URLs) before building; webpack inlines those values into the bundle. Without
them the app can't log in or play online. The values are public: they ship
inside every official download. So this reads them back out of the official
macOS build of the same version.

Every value must be found exactly once (one distinct value); otherwise this
exits 1 and the build stops, rather than guessing.
"""
import glob
import os
import re
import sys

FIREBASE = {
    "FIREBASE_API_KEY": "apiKey",
    "FIREBASE_AUTH_DOMAIN": "authDomain",
    "FIREBASE_DATABASE_URL": "databaseURL",
    "FIREBASE_PROJECT_ID": "projectId",
    "FIREBASE_STORAGE_BUCKET": "storageBucket",
    "FIREBASE_MESSAGING_SENDER_ID": "messagingSenderId",
    "FIREBASE_APP_ID": "appId",
    "FIREBASE_MEASUREMENT_ID": "measurementId",
}
LOCAL = re.compile(rb"//(127\.0\.0\.1|localhost)[:/]")


def main() -> int:
    app = sys.argv[1]
    res = os.path.join(app, "Contents", "Resources")
    blobs = []
    asar = os.path.join(res, "app.asar")
    if not os.path.isfile(asar):
        sys.stderr.write(f"ERROR: {asar} not found\n")
        return 1
    with open(asar, "rb") as f:
        blobs.append(f.read())
    for path in glob.glob(os.path.join(res, "app.asar.unpacked", "dist", "**", "*.js"), recursive=True):
        with open(path, "rb") as f:
            blobs.append(f.read())

    def distinct(pattern: bytes, keep=lambda v: True) -> set:
        found = set()
        for b in blobs:
            for m in re.finditer(pattern, b):
                if keep(m.group(0)):
                    found.add(m.group(1).decode("utf-8"))
        return found

    env = {}
    errors = []
    for var, key in FIREBASE.items():
        env[var] = distinct(rb'\b%s:"([^"\\]{1,200})"' % key.encode())
    env["SLIPPI_GRAPHQL_ENDPOINT"] = distinct(rb'"(https://[^"\\]{1,200}/graphql)"')
    env["SLIPPI_WS_SERVER"] = distinct(rb'"(wss?://[^"\\]{1,200})"', keep=lambda m: not LOCAL.search(m))

    out = []
    for var, values in env.items():
        if len(values) != 1:
            errors.append(f"{var}: expected 1 distinct value, found {len(values)}: {sorted(values)}")
            continue
        out.append(f"{var}={values.pop()}")

    if not errors and not any(line.startswith("FIREBASE_API_KEY=AIza") for line in out):
        errors.append("FIREBASE_API_KEY doesn't look like a Firebase web API key")

    if errors:
        sys.stderr.write("ERROR: couldn't read the official build's config:\n  " + "\n  ".join(errors) + "\n")
        return 1
    print("\n".join(out))
    sys.stderr.write("Recovered: " + ", ".join(v.split("=", 1)[0] for v in out) + "\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
