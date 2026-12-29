#!/usr/bin/env bash
# One archived page inside a batch run, one stage per GMT flow step.
#
#   ARCHIVE_PAGE=<page> ARCHIVE_URL=<url> ARCHIVE_SITE=<site> ARCHIVE_YEAR=<year> \
#       visit.sh <stage>
#
#   begin    hidden    close the previous visit and report its RESULT note,
#                      check with the proxy that this page's data is in place, a fresh
#                      copy of the template profile, Firefox started on about:blank
#   visit    MEASURED  Alt+Home, idle to 33 s
#   shot     hidden    screenshot of what the visit left on the screen
#   scroll   MEASURED  25 wheel ticks, idle to 7 s
#   sshot    hidden    screenshot after the scroll, and the replay counts
#   end      hidden    only after the last page of a run: close it and report
#
# The proxy replays the page from the saved data set. proxy/use-page.py switches
# it to the page in the hidden step before begin, so every measured second is
# the browser's work on a local copy. The shape of a visit (cold browser, Alt+Home, 30 s idle, 5 s
# of scrolling, 33 s and 7 s phases) is the one of the 1000-websites batches, so
# that an archived page and a live one measured on the same machine compare.
#
# Like 1000-websites parrot/common/batch-site.sh, a stage never fails the run:
# it exits 0 and reports in GMT notes ("<µs timestamp> <text>" on stdout, read
# because the flow sets read-notes-stdout). Every page ends with one
#
#   archive-page <page> RESULT ok <url>
#   archive-page <page> RESULT failed:<stage> <url> <reason>
#
# written in the begin step of the next page, or in the end step. Only pages
# with ok have measured phases worth reading. A failed page still idles through
# both measured phases, so that the timing of the pages after it stays the same.
# A screenshot whose window title is one of Firefox's own error pages fails the
# page too, with failed:shot or failed:sshot (see error_title).
# The other notes of a page:
#
#   archive-page <page> START <url>
#   archive-page <page> SHOT visit sd=<grey stddev> title=<window title>
#   archive-page <page> SHOT scroll sd=<grey stddev> changed=<share> title=<window title>
#   archive-page <page> REPLAY requests=<n> cached=<n> missing=<n> blocked=<n> writes=<n> MB=<x>
#
# sd is the standard deviation of the screenshot in grey, 0 to 1. Below about
# 0.02 the window is one flat colour: nothing rendered. changed is the share of
# pixels below the toolbar that differ between the two screenshots: near 0 the
# scrolling moved nothing (a page as high as the window, or one that keeps its
# own scroll box), near 1 the window shows other content. The screenshots also go
# to the screenshot server (1000-websites screenshot-server/), driver parrot,
# variant archive-<year> and archive-<year>-scroll, filed under the site, so
# that the five years of a site sit next to each other and next to its live
# shots from 1000-websites. ARCHIVE_VARIANT replaces archive-<year>, for the
# batches of tools/era-batch.py that measure in another Firefox.
set -uo pipefail

STAGE="${1:-}"
PAGE="${ARCHIVE_PAGE:-}"
URL="${ARCHIVE_URL:-}"
SITE="${ARCHIVE_SITE:-}"
YEAR="${ARCHIVE_YEAR:-}"
[[ "$STAGE" =~ ^(begin|visit|shot|scroll|sshot|end)$ && -n "$PAGE" && -n "$URL" && "$YEAR" =~ ^[0-9]{4}$ ]] \
    || { echo "usage: ARCHIVE_PAGE=.. ARCHIVE_URL=.. ARCHIVE_SITE=.. ARCHIVE_YEAR=.. visit.sh <stage>" >&2; exit 2; }

export DISPLAY="${DISPLAY:-:99}"
REPO=/tmp/repo
HERE="${REPO}/browser"
PROFILE=/tmp/parrot-profile-measure
FIREFOX_MAIN='^/opt/firefox/firefox --profile'
PROXY="http://${ARCHIVE_PROXY_HOST:-proxy}:${ARCHIVE_PROXY_PORT:-8080}"
STATE_DIR=/tmp/archive-visit
STATUS="${STATE_DIR}/${PAGE}.status"
OPEN="${STATE_DIR}/open"
PIDFILE="${STATE_DIR}/firefox.pid"
mkdir -p "$STATE_DIR"

note() { printf '%s archive-page %s %s\n' "$(date +%s%6N)" "$PAGE" "$*"; }
log()  { printf '[visit %s] %s\n' "$PAGE" "$*"; }

# The document titles of Firefox 155's own error pages, en-US
# (localization/en-US/toolkit/neterror/netError.ftl and
# localization/en-US/browser/aboutTabCrashed.ftl in its omni.ja files). A visit
# that ends on one of them did not measure the archived page. In the first
# cluster runs bbc.co.uk 2016 redirected by script to www.bbc.com, which the
# data set does not have, and the shot showed "Problem loading page" while the
# RESULT still said ok.
FIREFOX_ERROR_TITLES='^ ?(Problem loading page|Warning: Potential Security Risk Ahead|Did Not Connect: Potential Security Issue|Blocked Page|Log in to network|Invalid URL|Tab crash reporter) ?$'
error_title() { [[ "$1" =~ $FIREFOX_ERROR_TITLES ]]; }

fail() {
    local stage="$1"; shift
    [[ -s "$STATUS" ]] || printf 'failed:%s %s\n' "$stage" "$*" > "$STATUS"
    note "FAILED ${stage}: $*"
}
failed() { [[ -s "$STATUS" ]]; }

stop_firefox() {
    pkill -TERM -f '/opt/firefox/' 2>/dev/null || true
    for _ in $(seq 1 20); do
        pgrep -f '/opt/firefox/' >/dev/null 2>&1 || return 0
        sleep 0.5
    done
    pkill -KILL -f '/opt/firefox/' 2>/dev/null || true
    sleep 1
    ! pgrep -f '/opt/firefox/' >/dev/null 2>&1
}

close_open_visit() {
    [[ -s "$OPEN" ]] || return 0
    local open_page open_url
    read -r open_page open_url < "$OPEN"
    rm -f "$OPEN"
    (
        PAGE="$open_page"
        STATUS="${STATE_DIR}/${open_page}.status"
        stop_firefox || fail close "Firefox would not quit, even with SIGKILL"
        rm -rf "$PROFILE"
        if failed; then
            note "RESULT $(cut -d' ' -f1 "$STATUS") ${open_url} $(cut -d' ' -f2- "$STATUS")"
        else
            note "RESULT ok ${open_url}"
        fi
    )
}

# Firefox is up when its main process runs and its window is mapped at
# 1440x900. In the trial a Firefox once replaced its first window a few seconds
# after the start, and the visit macro then started a second Firefox inside the
# measured phase. begin waits a moment and checks, so that this happens there.
firefox_up() {
    local pid id geo
    pid="$(pgrep -f "$FIREFOX_MAIN" | head -1)"
    [[ -n "$pid" ]] || return 1
    id="$(xdotool search --onlyvisible --class firefox 2>/dev/null | tail -1)"
    [[ -n "$id" ]] || return 1
    geo="$(xdotool getwindowgeometry "$id" 2>/dev/null | sed -n 's/.*Geometry: //p')"
    [[ "$geo" == 1440x900 ]] || return 1
    echo "$pid"
}

proxy_status() {
    curl -s --max-time 10 --proxy "$PROXY" http://archive-status.invalid/
}

measured() {
    local phase="$1" macro="$2"
    bash "${HERE}/phase-clock.sh" start "$phase"
    if failed; then
        log "skipping the ${phase} macro, this page already $(cut -d' ' -f1 "$STATUS")"
    else
        python3 /usr/local/bin/replay.py "$macro" || fail "$phase" "replay.py $(basename "$macro") exited $?"
        [[ "$phase" == visit ]] && echo "$(date +%s%N) website_load=1"
    fi
    bash "${HERE}/phase-clock.sh" finish "$phase" || fail "$phase" "the ${phase} phase ran over its deadline"
    if ! failed && [[ "$(pgrep -f "$FIREFOX_MAIN" | head -1)" != "$(cat "$PIDFILE" 2>/dev/null)" ]]; then
        fail "$phase" "Firefox quit or started again during the phase"
    fi
}

shot() {
    local which="$1" variant="${ARCHIVE_VARIANT:-archive-${YEAR}}" png=/tmp/review-screenshot.png first=/tmp/review-screenshot-visit.png sd title changed=""
    [[ "$which" == scroll ]] && variant="${variant}-scroll"
    [[ "$which" == visit ]] && rm -f "$first"
    PARROT_WINDOW_CLASS=firefox bash "${HERE}/screenshot.sh" "$png"
    if [[ -s "$png" ]]; then
        sd="$(convert "$png" -colorspace Gray -format '%[fx:standard_deviation]' info: 2>/dev/null || echo none)"
        title="$(head -c 200 "$png.title" 2>/dev/null | tr -s ' \t\n' ' ')"
        if [[ "$which" == visit ]]; then
            cp "$png" "$first"
        else
            changed=" changed=$(python3 - "$first" "$png" <<'PY' 2>/dev/null || echo none
import sys
import numpy as np
from PIL import Image
a, b = (np.asarray(Image.open(p).convert('L'), dtype=np.int16) for p in sys.argv[1:3])
if a.shape != b.shape:
    print('none'); sys.exit()
top = 90  # the Firefox toolbar
print(round(float((abs(a[top:] - b[top:]) > 8).mean()), 3))
PY
)"
        fi
        note "SHOT ${which} sd=${sd}${changed} title=${title}"
        error_title "$title" && fail "$STAGE" "Firefox showed its error page '${title}'"
        bash "${HERE}/upload-screenshot.sh" "$png" parrot "$variant" "${SITE:-$URL}" "${SCREENSHOT_URL:-off}"
    else
        note "SHOT ${which} none"
    fi
}

case "$STAGE" in
begin)
    close_open_visit
    rm -f "$STATUS"
    printf '%s %s\n' "$PAGE" "$URL" > "$OPEN"
    note "START ${URL}"
    stop_firefox || fail prepare "a Firefox from the previous page would not quit"
    if ! failed; then
        status="$(proxy_status)"
        verdict="$(python3 -c '
import json, sys
try:
    s = json.loads(sys.argv[1])
except ValueError:
    print("failed the proxy gave no status"); sys.exit()
if s.get("page") != sys.argv[2]:
    print("failed the proxy serves", s.get("page"), "not this page")
else:
    f = s.get("data", {})
    print(f.get("verdict", "failed"), f.get("reason", ""))
' "$status" "$PAGE")"
        [[ "$verdict" == ok* ]] || fail data "${verdict#failed }"
    fi
    if ! failed; then
        bash "${HERE}/fresh-profile.sh" "$PROFILE" "$URL" || fail prepare "fresh-profile.sh failed"
    fi
    rm -f "$PIDFILE"
    for try in 1 2 3; do
        failed && break
        python3 /usr/local/bin/replay.py "${HERE}/start.parrot" || { fail start "replay.py start.parrot exited $?"; break; }
        sleep 3
        if pid="$(firefox_up)"; then
            echo "$pid" > "$PIDFILE"
            break
        fi
        log "Firefox did not stay up after the start (try ${try}), starting it again"
        stop_firefox || { fail start "Firefox would not quit"; break; }
        [[ "$try" == 3 ]] && fail start "Firefox did not stay up after three starts"
    done
    ;;
visit)
    measured visit "${HERE}/visit.parrot"
    ;;
shot)
    shot visit
    ;;
scroll)
    measured scroll "${HERE}/scroll.parrot"
    ;;
sshot)
    shot scroll
    note "REPLAY $(proxy_status | python3 -c '
import json, sys
try:
    r = json.load(sys.stdin).get("replay", {})
except ValueError:
    r = {}
print(" ".join("%s=%s" % (k, r.get(k, 0)) for k in ("requests", "cached", "missing", "blocked", "writes")),
      "MB=%.2f" % (r.get("bytes", 0) / 1e6))
')"
    ;;
end)
    close_open_visit
    ;;
esac
exit 0
