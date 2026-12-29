"""Measure served Qwen4 expert-cache capacity under macOS memory pressure."""
import hashlib
import json
import os
from pathlib import Path
import re
import secrets
import socket
import subprocess
import sys
import tempfile
import time
import urllib.request


def swapouts():
    report = subprocess.check_output(['/usr/bin/vm_stat'], text=True, env={**os.environ, 'LC_ALL': 'C'})
    value = re.search(r'^Swapouts:\s*(\d+)\.', report, re.MULTILINE)
    if not value:
        raise RuntimeError('Contatore swap-out macOS non disponibile')
    return int(value[1])


def probe(model, cap, env, prompt, context):
    with socket.socket() as sock:
        sock.bind(('127.0.0.1', 0))
        port = sock.getsockname()[1]
    url = f'http://127.0.0.1:{port}'
    key = secrets.token_hex(24)

    def request(path, body=None, timeout=1):
        data = None if body is None else json.dumps(body).encode()
        req = urllib.request.Request(url + path, data=data, headers={
            'Authorization': 'Bearer ' + key, 'Content-Type': 'application/json'})
        with urllib.request.urlopen(req, timeout=timeout) as response:
            return json.load(response)

    with tempfile.TemporaryDirectory() as tmp, tempfile.TemporaryFile() as logs:
        settings = dict(env, COLI_API_KEY=key, COLI_USAGE=tmp+'/usage', COLI_PREFIX_STORE='0',
                        COLI_KV_PREFIX='0', Q38_METAL_AHEAD='1')
        # Use the same serving adapter, model and K/V precision as the live gateway.
        cmd = [sys.executable, '-Bu', 'coli', 'serve', '--host', '127.0.0.1', '--port', str(port),
               '--ctx', str(context), '--model', str(model), '--model-id', 'local',
               '--cap', str(cap), '--ngen', '33']
        before = swapouts()
        server = subprocess.Popen(cmd, env=settings, stdout=logs, stderr=logs)
        try:
            deadline = time.monotonic() + 180
            while time.monotonic() < deadline:
                if server.poll() is not None:
                    raise RuntimeError('Gateway di calibrazione terminato durante l’avvio')
                try:
                    request('/health')
                    break
                except OSError:
                    time.sleep(.5)
            else:
                raise RuntimeError('Timeout del gateway di calibrazione')
            answer = request('/v1/completions', dict(model='local', prompt=prompt,
                             temperature=0, max_tokens=33), timeout=600)
            if not answer['choices'][0]['text'] or not answer['usage']['completion_tokens']:
                raise RuntimeError('Risposta di calibrazione vuota')
            delta = swapouts() - before
            if delta < 0:
                raise RuntimeError('Contatore swap-out azzerato')
            return delta
        finally:
            if server.poll() is None:
                server.terminate()
            try:
                server.wait(timeout=10)
            except subprocess.TimeoutExpired:
                server.kill()
                server.wait()


def select_capacity(model, engine, ceiling, context, env, force):
    model = Path(model)
    config = json.loads((model/'config.json').read_text())
    config = config.get('text_config', config)
    floor = int(config['num_experts_per_tok'])
    ceiling = min(max(floor, ceiling), int(config['num_experts']))
    spec = json.loads((model/'gguf.json').read_text())
    first = model/spec['gguf']
    pattern = re.sub(r'-\d{5}-of-(\d{5})\.gguf$', r'-?????-of-\1.gguf', first.name)
    files = [Path(engine), model/'config.json', model/'gguf.json', *sorted(first.parent.glob(pattern))]
    if spec.get('mmproj'):
        files.append(model/spec['mmproj'])
    fingerprint = [(str(p.resolve()), p.stat().st_size, p.stat().st_mtime_ns) for p in files]
    prompt = Path(__file__).with_name('prompt-2714-tokens.txt').read_text()
    if context < 2800:
        prompt = prompt[:max(1, context-64)]
    scope = [1, fingerprint, context, ceiling, env.get('Q38_KV'), env.get('Q38_MTP'),
             hashlib.sha256(prompt.encode()).hexdigest()]
    digest = hashlib.sha256(json.dumps(scope).encode()).hexdigest()[:24]
    root = Path(env['COLIBRI_NATIVE_PROFILE_DIR'])
    path = root/f'qwen4-cap-{digest}.json'
    if not force and path.exists():
        try:
            record = json.loads(path.read_text())
            n = record['cap']
            if type(n) is int and floor <= n <= ceiling and record['trials'][str(n)] == [0, 0]:
                print(f'Cache esperti Qwen4 recuperata · {n} slot/livello', flush=True)
                return n
        except (ValueError, KeyError, TypeError):
            pass
    trials = {}
    def passes(n):
        results = trials[n] = []
        for attempt in (1, 2):
            print(f'Prova cache Qwen4 · {n} slot/livello · {attempt}/2', flush=True)
            delta = probe(model, n, env, prompt, context)
            results.append(delta)
            print(f'Cache Qwen4 · {n} slot/livello · {delta} nuovi swap-out', flush=True)
            if delta:
                return False
        return True

    if passes(ceiling):
        best = ceiling
    else:
        if floor == ceiling or not passes(floor):
            raise RuntimeError('Nessuna capacità verificata senza nuovi swap-out. Liberare memoria e riprovare.')
        best, high = floor, ceiling
        while high - best > 1:
            mid = (best + high)//2
            if passes(mid):
                best = mid
            else:
                high = mid
    root.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(mode='w', dir=root, delete=False) as f:
        json.dump(dict(cap=best, trials=trials), f)
    os.replace(f.name, path)
    print(f'Cache esperti Qwen4 misurata · {best} slot/livello', flush=True)
    return best
