#!/usr/bin/env bash
# Replace the image's Firefox with an old release and write its template
# profile, once per run, in place of make-template-profile.sh.
#
#   old-firefox.sh <8.0.1|50.0.2|94.0.2>
#
# The archived pages were measured in Firefox 155 first. These releases are the
# ones that were current when the pages of 2011, 2016 and 2021 were captured,
# so that a page can also be measured in the browser of its time. Container,
# X server, Parrot macros, phase clock and replay data stay the same.
#
# The release comes from Mozilla's archive and must have the sha256 below. The
# archives were checked against Mozilla's SHA512SUMS (50.0.2, 94.0.2) and
# SHA1SUMS (8.0.1) on 2026-12-29.
set -euo pipefail
VERSION="${1:?usage: old-firefox.sh <version>}"
case "$VERSION" in
    8.0.1)  SHA=c95151809106fe836a231a0b59d0d4ab620714a6c82f9154fc2cfdfbb09cdb6b ;;
    50.0.2) SHA=c35e7f5970b6494a0515cf4666e3993994ff38d1be11b7d0e4dd95c546162217 ;;
    94.0.2) SHA=975ac4e4cccd91b10d997ecbc183b557e45a1cd54fb488aaf85a45b06dfbaa9e ;;
    *) echo "[old-firefox] FATAL: no sha256 for Firefox ${VERSION}" >&2; exit 2 ;;
esac
export DISPLAY="${DISPLAY:-:99}"
HERE="$(dirname "$(readlink -f "$0")")"
CA_FILE="$(dirname "$HERE")/proxy/ca/mitmproxy-ca-cert.pem"
TEMPLATE="${PARROT_TEMPLATE_PROFILE:-/tmp/parrot-profile-template}"
CA_NICK='archived-websites replay CA'
URL="https://ftp.mozilla.org/pub/firefox/releases/${VERSION}/linux-x86_64/en-US/firefox-${VERSION}.tar.bz2"
log() { printf '[old-firefox] %s\n' "$*"; }
die() { printf '[old-firefox] FATAL: %s\n' "$*" >&2; exit 1; }

# Firefox 8 needs GTK 2. All three get it, so that the containers are the same.
export DEBIAN_FRONTEND=noninteractive
apt-get -o Acquire::Retries=5 update -qq
apt-get -o Acquire::Retries=5 install -y -qq --no-install-recommends libgtk2.0-0t64 libdbus-glib-1-2 >/tmp/apt.log 2>&1 \
    || die "apt-get failed: $(tail -c 400 /tmp/apt.log)"

curl -fsSL --retry 5 --retry-all-errors -o /tmp/firefox.tar.bz2 "$URL"
echo "${SHA}  /tmp/firefox.tar.bz2" | sha256sum -c --quiet || die "wrong sha256 of ${URL}"
pkill -f '/opt/firefox/' 2>/dev/null || true
mv /opt/firefox "/opt/firefox-of-the-image"
python3 -c 'import tarfile; tarfile.open("/tmp/firefox.tar.bz2").extractall("/opt", filter="tar")'
rm /tmp/firefox.tar.bz2
bash "${HERE}/firefox-policies.sh"
GOT="$(LD_LIBRARY_PATH=/opt/firefox /opt/firefox/firefox --version 2>/dev/null)"
[[ "$GOT" == "Mozilla Firefox ${VERSION}" ]] || die "installed '${GOT}', wanted ${VERSION}"

# Firefox before 58 keeps its certificates in the old dbm format.
DB=sql; (( ${VERSION%%.*} < 58 )) && DB=dbm
rm -rf "$TEMPLATE"; mkdir -p "$TEMPLATE"
certutil -N --empty-password -d "${DB}:${TEMPLATE}"
certutil -A -n "$CA_NICK" -t "CT,C,C" -d "${DB}:${TEMPLATE}" -i "$CA_FILE"
certutil -L -d "${DB}:${TEMPLATE}" | grep -qF "$CA_NICK" || die "the replay CA is not in the profile"

# The preferences of make-template-profile.sh, so that every version has the
# same ones. An old release ignores those it does not know.
python3 - "${HERE}/make-template-profile.sh" "$TEMPLATE/user.js" <<'PY'
import re, subprocess, sys
script, out = sys.argv[1:]
code = re.search(r"<<'PY'\n(.*?)\nPY\n", open(script, encoding='utf-8').read(), re.S)[1]
subprocess.run([sys.executable, '-', out], input=code, text=True, check=True)
extra = [
    # The warm start below must not reach the network. fresh-profile.sh
    # overrides these with the replay proxy.
    ('network.proxy.type', '1'), ('network.proxy.http', '"127.0.0.1"'), ('network.proxy.http_port', '1'),
    ('network.proxy.ssl', '"127.0.0.1"'), ('network.proxy.ssl_port', '1'),
    # the two information bars of Firefox 8's first starts
    ('browser.rights.3.shown', 'true'), ('toolkit.telemetry.prompted', '2'), ('toolkit.telemetry.rejected', 'true'),
    # two modal dialogs of Firefox 8 that covered a page: http parts in an https
    # page (surveymonkey.com 2011) and a user name in the URL (ssa.gov 2011)
    ('security.warn_viewing_mixed', 'false'), ('network.http.phishy-userpass-length', '255'),
    # the modal question whether to stop a slow script (digicert.com 2026), which
    # Firefox 155 does not ask either
    ('dom.max_script_run_time', '0'),
    # the hint of Firefox 50 on its Reader View, on top of dreamhost.com 2011
    ('browser.reader.detectedFirstArticle', 'true'),
]
with open(out, 'a', encoding='utf-8') as f:
    f.writelines(f'user_pref("{k}", {v});\n' for k, v in extra)
PY

# One start, so that the first-run work of the profile is not in a visit.
bash "${HERE}/launch-firefox.sh" "$TEMPLATE" about:blank >/tmp/parrot-template-profile.log 2>&1 &
sleep 20
xdotool search --onlyvisible --class firefox >/dev/null 2>&1 || die "no window: $(tail -c 400 /tmp/parrot-template-profile.log)"
pkill -TERM -f '/opt/firefox/' || true
for _ in $(seq 1 40); do pgrep -f '/opt/firefox/' >/dev/null || break; sleep 0.5; done
pgrep -f '/opt/firefox/' >/dev/null && die "Firefox did not quit"
( cd "$TEMPLATE" && rm -rf cache2 Cache startupCache sessionstore* lock .parentlock )
log "Firefox ${VERSION}, template ready in ${TEMPLATE}"
