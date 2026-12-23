#!/usr/bin/env bash
# Start Firefox on a profile, as 1000-websites parrot/common/launch-browser.sh
# does for Firefox. Proxy and home page are in the profile.
#
#   launch-firefox.sh <profile-dir> [url]
set -euo pipefail
PROFILE="${1:?usage: launch-firefox.sh <profile-dir> [url]}"
exec firefox --profile "$PROFILE" --no-remote --new-instance "${2:-about:blank}"
