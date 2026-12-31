# archived-websites

Measures the energy of archived homepages, the same sites in 2006, 2011, 2016,
2021 and 2026, with the Green Metrics Tool (GMT) on the GMT cluster. Each page
is an archived capture from the Wayback Machine of the Internet Archive. The
captures were downloaded once and saved as a data set. Every run replays that
copy in a real Firefox, driven by real X11 input (Parrot macros and its
`replay.py`), on the same machine and in the same browser as the live sites of
[1000-websites](https://github.com/green-coding-solutions/1000-websites).

## What a page measurement is

One page is six flow steps in a batch run. Two of them are measured.

| Step | | What happens |
| --- | --- | --- |
| `data` | hidden | `proxy/use-page.py` checks every resource of the page in the data set (status, length, sha256) and switches the replay to this page. |
| `begin` | hidden | The previous page is closed. The proxy is asked whether the data of this page is in place. A fresh copy of the template profile starts on about:blank. If Firefox does not stay up for 3 s at 1440x900 it is started again, up to three times. |
| `visit` | measured, 33 s | Alt+Home loads the archived page, then 30 s without input. |
| `shot` | hidden | Screenshot of the window. |
| `scroll` | measured, 7 s | 25 wheel ticks over 5 s, then idle to 7 s. |
| `sshot` | hidden | Screenshot after the scroll, and the counts of what the replay served. |

The visit and the scroll are the phases of the 1000-websites batches, with the
same lengths, browser, profile handling and window size. A page measured here
and a live page measured there on machine 15 can therefore be compared.

During both measured phases nothing leaves the machine. `proxy/addon.py` is a
mitmproxy addon that answers every request from the data set, for the current
page. Anything it does not have gets a 404. POST and other writes get an empty
204. Requests to Mozilla's own services get a 404, so the browser's housekeeping
stays out of the measurement. The Wayback Machine is never asked during a run.

Firefox is the one of the image `ribalba/parrot-browsers:v1` (155.0.1). App,
add-on and system add-on updates are off, by the policy `DisableAppUpdate` in
`browser/firefox-policies.sh` and by the prefs of the template profile.

## Where the pages come from

The pages were chosen and recorded on a separate machine (192.168.1.175), not
in this repository. That build, in short:

1. Sites in the order of the 1000-websites site rule (Tranco list JZW4Y,
   homepage in the Chrome UX Report, measurable, not adult, once each), first
   the 1000 of `sites_tranco_top1000.txt`, then the next 4000.
2. For every site the CDX API of the Wayback Machine gives up to three
   captures per year with status 200 and type text/html, closest to 1 December
   of 2006, 2011, 2016, 2021 and 2026 and at most 183 days away.
3. Each capture is loaded in Firefox through a recording proxy that fetches
   raw captures (`/web/<timestamp>id_/<url>`, without the archive's toolbar),
   and scrolled. What this load asked for is the page's manifest.
4. A site is dropped as soon as one of its captures uses Flash, which no
   browser runs any more. A capture is usable if its main document is archived,
   at least half of its style sheets are, its screenshot is not blank and its
   title is no error. A site is kept only with a usable capture in all five
   years.
5. The automatic checks miss pages whose main style sheet is missing, error
   frames and pages of a former owner of the domain. So every screenshot of the
   recording is looked at (`visual.csv` in the build, one label per page). `ok`,
   `splash` (a language or country selector, an intro page) and `popup` (a
   modal over the page) pass. `unstyled` and `broken` send the site back to
   step 3 with the next capture of that year. In the first review 70 of 86
   sites passed.

`tools/export.py` writes what this repository needs from that build, for the
sites whose five pages all passed the review.

- `pages.csv` has one row per page: page id, site position and host, the site's
  URL today, year, capture timestamp, the capture's URL, its review label, and
  the number and size of its resources.
- `manifests/<page>.txt.gz` lists the resources the recording asked for, as
  `<status> <bytes> <url>` separated by tabs.

## The data set

The archived content is not in this repository. `tools/make-dataset.py` copies
exactly the resources of the manifests out of the cache of the recording,
without asking the archive again, into one folder:

```
cache/<key>.json    status, kept headers, memento timestamp, url
cache/<key>.body    the body as the archive sent it, key = sha1("<page timestamp> <url>")
pages.csv           the pages of the data set
SHA256SUMS          sha256 of every file
VERSION             name and counts
```

The data set 2026-12-23 has the 350 pages of 70 sites, 19729 resources and
972 MB of bodies (1.1 GB on disk). The data set 2026-12-23b adds skelbiu.lt,
3bmeteo.com, kooora.com and digicert.com: 370 pages of 74 sites, 21178
resources and 1000 MB of bodies, with every resource of 2026-12-23 unchanged.
Batches 001 to 009 replay 2026-12-23, batch 010 replays 2026-12-23b.
`dataset.txt` lists every published data set with the sha256 of its
SHA256SUMS, newest first. New batches get the newest one. The `data` step
checks that the image holds one of the data sets `dataset.txt` lists, so every
batch runs from main, whichever data set its image holds. A newer data set
keeps every resource of the older ones unchanged, so the manifests fit all of
them, and a page that only a newer data set has fails in an older image.

`tools/build-data-image.sh <data set folder>` builds the proxy image with the
data set inside (`data-image/Dockerfile`: the pinned mitmproxy image plus the
folder at `/archive-data`). The tag is the name of the data set,
`ribalba/archived-websites-data:2026-12-23`, 1.2 GB, public on Docker Hub, and
the batches name it.
A new data set gets a new tag, so a batch file always replays the data it was
made for. The proxy code still comes from the repository.

Before every page the `data` step checks the page's files against SHA256SUMS
and SHA256SUMS against `dataset.txt`. A page whose data differs fails, so every
run replays the same bytes.

Machine 15 runs GMT with `full_docker_prune`, which removes all images before a
run, so GMT pulls the image again for every run (about 15 s for 1.2 GB, judged
from the 26 s the 1.8 GB Parrot image takes there). That is outside the measured
phases and puts no load on the Wayback Machine.

## Batch runs

```bash
# batches for the pages of pages.csv that are in no batch yet, 8 sites (40 pages) each
tools/batch.py generate

# write every batch of batches/index.csv again after the scripts changed
tools/batch.py rewrite

# commit and push them, then submit to machine 15
tools/batch.py submit batches/archive-001.yml --screenshot-url https://host/upload
```

A batch holds all five years of each of its sites, in a random order. The
order is seeded by the batch number, so a batch file is the same every time it
is generated. `batches/index.csv` says which page is in which batch, and
`generate` never moves a page that is already in a batch.

A page never fails the run. Every step exits 0 and reports in GMT notes. Each
page ends with exactly one note

```
archive-page <page> RESULT ok <url>
archive-page <page> RESULT failed:<stage> <url> <reason>
```

and only pages with `ok` have measured phases worth reading. A failed page
still idles through both measured phases, so that the timing of the pages after
it stays the same. The other notes of a page are

```
archive-page <page> DATA ok 118/118 2.41 MB set 2026-12-23 sums 4b2ebc700a33
archive-page <page> START <url>
archive-page <page> SHOT visit sd=0.31 title=<window title>
archive-page <page> SHOT scroll sd=0.29 changed=0.71 title=<window title>
archive-page <page> REPLAY requests=131 cached=118 missing=9 blocked=2 writes=2 MB=2.40
```

`sd` is the standard deviation of the screenshot in grey, 0 to 1. Below about
0.02 the window is one flat colour and nothing rendered. `changed` is the share
of pixels below the toolbar that differ between the two screenshots. Near 0 the
scrolling moved nothing, for example on a page no higher than the window. The
screenshots also go to the screenshot server of 1000-websites (driver `parrot`, variants
`archive-<year>` and `archive-<year>-scroll`), filed under the site, so that the
five years of a site sit next to each other and next to its live screenshots.

## Pages in the Firefox of their time

The `archive-*` batches show every page in Firefox 155. The `era-*` batches
measure the pages of 2011, 2016 and 2021 in Firefox 8.0.1, 50.0.2 and 94.0.2,
the releases that were current when the pages were captured. Later era batches
(`era-ff8-4` to `-11`, `era-ff50-3` to `-10`, `era-ff94-3` to `-10`) measure the
pages of the four other years in each of these releases, so that every page has
been shown by all four versions.

```bash
tools/era-batch.py       # writes batches/era-*.yml and batches/era-index.csv
```

`browser/old-firefox.sh` replaces the image's Firefox in a setup command. It
downloads the release from Mozilla's archive, checks its sha256 and writes a
profile with the preferences of `make-template-profile.sh`. The container, the
Parrot macros, the phases and the replayed bytes stay the same. Firefox 8 only
speaks TLS 1.0, so its batches start the proxy with `proxy/start-old-tls.sh`.
The proxy sends a file saved in brotli or zstd as gzip to a browser that does
not accept these.

Every era batch has one visit to about:blank (page `blank`), which shows what
the browser and Parrot cost without a page. `era-ff155-1` measures 15 of the
pages in Firefox 155 again, to check that the machine still gives the numbers
of the `archive-*` batches. `era-ff155-2` has ten visits to about:blank and no
page. The screenshots have the variants
`archive-<year>-ff<version>`.

An old Firefox asks for slightly other files than the recording Firefox, for
example other font formats. The REPLAY note counts them as missing. There is no
GPU in the container, so all versions draw in software.

## Pages without images or without scripts

The `without-*` batches show the pages of 2026 in Firefox 155 again, once
without images and once without JavaScript. Compared with the complete pages in
the `archive-*` batches they show how much of a visit each part causes.

```bash
tools/without-batch.py   # writes batches/without-*.yml and batches/without-index.csv
```

`ARCHIVE_WITHOUT=images` or `ARCHIVE_WITHOUT=scripts` makes
`browser/fresh-profile.sh` switch the part off in the profile of the visit
(`permissions.default.image` or `javascript.enabled`). Without scripts a page
also misses everything its scripts would have loaded, images included, so the
two effects do not add up to the whole page. Videos and drawings
written into the HTML stay when images are off. In the trial five pages stayed
nearly empty without scripts (0019, 0525, 0544, 0639, 1000). 0373 redirects to a
page that is not in the data set and fails, and 0085 stays on bbc.co.uk instead
of going on to bbc.com. The screenshots have the variants
`archive-2026-noimages` and `archive-2026-noscripts`.

## Trying a batch without GMT

`tools/podman-run.py` runs a batch file the way GMT would, with podman, on a
machine without GMT. It writes the notes, the step times, the CPU time of each
container per step and the screenshots. It measures no energy.

```bash
tools/batch.py generate --name trial --limit 2 --sites-per-batch 2 --out /tmp/trial
tools/podman-run.py /tmp/trial/trial-001.yml /tmp/trial/out
```

The data image has to be on that machine, for example with
`docker save ribalba/archived-websites-data:2026-12-23 | ssh <host> podman load`.

## The proxy's CA

`proxy/ca` holds a CA generated once for this repository. The proxy signs a
certificate for every archived host with it, and the template profile trusts
it. Its private key is public on purpose. Never trust this CA in a browser you
use.

## Limits

- An archived page is what the archive kept. Ads, trackers and much of what a
  page loaded from other hosts are often missing, so an archived page does less
  work than the live page did in its day.
- Sites that used Flash in any year are left out. The pages that remain are
  therefore not a random sample of the web of 2006 and 2011.
- Machine 15 has no GPU. Firefox draws on the CPU, as it does for the live
  sites of 1000-websites.

## License

AGPL-3.0, see `LICENSE`.
