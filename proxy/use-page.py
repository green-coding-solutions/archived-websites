#!/usr/bin/env python3
"""use-page.py <page> <timestamp> : switch the replay proxy to one page of the data set.

Runs in the proxy container, in the hidden step before each visit. The data set
(tools/make-dataset.py) is part of the proxy image, at /archive-data. Nothing
is fetched: the archived content was saved once, and every run replays that copy.

The script checks every resource of the page's manifest against the data set:
it must be there with the status and length of the manifest, and its files must
have the sha256 that SHA256SUMS of the data set gives. dataset.txt of the
repository lists every published data set, newest first, each with the sha256
of its SHA256SUMS. The image's data set must be one of them, so that a run
cannot replay a data set that does not belong to the repository. A newer data
set keeps every resource of the older ones unchanged, so the manifests of the
repository fit every data set listed. A page that only a newer data set has
fails in the image of an older one, because its resources are missing there.
So every batch runs from the newest commit, whichever data set its image
holds. Then it writes
/tmp/archive/page.json, which switches proxy/addon.py to this page, and prints

    archive-page <page> DATA ok 118/118 2.41 MB set 2026-12-23 sums 4b2ebc700a33
    archive-page <page> DATA failed:<reason> 117/118 ...

as a GMT note. browser/visit.sh fails the visit of a page whose verdict is not
ok. The script always exits 0, so that the run goes on with the next page.
"""
import gzip
import hashlib
import json
import os
import re
import sys
import time

DATA = '/archive-data'
D = '/tmp/archive'
REPO = '/tmp/repo'


def note(text):
    print(f'{time.time_ns() // 1000} {text}', flush=True)


def sha256(path):
    with open(path, 'rb') as f:
        return hashlib.sha256(f.read()).hexdigest()


def check(page, ts):
    sums = {}
    with open(f'{DATA}/SHA256SUMS') as f:
        for line in f:
            h, name = line.rstrip('\n').split('  ', 1)
            sums[name] = h
    with gzip.open(f'{REPO}/manifests/{page}.txt.gz', 'rt', encoding='utf-8') as f:
        rows = [l.rstrip('\n').split('\t', 2) for l in f if l.strip()]
    ok, nbytes, bad = 0, 0, []
    for st, n, url in rows:
        k = hashlib.sha1(f'{ts} {url}'.encode()).hexdigest()
        meta_name, body_name = f'cache/{k}.json', f'cache/{k}.body'
        try:
            with open(f'{DATA}/{meta_name}') as f:
                meta = json.load(f)
            size = os.path.getsize(f'{DATA}/{body_name}')
            same = (meta.get('status') == int(st) and size == int(n)
                    and sums.get(meta_name) == sha256(f'{DATA}/{meta_name}')
                    and sums.get(body_name) == sha256(f'{DATA}/{body_name}'))
        except (OSError, ValueError):
            same = False
        if same:
            ok += 1
            nbytes += size
        else:
            bad.append(url)
    return len(rows), ok, nbytes, bad


def main():
    if len(sys.argv) != 3 or not re.fullmatch(r'\d{14}', sys.argv[2]):
        sys.exit('usage: use-page.py <page> <14-digit timestamp>')
    page, ts = sys.argv[1:]
    os.makedirs(D, exist_ok=True)
    try:
        name = open(f'{DATA}/VERSION').readline().split()[-1]
        full = sha256(f'{DATA}/SHA256SUMS')
        set_sums = full[:12]
        with open(f'{REPO}/dataset.txt') as f:
            published = [tuple(l.split()[:2]) for l in f if l.strip()]
        asked, ok, nbytes, bad = check(page, ts)
        if (name, full) not in published:
            verdict, reason = 'failed', f'data set {name} {set_sums} is not in dataset.txt'
        elif bad:
            verdict, reason = 'failed', f'{len(bad)} resources missing or changed'
        else:
            verdict, reason = 'ok', ''
    except OSError as e:
        name, set_sums, asked, ok, nbytes = '?', '?', 0, 0, 0
        verdict, reason = 'failed', f'no data set or manifest ({e.__class__.__name__})'
    data = dict(asked=asked, ok=ok, bytes=nbytes, set=name, sums=set_sums, verdict=verdict, reason=reason)
    with open(f'{D}/page.tmp', 'w') as f:
        json.dump(dict(page=page, ts=ts, data=data), f)
    os.replace(f'{D}/page.tmp', f'{D}/page.json')
    note(f'archive-page {page} DATA {verdict}{":" + reason.replace(" ", "-") if reason else ""} '
         f'{ok}/{asked} {nbytes / 1e6:.2f} MB set {name} sums {set_sums}')


if __name__ == '__main__':
    main()
