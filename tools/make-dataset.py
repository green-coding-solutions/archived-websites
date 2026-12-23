#!/usr/bin/env python3
"""make-dataset.py <recording dir> <out dir> : the replay data set, made once.

Copies, for every page of pages.csv, exactly the resources its manifest lists
from the cache of the recording (the build on 192.168.1.175, see the README) into
<out dir>. It does not contact the Wayback Machine: the content was fetched once,
while the pages were recorded, and every measurement replays this copy. So all
runs see the same bytes, and the archive is not asked again.

    <out>/cache/<key>.json   status, kept headers, memento timestamp, url
    <out>/cache/<key>.body   the raw body, as the archive sent it
    <out>/pages.csv          the pages of the data set (a copy of pages.csv)
    <out>/SHA256SUMS         sha256 of every other file, as sha256sum writes it
    <out>/VERSION            name, date and counts of the data set

key = sha1("<page timestamp> <url>"), the format of proxy/addon.py. A page is
only taken when every resource of its manifest is in the cache with the status
and length the manifest gives. Otherwise the script names the page and writes
nothing.

tools/build-data-image.sh puts the folder into the proxy image
ribalba/archived-websites-data:<name>, at /archive-data.
"""
import csv
import gzip
import hashlib
import json
import os
import shutil
import sys
import time
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__.split('\n')[0])
    rec, out = Path(sys.argv[1]), Path(sys.argv[2])
    if out.exists() and any(out.iterdir()):
        sys.exit(f'{out} is not empty, a data set is made once into a new folder')
    pages = list(csv.DictReader(open(REPO / 'pages.csv')))
    plan, problems = {}, []
    for p in pages:
        with gzip.open(REPO / 'manifests' / f"{p['page']}.txt.gz", 'rt', encoding='utf-8') as f:
            rows = [l.rstrip('\n').split('\t', 2) for l in f if l.strip()]
        for st, n, url in rows:
            k = hashlib.sha1(f"{p['ts']} {url}".encode()).hexdigest()
            meta_path, body_path = rec / 'cache' / f'{k}.json', rec / 'cache' / f'{k}.body'
            if not meta_path.exists() or not body_path.exists():
                problems.append(f"{p['page']} not in the cache: {url[:120]}")
                continue
            meta = json.loads(meta_path.read_text())
            size = body_path.stat().st_size
            if meta.get('status') != int(st) or size != int(n):
                problems.append(f"{p['page']} status {meta.get('status')} length {size}, manifest {st} {n}: {url[:120]}")
                continue
            plan[k] = (meta_path, body_path)
    if problems:
        print('\n'.join(problems[:50]), file=sys.stderr)
        sys.exit(f'{len(problems)} resources do not match their manifest, nothing written')
    (out / 'cache').mkdir(parents=True, exist_ok=True)
    total = 0
    for k, (meta_path, body_path) in sorted(plan.items()):
        shutil.copyfile(meta_path, out / 'cache' / f'{k}.json')
        shutil.copyfile(body_path, out / 'cache' / f'{k}.body')
        total += body_path.stat().st_size
    shutil.copyfile(REPO / 'pages.csv', out / 'pages.csv')
    with open(out / 'SHA256SUMS', 'w') as f:
        for path in sorted([out / 'pages.csv'] + sorted((out / 'cache').iterdir())):
            f.write(f'{hashlib.sha256(path.read_bytes()).hexdigest()}  {path.relative_to(out)}\n')
    sums = hashlib.sha256((out / 'SHA256SUMS').read_bytes()).hexdigest()
    sites = len({p['pos'] for p in pages})
    (out / 'VERSION').write_text(
        f'archived-websites replay data {out.name}\n'
        f'made {time.strftime("%Y-%m-%d %H:%M %Z")} from the recording cache, without asking the archive\n'
        f'{len(pages)} pages of {sites} sites, {len(plan)} resources, {total / 1e6:.0f} MB of bodies\n'
        f'sha256 of SHA256SUMS {sums}\n')
    print((out / 'VERSION').read_text(), end='')


if __name__ == '__main__':
    main()
