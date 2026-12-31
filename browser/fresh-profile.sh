#!/usr/bin/env bash
# A fresh profile for one visit: a copy of the template, pointed at the replay
# proxy, with the archived page as its home page.
#
#   fresh-profile.sh <profile-dir> <url>
#
# The measured Alt+Home navigates to the home page, so the URL is in the
# profile and not in the keystrokes (as in 1000-websites). Later user_pref
# lines win, so the lines appended here override the template's.
#
# The security preferences are those the dataset was recorded and judged with.
# Archived pages are old: many are plain http, mix http into https, or come
# from hosts whose certificates, pins and HSTS entries are long gone. Firefox
# would otherwise upgrade, block or refuse what the page asked for in its day.
#
# ARCHIVE_WITHOUT=images or ARCHIVE_WITHOUT=scripts shows the page without its
# images or without its JavaScript, for the batches of tools/without-batch.py.
set -euo pipefail
PROFILE="${1:?usage: fresh-profile.sh <profile-dir> <url>}"
URL="${2:?usage: fresh-profile.sh <profile-dir> <url>}"
TEMPLATE="${PARROT_TEMPLATE_PROFILE:-/tmp/parrot-profile-template}"
PROXY_HOST="${ARCHIVE_PROXY_HOST:-proxy}"
PROXY_PORT="${ARCHIVE_PROXY_PORT:-8080}"
WITHOUT="${ARCHIVE_WITHOUT:-}"
[[ "$WITHOUT" =~ ^(|images|scripts)$ ]] || { echo "[fresh-profile] FATAL: ARCHIVE_WITHOUT is '$WITHOUT', not images or scripts" >&2; exit 1; }
[[ -f "$TEMPLATE/user.js" ]] || { echo "[fresh-profile] FATAL: no template profile in $TEMPLATE" >&2; exit 1; }
rm -rf "$PROFILE"
cp -a "$TEMPLATE" "$PROFILE"
python3 - "$PROFILE/user.js" "$URL" "$PROXY_HOST" "$PROXY_PORT" "$WITHOUT" <<'PY'
import json, sys
path, url, host, port, without = sys.argv[1:6]
prefs = [
    ("network.proxy.type",                          1),
    ("network.proxy.http",                          host),
    ("network.proxy.http_port",                     int(port)),
    ("network.proxy.ssl",                           host),
    ("network.proxy.ssl_port",                      int(port)),
    ("network.proxy.share_proxy_settings",          True),
    ("network.proxy.no_proxies_on",                 ""),
    ("network.stricttransportsecurity.preloadlist", False),
    ("security.cert_pinning.enforcement_level",     0),
    ("security.pki.certificate_transparency.mode",  0),
    ("security.OCSP.enabled",                       0),
    ("dom.security.https_first",                    False),
    ("dom.security.https_first_schemeless",         False),
    ("security.mixed_content.block_active_content", False),
    ("security.mixed_content.upgrade_display_content", False),
    ("browser.startup.couldRestoreSession.count",   -1),
    ("browser.startup.page",                        0),
    ("browser.startup.homepage",                    url),
]
prefs += {"images":  [("permissions.default.image", 2)],
          "scripts": [("javascript.enabled", False)]}.get(without, [])
with open(path, "a", encoding="utf-8") as fh:
    fh.write("// Appended by browser/fresh-profile.sh for this visit.\n")
    for name, value in prefs:
        fh.write(f"user_pref({json.dumps(name)}, {json.dumps(value)});\n")
PY
printf '[fresh-profile] %s from %s, home page %s, proxy %s:%s%s\n' "$PROFILE" "$TEMPLATE" "$URL" "$PROXY_HOST" "$PROXY_PORT" "${WITHOUT:+, without $WITHOUT}"
