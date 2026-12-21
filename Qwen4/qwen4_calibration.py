"""Measure three Metal wait policies on the same local Qwen4 GGUF and cache the trials."""
import itertools
import contextlib
import hashlib
import json
import math
import os
import re
import selectors
import statistics
import subprocess
import tempfile
import threading
import time
from pathlib import Path


POLICIES = {
    'standard': (0, 0),
    'balanced': (0, 3000),
    'keepalive': (200, 0),
}
TRIAL_ORDER = [mode for order in itertools.permutations(POLICIES) for mode in order]


PREFILL = {'serial': ('0', '0'), 'overlap': ('1', '0'), 'ahead': ('1', '1')}
PREFILL_ORDER = ('overlap', 'ahead', 'serial', 'serial', 'ahead', 'overlap')


def prefill_env(mode):
    pipe, ahead = PREFILL[mode]
    return dict(Q38_METAL_PIPE=pipe, Q38_METAL_AHEAD=ahead)


def policy_env(mode):
    keep, poll = POLICIES[mode]
    return dict(COLIBRI_Q4_KEEPALIVE=str(int(keep > 0)), Q38_METAL_POLL_US=str(poll),
                Q38_METAL_POLL_STEP_US='25')


@contextlib.contextmanager
def power_samples(meter):
    samples = []
    try:
        process = subprocess.Popen([meter, 'pipe', '-i', '500'], stdout=subprocess.PIPE,
                                   stderr=subprocess.DEVNULL, text=True)
    except OSError:
        yield samples
        return
    def collect():
        try:
            for line in process.stdout:
                packet = json.loads(line)
                watts = packet['cpu_power'] + packet['gpu_power']
                if math.isfinite(watts) and watts >= 0:
                    samples.append((time.monotonic(), watts))
        except (ValueError, KeyError, TypeError):
            return
    thread = threading.Thread(target=collect, daemon=True)
    thread.start()
    try:
        yield samples
    finally:
        process.terminate()
        try:
            process.wait(3)
        except subprocess.TimeoutExpired:
            process.kill()
            process.wait()
        thread.join()
        process.stdout.close()


def trial(engine, model, cap, env, prompt, mode, tokens):
    env = dict(env, SNAP=str(model), TOK=str(model/'tokenizer.json'), **policy_env(mode),
               N_NEW=str(tokens), TEMP='0', COLI_TEMP='0', SEED='1')
    for key in ('SERVE', 'NOSTREAM', 'OPENAI'):
        env.pop(key, None)
    first = last = None
    digest = hashlib.sha256()
    with tempfile.TemporaryFile() as logs, power_samples(engine.with_name('macmon')) as samples:
        proc = subprocess.Popen([engine, str(cap), '8', prompt], env=env, stdout=subprocess.PIPE, stderr=logs)
        try:
            with selectors.DefaultSelector() as selector:
                selector.register(proc.stdout, selectors.EVENT_READ)
                while True:
                    if not selector.select(180):
                        raise RuntimeError('Qwen4 decode timed out')
                    piece = os.read(proc.stdout.fileno(), 8192)
                    if not piece:
                        break
                    now = time.monotonic()
                    first = now if first is None else first
                    last = now
                    digest.update(piece)
            proc.wait(timeout=10)
        finally:
            if proc.poll() is None:
                proc.kill()
                proc.wait()
            proc.stdout.close()
        logs.seek(0)
        log = logs.read()
    if (proc.returncode or not first or last == first or b'decode on the GPU:' not in log
            or f'for {tokens} tokens)'.encode() not in log
            or (mode == 'balanced' and b'polled waits, every 25 us for up to 3000 us' not in log)
            or (mode == 'keepalive' and b'keep-alive 200 ms ready' not in log) or b'keep-alive failed' in log):
        raise RuntimeError('incomplete Qwen4 Metal trial: '+log[-450:].decode(errors='replace'))
    span = last-first
    joules = covered = 0.0
    for (a, _), (b, watts) in zip(samples, samples[1:]):
        dt = max(0.0, min(b,last)-max(a,first))
        if b-a <= 1.5:
            joules += watts*dt
            covered += dt
    speed = (tokens-1)/span
    energy = joules/covered/speed if covered >= .9*span and joules>0 else None
    match = re.search(rb'TTFT: ([0-9.]+) s', log)
    return dict(ttft=float(match[1]) if match else None, ahead_active=b'read-ahead: a layer' in log,
                mode=mode, tokens=tokens, tok_s=speed, joules_token=energy,
                power_coverage=covered/span, output=digest.hexdigest())


def select(engine, model, cap, env, force=False):
    engine, model = Path(engine), Path(model)
    root = Path(env['COLIBRI_NATIVE_PROFILE_DIR'])
    spec = json.loads((model/'gguf.json').read_text())
    shard = Path(spec['gguf'])
    if not shard.is_absolute():
        shard = model/shard
    pattern = re.sub(r'-\d{5}-of-(\d{5})\.gguf$', r'-?????-of-\1.gguf', shard.name)
    files = [engine, model/'config.json', model/'gguf.json', *sorted(shard.parent.glob(pattern))]
    stamp = [(str(p.resolve()),p.stat().st_size,p.stat().st_mtime_ns) for p in files]
    key = hashlib.sha256(json.dumps([3,stamp,cap,env.get('OMP_NUM_THREADS'),env.get('Q38_MTP')]).encode()).hexdigest()[:24]
    dest = root/('qwen4-metal-'+key+'.json')
    policy = env.get('COLIBRI_Q4_PRIORITY', 'energy')
    rows = []
    prefill = []
    if not force:
        try:
            saved = json.loads(dest.read_text())
            prefill = saved['prefill']
            if ([r['prefill'] for r in prefill] != list(PREFILL_ORDER)
                    or len({r['output'] for r in prefill}) != 1
                    or not all(math.isfinite(r['ttft']) and r['ttft'] > 0 for r in prefill)):
                raise ValueError('invalid prefill profile')
            rows = saved['trials']
            if ([r['mode'] for r in rows] != TRIAL_ORDER or len({r['output'] for r in rows}) != 1
                    or not all(math.isfinite(r['tok_s']) and r['tok_s'] > 0 and
                               (r['joules_token'] is None or math.isfinite(r['joules_token']) and r['joules_token'] > 0) for r in rows)):
                rows = []
        except (OSError,ValueError,TypeError,KeyError):
            rows = []
    if not rows:
        with tempfile.TemporaryDirectory() as tmp:
            prompt = Path(tmp)/'prompt.txt'
            prompt.write_text('<|im_start|>user\nDescribe how rain forms and explain the water cycle in detail.<|im_end|>\n<|im_start|>assistant\n')
            long_prompt = Path(tmp)/'prefill.txt'
            long_prompt.write_text('The river carries water from the hills to the sea. ' * 128
                                   + '\nSummarize the passage in one sentence.')
            prefill = []
            for mode in PREFILL_ORDER:
                print('Misura prelettura Qwen4 ·', mode, flush=True)
                settings = {**env, **prefill_env(mode), 'COLI_TIMERS': '1'}
                row = trial(engine, model, cap, settings, long_prompt, 'standard', 8)
                if not row['ttft'] or row['ttft'] <= 0:
                    raise RuntimeError('TTFT non disponibile')
                prefill.append(dict(row, prefill=mode))
            if len({r['output'] for r in prefill}) != 1:
                raise RuntimeError('il testo generato varia fra le modalità di prelettura')
            for mode in TRIAL_ORDER:
                print('Misura Qwen4 Metal · modalità',mode,flush=True)
                rows.append(trial(engine, model, cap, env, prompt, mode, 160))
        if len({r['output'] for r in rows}) != 1:
            raise RuntimeError('il testo generato varia fra le prove')
        root.mkdir(parents=True,exist_ok=True)
        with tempfile.NamedTemporaryFile(mode='w',dir=root,delete=False) as f:
            json.dump(dict(model=str(model),cap=cap,trials=rows,prefill=prefill),f)
        os.replace(f.name,dest)
    else:
        print('Profilo Qwen4 Metal recuperato',flush=True)
    def score(mode, field):
        return statistics.median(r[field] for r in rows if r['mode']==mode)
    measured = all(r['joules_token'] is not None for r in rows)
    if policy == 'balanced':
        selected = 'balanced'
    elif policy == 'speed':
        selected = max(POLICIES, key=lambda mode: score(mode, 'tok_s'))
    elif measured:
        selected = min(POLICIES, key=lambda mode: score(mode, 'joules_token'))
    else:
        selected = 'standard'
    print(f"Qwen4 Metal · modalità applicata {selected} · {policy}", flush=True)
    candidates = [m for m in PREFILL if m != 'ahead' or all(
        r['ahead_active'] for r in prefill if r['prefill'] == 'ahead')]
    def latency(mode):
        return statistics.median(r['ttft'] for r in prefill if r['prefill'] == mode)
    read_mode = min(candidates, key=latency)
    print(f'Qwen4 Metal · prefill {read_mode} · TTFT {latency(read_mode):.2f} s', flush=True)
    return {**policy_env(selected), **prefill_env(read_mode)}
