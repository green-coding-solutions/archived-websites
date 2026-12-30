#!/usr/bin/env python3
"""podman-run.py <batch.yml> <out dir> : run a batch file the way GMT would, on podman.

For trials off the cluster, on a machine without GMT (192.168.1.175). It starts
the services of the usage scenario with the repository mounted read-only at
/tmp/repo, runs the setup-commands, then every flow step in order, with the
shell options GMT uses, and writes to <out>:

    notes.txt    the GMT notes the steps printed (lines starting with a 16-digit µs stamp)
    steps.csv    step, hidden, seconds, CPU seconds of each container in that step
    log.txt      everything the steps printed
    shots/       the review screenshot after every shot and sshot step

It measures no energy. The CPU seconds come from each container's cgroup and
are only there to see that a page did work. Screenshots are taken from the
browser container instead of being uploaded (SCREENSHOT_URL=off).
"""
import csv
import os
import re
import shlex
import subprocess
import sys
import time
from pathlib import Path

import yaml

REPO = Path(__file__).resolve().parent.parent
GMT_SHELL_OPTIONS = ['-o', 'errexit', '-o', 'nounset', '-o', 'pipefail']
NOTE = re.compile(r'^\d{16} ')


def sh(*cmd, check=True):
    r = subprocess.run(cmd, capture_output=True, text=True, errors='replace')
    if check and r.returncode:
        sys.exit(f'{" ".join(cmd)} failed: {r.stderr.strip()[-500:]}')
    return r


def cpu(container):
    r = sh('podman', 'exec', container, 'cat', '/sys/fs/cgroup/cpu.stat', check=False)
    m = re.search(r'usage_usec (\d+)', r.stdout)
    return int(m[1]) / 1e6 if m else float('nan')


def exec_argv(container, cmd):
    if cmd.get('shell'):
        return ['podman', 'exec', container, cmd['shell'], *GMT_SHELL_OPTIONS, '-c', cmd['command']]
    return ['podman', 'exec', container, *shlex.split(cmd['command'], posix=False)]


def main():
    batch, out = Path(sys.argv[1]), Path(sys.argv[2])
    s = yaml.safe_load(batch.read_text())
    out.mkdir(parents=True, exist_ok=True)
    (out / 'shots').mkdir(exist_ok=True)
    tag = 'awtrial'
    net = f'{tag}-net'
    names = {svc: f'{tag}-{svc}' for svc in s['services']}
    for n in names.values():
        sh('podman', 'rm', '-f', n, check=False)
    sh('podman', 'network', 'rm', net, check=False)
    sh('podman', 'network', 'create', net)
    log = open(out / 'log.txt', 'w')
    notes = open(out / 'notes.txt', 'w')
    try:
        for svc, conf in s['services'].items():
            argv = ['podman', 'run', '-d', '--name', names[svc], '--network', net, '--network-alias', svc,
                    '--security-opt', 'label=disable', '-v', f'{REPO}:/tmp/repo:ro']
            for k, v in (conf.get('environment') or {}).items():
                v = str(v).replace('__GMT_VAR_SCREENSHOT_URL__', 'off')
                argv += ['-e', f'{k}={v}']
            argv += conf.get('docker-run-args', [])
            # Host folders of the cluster, such as the data set, are mapped to a
            # local folder with VOLUME_MAP=<cluster path>=<local path>[,...].
            remap = dict(m.split('=', 1) for m in os.environ.get('VOLUME_MAP', '').split(',') if '=' in m)
            for vol in conf.get('volumes', []):
                src, rest = vol.split(':', 1)
                argv += ['-v', f'{remap.get(src, src)}:{rest}']
            image = conf['image']
            if 'entrypoint' in conf:
                argv += ['--entrypoint', conf['entrypoint']]
            argv.append(image if '/' in image.split(':')[0] and image.count('/') > 1 else f'docker.io/{image}')
            if 'command' in conf:
                argv += shlex.split(conf['command'], posix=False)
            sh(*argv)
            hc = conf.get('healthcheck')
            if hc:
                test = hc['test'][1:] if hc['test'][0] == 'CMD' else ['sh', '-c', hc['test'][1]]
                for _ in range(60):
                    if sh('podman', 'exec', names[svc], *test, check=False).returncode == 0:
                        break
                    time.sleep(1)
                else:
                    sys.exit(f'{svc} never became healthy')
            for cmd in conf.get('setup-commands', []):
                t0 = time.time()
                r = subprocess.run(exec_argv(names[svc], cmd), capture_output=True, text=True, errors='replace')
                log.write(f'## setup {svc}: {cmd["command"]} ({time.time() - t0:.1f} s, exit {r.returncode})\n{r.stdout}{r.stderr}\n')
                log.flush()
                if r.returncode:
                    sys.exit(f'setup-command {cmd["command"]} failed: {r.stdout[-500:]} {r.stderr[-500:]}')
        steps_file = open(out / 'steps.csv', 'w', newline='')
        steps = csv.writer(steps_file)
        steps.writerow(['step', 'hidden', 'seconds'] + [f'cpu_{svc}' for svc in names])
        for step in s['flow']:
            c0 = {svc: cpu(n) for svc, n in names.items()}
            t0 = time.time()
            for cmd in step['commands']:
                r = subprocess.run(exec_argv(names[step['container']], cmd), capture_output=True, text=True, errors='replace')
                log.write(f'## {step["name"]} (exit {r.returncode})\n{r.stdout}{r.stderr}\n')
                for line in r.stdout.splitlines():
                    if NOTE.match(line) and cmd.get('read-notes-stdout'):
                        notes.write(f'{step["name"]}\t{line}\n')
                if r.returncode and not cmd.get('ignore-errors'):
                    sys.exit(f'{step["name"]} failed: {r.stderr[-500:]}')
            secs = time.time() - t0
            c1 = {svc: cpu(n) for svc, n in names.items()}
            steps.writerow([step['name'], step.get('hidden', False), f'{secs:.2f}'] +
                           [f'{c1[svc] - c0[svc]:.2f}' for svc in names])
            log.flush()
            notes.flush()
            steps_file.flush()
            if step['name'].endswith((' shot', ' sshot')):
                page, which = step['name'].rsplit(' ', 1)
                sh('podman', 'cp', f"{names['window-container']}:/tmp/review-screenshot.png",
                   str(out / 'shots' / f'{page}.{which}.png'), check=False)
            print(f'{time.strftime("%T")} {step["name"]} {secs:.1f} s', flush=True)
    finally:
        for n in names.values():
            sh('podman', 'rm', '-f', '-t', '2', n, check=False)
        sh('podman', 'network', 'rm', net, check=False)


if __name__ == '__main__':
    main()
