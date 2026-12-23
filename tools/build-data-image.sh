#!/usr/bin/env bash
# build-data-image.sh <data set folder> : build the proxy image with the data set.
#
# The tag is ribalba/archived-websites-data:<name of the data set>, from the
# first line of its VERSION. The script checks every file of the image against
# SHA256SUMS and SHA256SUMS against dataset.txt of the repository, then prints
# the push command. It does not push.
set -euo pipefail
DATA="$(realpath "${1:?usage: build-data-image.sh <data set folder>}")"
REPO="$(cd "$(dirname "$0")/.." && pwd)"
ENGINE="${ENGINE:-docker}"
NAME="$(head -1 "$DATA/VERSION" | awk '{print $NF}')"
read -r WANT_NAME WANT_SUMS < "$REPO/dataset.txt"
[[ "$NAME" == "$WANT_NAME" ]] || { echo "data set $NAME is not the one of dataset.txt ($WANT_NAME)" >&2; exit 1; }
IMAGE="ribalba/archived-websites-data:${NAME}"
"$ENGINE" build -f "$REPO/data-image/Dockerfile" -t "$IMAGE" "$DATA"
GOT="$("$ENGINE" run --rm --entrypoint sh "$IMAGE" -c \
    'cd /archive-data && sha256sum --quiet -c SHA256SUMS && sha256sum SHA256SUMS' | awk '{print $1}')"
[[ "$GOT" == "$WANT_SUMS" ]] || { echo "the image holds data set $GOT, dataset.txt wants $WANT_SUMS" >&2; exit 1; }
echo "$IMAGE: all files match, sha256 of SHA256SUMS $GOT"
echo "push with: $ENGINE push $IMAGE"
