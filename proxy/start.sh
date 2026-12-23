#!/usr/bin/env bash
# The proxy service's command: mitmdump with the replay addon on port 8080.
#
# The CA is the one in proxy/ca, generated once for this repository and trusted
# only by the test profile (browser/make-template-profile.sh imports it). Its
# private key is public on purpose: the proxy has to sign certificates for every
# archived host, and a CA that is new in every run could not be in the template
# profile. Never trust this CA in a browser you use.
#
# lazy and upstream_cert=false: mitmproxy must not connect to a host before the
# addon has answered the request, because nothing here goes upstream.
set -euo pipefail
mkdir -p /tmp/archive/logs /tmp/mitm
cp /tmp/repo/proxy/ca/mitmproxy-ca.pem /tmp/repo/proxy/ca/mitmproxy-ca-cert.pem \
   /tmp/repo/proxy/ca/mitmproxy-dhparam.pem /tmp/mitm/
exec mitmdump -q -s /tmp/repo/proxy/addon.py --mode regular@8080 \
    --set confdir=/tmp/mitm --set connection_strategy=lazy \
    --set upstream_cert=false --set http2=true
