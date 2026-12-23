# The replay proxy image with the data set inside: mitmproxy and the archived
# content of every page of pages.csv, saved once from the Wayback Machine
# (tools/make-dataset.py). The image tag is the name of the data set, so a
# batch that names the tag always replays the same bytes. The proxy code itself
# comes from the repository (/tmp/repo/proxy), as for every GMT service.
#
# Built by tools/build-data-image.sh with the data set folder as the context.
FROM docker.io/mitmproxy/mitmproxy:12.3.2@sha256:9e54a042fe323e459ffd4be75f957eb81f22f9fd1237155c15effb7c12b83480
COPY . /archive-data/
