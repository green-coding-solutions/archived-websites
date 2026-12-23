#!/usr/bin/env python3
"""export.py <dataset> <out> : pages.csv and the manifests from the recorded dataset.

<dataset> is the folder the dataset was recorded in (build.py on 192.168.1.175,
see the README): decisions.jsonl, logs/<page>.<run>.jsonl, cache/. For every
accepted site it writes one row per year to <out>/pages.csv and, per page,
<out>/manifests/<page>.txt.gz with the resources the recordings asked for, in
the order they were first asked for:

    <status>\\t<body bytes>\\t<url>

Only resources that are in the recording cache with a status other than 404
are listed. A 404 needs no fetch: the replay answers 404 to anything it does
not have. The recordings are r1 and, once it exists, r2 (a second load that
catches what the first did not ask for).

Only sites whose five pages all passed the screenshot review are exported
(<dataset>/visual.csv, page,label,note). The labels ok, splash (a language or
country selector, an intro page) and popup (a modal over the page) pass, unstyled
and broken do not: the dataset then records the next capture of that year. With
--unreviewed, sites without a complete review are exported too.

Pages whose manifest did not change are not rewritten, so that re-running the
export after more sites were accepted only adds files.
"""
import csv
import gzip
import io
import json
import os
import sys

YEARS = ['2006', '2011', '2016', '2021', '2026']
PASS = {'ok', 'splash', 'popup'}


def manifest(ds, page):
    seen, rows = set(), []
    for run in ('r1', 'r2'):
        path = f'{ds}/logs/{page}.{run}.jsonl'
        if not os.path.exists(path):
            continue
        for line in open(path, encoding='utf-8'):
            try:
                x = json.loads(line)
            except ValueError:
                continue
            k = x.get('k')
            if not k or x.get('method') != 'GET':
                continue
            try:
                meta = json.load(open(f'{ds}/cache/{k}.json'))
                size = os.path.getsize(f'{ds}/cache/{k}.body')
            except (OSError, ValueError):
                continue
            # The log cuts URLs at 600 characters, the cache keeps them whole.
            url = meta.get('url')
            if not url or url in seen or meta['status'] in (404, 599):
                continue
            seen.add(url)
            rows.append((meta['status'], size, url))
    return rows


def main():
    args = [a for a in sys.argv[1:] if not a.startswith('--')]
    unreviewed = '--unreviewed' in sys.argv
    ds, out = args[:2]
    os.makedirs(f'{out}/manifests', exist_ok=True)
    review = {}
    if os.path.exists(f'{ds}/visual.csv'):
        review = {r['page']: r['label'] for r in csv.DictReader(open(f'{ds}/visual.csv'))}
    last = {}
    for line in open(f'{ds}/decisions.jsonl'):
        d = json.loads(line)
        last[d['pos']] = d
    pages, written, waiting = [], 0, 0
    for d in last.values():
        if d['status'] != 'accepted':
            continue
        labels = [review.get(d['pages'][y][0]) for y in YEARS]
        if any(l is not None and l not in PASS for l in labels):
            continue
        if None in labels and not unreviewed:
            waiting += 1
            continue
        for year in YEARS:
            page, orig, ts = d['pages'][year]
            rows = manifest(ds, page)
            text = ''.join(f'{st}\t{n}\t{url}\n' for st, n, url in rows)
            path = f'{out}/manifests/{page}.txt.gz'
            old = None
            if os.path.exists(path):
                with gzip.open(path, 'rt', encoding='utf-8') as f:
                    old = f.read()
            if old != text:
                buf = io.BytesIO()
                with gzip.GzipFile(fileobj=buf, mode='wb', mtime=0) as g:
                    g.write(text.encode('utf-8'))
                open(path, 'wb').write(buf.getvalue())
                written += 1
            pages.append(dict(page=page, pos=d['pos'], host=d['host'], site=d['url'], year=year,
                              ts=ts, url=orig, review=review.get(page, ''),
                              resources=len(rows), bytes=sum(n for _, n, _ in rows),
                              runs='+'.join(r for r in ('r1', 'r2') if os.path.exists(f'{ds}/logs/{page}.{r}.jsonl'))))
    with open(f'{out}/pages.csv', 'w', newline='') as f:
        w = csv.DictWriter(f, fieldnames=list(pages[0]))
        w.writeheader()
        w.writerows(pages)
    print(f'{len(pages)} pages of {len(pages) // 5} sites, {written} manifests written, '
          f'{waiting} accepted sites wait for the screenshot review', file=sys.stderr)


if __name__ == '__main__':
    main()
