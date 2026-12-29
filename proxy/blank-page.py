#!/usr/bin/env python3
"""blank-page.py : the use-page.py of the control visit.

The control visit goes to about:blank with the same macros and phases as every
page. What it costs is the browser's own work plus Parrot's.
"""
import json
import os
import time

D = '/tmp/archive'
os.makedirs(D, exist_ok=True)
with open(f'{D}/page.tmp', 'w') as f:
    json.dump(dict(page='blank', ts='0', data=dict(asked=0, ok=0, bytes=0, verdict='ok', reason='')), f)
os.replace(f'{D}/page.tmp', f'{D}/page.json')
print(f'{time.time_ns() // 1000} archive-page blank DATA ok 0/0 0.00 MB control', flush=True)
