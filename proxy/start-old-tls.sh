#!/usr/bin/env bash
# start.sh for Firefox 8, which only speaks TLS 1.0. mitmproxy refuses that by
# default, so the lower limit and OpenSSL's security level are lowered here.
set -euo pipefail
mkdir -p /tmp/archive/logs /tmp/mitm
cp /tmp/repo/proxy/ca/mitmproxy-ca.pem /tmp/repo/proxy/ca/mitmproxy-ca-cert.pem \
   /tmp/repo/proxy/ca/mitmproxy-dhparam.pem /tmp/mitm/
exec mitmdump -q -s /tmp/repo/proxy/addon.py --mode regular@8080 \
    --set confdir=/tmp/mitm --set connection_strategy=lazy \
    --set upstream_cert=false --set http2=true \
    --set tls_version_client_min=TLS1 --set ciphers_client=ALL:@SECLEVEL=0
