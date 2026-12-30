"""mitmproxy addon: answers every request of the measured browser from the local
copy of ONE archived page, and never from the network.

The page is the one /tmp/archive/page.json names. proxy/use-page.py writes that
file in the hidden step before each visit, after it has checked the page's
resources in the data set. The data set (tools/make-dataset.py) is part of the
proxy image (data-image/, tag = name of the data set) at /archive-data. It was
saved once from the recording, so the archive is never asked during a run and
every run replays the same bytes.
Nothing leaves the machine: a request that is in the data set is answered from
it, every other request gets a 404.

    /archive-data/cache/<key>.json   status, kept headers, memento timestamp, url
    /archive-data/cache/<key>.body   the raw body, as the archive sent it (gzip stays gzip)
    key = sha1("<page timestamp> <url>")

The cache format and the answers are those of the recording proxy that built
the dataset (on 192.168.1.175, see the README), so a page is replayed here the
way it was judged usable there:

  - POST and other writes get an empty 204, they cannot be archived
  - OPTIONS gets a 204 with permissive CORS headers, and every answer carries
    them, since the archived bodies come from one origin now
  - a body in brotli or zstd is sent as gzip to a browser that does not accept
    the first two, as the server itself would have done. Firefox 8 knows
    neither and Firefox 50 and 94 do not know zstd
  - requests to Mozilla's own services (telemetry, Remote Settings, updates)
    get a 404, so that the browser's housekeeping cannot reach the network

http://archive-status.invalid/ is answered by the addon itself: page.json plus
what the replay of the current page served so far. browser/visit.sh asks it
through the proxy, to check that the data of the right page is in place before
a visit and to report the replay counts after it.
"""
import hashlib
import json
import os
import re
import time

from mitmproxy import http
from mitmproxy.net import encoding

D = '/tmp/archive'
DATA = '/archive-data'
STATUS_HOST = 'archive-status.invalid'
MOZILLA = re.compile(r'(^|\.)(mozilla\.(com|org|net)|firefox\.com|mozaws\.net)$')


def key(url, ts):
    return hashlib.sha1(f'{ts} {url}'.encode()).hexdigest()


def load(k):
    try:
        with open(f'{DATA}/cache/{k}.json') as f:
            meta = json.load(f)
        with open(f'{DATA}/cache/{k}.body', 'rb') as f:
            return meta, f.read()
    except FileNotFoundError:
        return None


def acceptable(meta, body, accept):
    """The headers and body in an encoding the browser asked for."""
    enc = next((v.strip().lower() for k, v in meta['headers'] if k.lower() == 'content-encoding'), '')
    if enc not in ('br', 'zstd') or not body or enc in re.split(r'[,;\s]+', accept.lower()):
        return meta, body
    headers = [(k, 'gzip' if k.lower() == 'content-encoding' else v) for k, v in meta['headers']]
    return dict(meta, headers=headers), encoding.encode(encoding.decode(body, enc), 'gzip')


class Replay:
    def __init__(self):
        self.page, self.mtime, self.stats = None, None, {}
        os.makedirs(f'{D}/logs', exist_ok=True)

    def current(self):
        try:
            mtime = os.stat(f'{D}/page.json').st_mtime_ns
        except FileNotFoundError:
            return None
        if mtime != self.mtime:
            with open(f'{D}/page.json') as f:
                self.page = json.load(f)
            self.mtime = mtime
        return self.page

    def request(self, flow):
        r = flow.request
        if r.pretty_host == STATUS_HOST:
            p = self.current() or {}
            body = json.dumps(dict(p, replay=self.stats.get(p.get('page'), {})))
            flow.response = http.Response.make(200, body.encode(), {'content-type': 'application/json'})
            return
        p = self.current()
        if p is None:
            flow.response = http.Response.make(503, b'no page selected yet')
            return
        url = r.pretty_url.split('#')[0]
        t0 = time.time()
        origin = r.headers.get('origin')
        cors = {'access-control-allow-origin': origin or '*',
                'access-control-allow-credentials': 'true',
                'access-control-allow-headers': r.headers.get('access-control-request-headers', '*'),
                'access-control-allow-methods': 'GET, POST, OPTIONS, HEAD',
                'timing-allow-origin': '*'}
        st = self.stats.setdefault(p['page'], dict(requests=0, cached=0, missing=0, blocked=0, writes=0, bytes=0))
        st['requests'] += 1
        if r.method == 'OPTIONS':
            flow.response = http.Response.make(204, b'', cors)
            return
        if MOZILLA.search(r.pretty_host):
            st['blocked'] += 1
            flow.response = http.Response.make(404)
            return
        if r.method not in ('GET', 'HEAD'):
            st['writes'] += 1
            meta, body, src = dict(status=204, headers=[]), b'', 'write'
        else:
            x = load(key(url, p['ts']))
            if x is None:
                st['missing'] += 1
                meta, body, src = dict(status=404, headers=[]), b'', 'missing'
            else:
                st['cached'] += 1
                (meta, body), src = acceptable(*x, r.headers.get('accept-encoding', '')), 'cache'
        headers = {**dict((k, v) for k, v in meta['headers']), **cors}
        flow.response = http.Response.make(meta['status'], b'', headers)
        if r.method != 'HEAD':
            # The raw body: Response.make must not touch the encoding.
            flow.response.raw_content = body
            flow.response.headers['content-length'] = str(len(body))
            st['bytes'] += len(body)
        with open(f"{D}/logs/{p['page']}.jsonl", 'a') as f:
            f.write(json.dumps(dict(t=round(t0, 2), url=url[:600], method=r.method,
                                    dest=r.headers.get('sec-fetch-dest', ''), status=meta['status'],
                                    src=src, bytes=len(body))) + '\n')


addons = [Replay()]
