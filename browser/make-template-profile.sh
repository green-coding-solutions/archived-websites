#!/usr/bin/env bash
# Build the Firefox profile every visit copies, once per run, as a setup-command.
#
#   make-template-profile.sh            # writes /tmp/parrot-profile-template
#
# Adapted from 1000-websites parrot/common/make-synced-profile.sh, with the
# preferences of its setup-profile.sh. A fresh Firefox profile downloads about
# 33 MB of Remote Settings (certificate revocation data and more) about 30 s
# after its first start. In a measured visit that would be the browser's
# housekeeping, not the page. So this starts Firefox once on about:blank,
# waits until the sync is done and the network has been quiet for 10 s, and
# keeps the profile. browser/fresh-profile.sh copies it for every visit and
# points it at the replay proxy.
#
# Unlike in 1000-websites, the sync goes DIRECTLY to Mozilla (network.proxy.type
# 0), because the replay proxy answers only from the archive copy and blocks
# Mozilla's hosts. The visits never connect directly: fresh-profile.sh sets the
# proxy for everything.
#
# The proxy's CA (proxy/ca) is imported here, so every copy trusts it.
set -euo pipefail

export DISPLAY="${DISPLAY:-:99}"
HERE="$(dirname "$(readlink -f "$0")")"
REPO="$(dirname "$HERE")"
TEMPLATE="${PARROT_TEMPLATE_PROFILE:-/tmp/parrot-profile-template}"
CA_FILE="${REPO}/proxy/ca/mitmproxy-ca-cert.pem"
CA_NICK='archived-websites replay CA'
MIN_SECONDS=45
MAX_SECONDS=240
QUIET_SECONDS=10
QUIET_BYTES=100000
RX=/sys/class/net/eth0/statistics/rx_bytes

log() { printf '[template-profile] %s\n' "$*"; }
die() { printf '[template-profile] FATAL: %s\n' "$*" >&2; exit 1; }

for i in $(seq 1 30); do
    curl -fs -o /dev/null --max-time 5 https://firefox.settings.services.mozilla.com/v1/ && break
    (( i == 30 )) && die "Mozilla's Remote Settings server did not answer within 30 tries, the container has no direct internet"
    sleep 1
done

pkill -f -- "--profile ${TEMPLATE} " 2>/dev/null || true
rm -rf "$TEMPLATE"
mkdir -p "$TEMPLATE"
certutil -N --empty-password -d "sql:${TEMPLATE}"
certutil -A -n "$CA_NICK" -t "CT,c,c" -d "sql:${TEMPLATE}" -i "$CA_FILE"
certutil -L -d "sql:${TEMPLATE}" | grep -qF "$CA_NICK" || die "${CA_NICK} is not in the profile after the import"

python3 - "$TEMPLATE/user.js" <<'PY'
import json, sys
# The preferences of 1000-websites parrot/common/setup-profile.sh (Firefox),
# except the proxy: direct here, the replay proxy in fresh-profile.sh.
prefs = [
    ("browser.startup.homepage",                        "about:blank"),
    ("browser.startup.page",                            1),
    ("network.proxy.type",                              0),
    ("network.trr.mode",                                5),
    ("termsofuse.bypassNotification",                   True),
    ("termsofuse.acceptedVersion",                      4),
    ("datareporting.policy.dataSubmissionPolicyBypassNotification", True),
    ("app.update.auto",                                 False),
    ("app.update.enabled",                              False),
    ("browser.shell.checkDefaultBrowser",               False),
    ("browser.startup.homepage_override.mstone",        "ignore"),
    ("browser.aboutwelcome.enabled",                    False),
    ("startup.homepage_welcome_url",                    ""),
    ("startup.homepage_welcome_url.additional",         ""),
    ("browser.uitour.enabled",                          False),
    ("browser.newtabpage.activity-stream.feeds.telemetry", False),
    ("browser.newtabpage.activity-stream.telemetry",    False),
    ("browser.ping-centre.telemetry",                   False),
    ("datareporting.policy.dataSubmissionEnabled",      False),
    ("datareporting.healthreport.uploadEnabled",        False),
    ("toolkit.telemetry.enabled",                       False),
    ("toolkit.telemetry.unified",                       False),
    ("toolkit.telemetry.archive.enabled",               False),
    ("browser.safebrowsing.malware.enabled",            False),
    ("browser.safebrowsing.phishing.enabled",           False),
    ("browser.safebrowsing.downloads.enabled",          False),
    ("browser.safebrowsing.update.enabled",             False),
    ("network.captive-portal-service.enabled",          False),
    ("network.connectivity-service.enabled",            False),
    ("browser.region.update.enabled",                   False),
    ("browser.region.network.url",                      ""),
    ("browser.search.suggest.enabled",                  False),
    ("browser.urlbar.suggest.searches",                 False),
    ("browser.urlbar.suggest.quicksuggest.sponsored",   False),
    ("extensions.getAddons.cache.enabled",              False),
    ("extensions.update.enabled",                       False),
    ("extensions.pocket.enabled",                       False),
    ("dom.push.enabled",                                False),
    ("dom.webnotifications.enabled",                    False),
    ("signon.rememberSignons",                          False),
    ("browser.sessionstore.resume_from_crash",          False),
    ("browser.tabs.warnOnClose",                        False),
    ("browser.warnOnQuit",                              False),
    ("browser.translations.enable",                     False),
    ("browser.translations.automaticallyPopup",         False),
    ("browser.newtabpage.enabled",                      False),
    ("browser.newtabpage.activity-stream.feeds.topsites", False),
    ("browser.newtabpage.activity-stream.feeds.section.topstories", False),
    ("browser.newtabpage.activity-stream.feeds.system.topstories", False),
    ("browser.newtabpage.activity-stream.feeds.weatherfeed", False),
    ("browser.newtabpage.activity-stream.showSponsored", False),
    ("browser.newtabpage.activity-stream.showSponsoredTopSites", False),
    ("browser.newtabpage.activity-stream.showWeather",  False),
    ("browser.topsites.contile.enabled",                False),
    ("media.gmp-manager.updateEnabled",                 False),
    ("app.normandy.enabled",                            False),
    ("app.shield.optoutstudies.enabled",                False),
    ("messaging-system.rsexperimentloader.enabled",     False),
    ("extensions.systemAddon.update.enabled",           False),
    ("browser.ml.enable",                               False),
    ("media.webspeech.synth.dont_notify_on_error",      True),
    ("browser.eme.ui.enabled",                          False),
    ("permissions.default.geo",                         2),
    ("permissions.default.camera",                      2),
    ("permissions.default.microphone",                  2),
    ("permissions.default.xr",                          2),
    ("permissions.default.desktop-notification",        2),
    ("browser.download.alwaysOpenPanel",                False),
]
with open(sys.argv[1], "w", encoding="utf-8") as fh:
    fh.write("// Written by browser/make-template-profile.sh. Do not edit by hand.\n")
    for name, value in prefs:
        fh.write(f"user_pref({json.dumps(name)}, {json.dumps(value)});\n")
PY

rx_now() { if [[ -r "$RX" ]]; then cat "$RX"; else echo 0; fi; }
rx_start=$(rx_now)
log "starting Firefox on about:blank and waiting for its Remote Settings sync"
bash "${HERE}/launch-firefox.sh" "$TEMPLATE" about:blank >/tmp/parrot-template-profile.log 2>&1 &
started=$SECONDS

synced() {
    [[ -s "$TEMPLATE/security_state/crlite.filter" && -s "$TEMPLATE/security_state/data.safe.bin" ]]
}
quiet_since=$SECONDS
last_rx=$(rx_now)
while true; do
    sleep 1
    now_rx=$(rx_now)
    if (( now_rx - last_rx > QUIET_BYTES / QUIET_SECONDS )); then
        quiet_since=$SECONDS
    fi
    last_rx=$now_rx
    up=$(( SECONDS - started ))
    if (( up >= MIN_SECONDS )) && synced && (( SECONDS - quiet_since >= QUIET_SECONDS )); then
        break
    fi
    if (( up >= MAX_SECONDS )); then
        die "no complete sync within ${MAX_SECONDS} s. Log: $(tail -c 500 /tmp/parrot-template-profile.log)"
    fi
done
log "synced after $(( SECONDS - started )) s, $(( ($(rx_now) - rx_start) / 1000000 )) MB received"

pkill -TERM -f -- "--profile ${TEMPLATE} " 2>/dev/null || true
for _ in $(seq 1 60); do
    pgrep -f -- "--profile ${TEMPLATE} " >/dev/null 2>&1 || break
    sleep 0.5
done
pgrep -f -- "--profile ${TEMPLATE} " >/dev/null 2>&1 && die "Firefox did not quit within 30 s"
grep -q '"services.settings.last_update_seconds"' "$TEMPLATE/prefs.js" \
    || die "prefs.js has no services.settings.last_update_seconds, the sync state was not saved"
filter_bytes=$(stat -c %s "$TEMPLATE/security_state/crlite.filter")
(( filter_bytes > 1000000 )) || die "crlite.filter has only ${filter_bytes} bytes"

# What the first start left that a visit must not inherit.
(
    cd "$TEMPLATE"
    rm -rf cache2 thumbnails safebrowsing crashes minidumps \
        storage/default/http* \
        cookies.sqlite* webappsstore.sqlite* places.sqlite* favicons.sqlite* \
        sessionstore* sessionCheckpoints.json SiteSecurityServiceState.bin \
        bounce-tracking-protection.sqlite* \
        content-prefs.sqlite* formhistory.sqlite* \
        lock .parentlock
)
log "template ready in ${TEMPLATE} ($(du -sh "$TEMPLATE" | cut -f1)), CRLite filter ${filter_bytes} bytes"
