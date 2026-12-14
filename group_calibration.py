"""Measure six concurrent long requests against a private local Qwen server."""
import concurrent.futures
import json
import os
import secrets
import signal
import socket
import statistics
import subprocess
import sys
import tempfile
import threading
import time
import urllib.request



def trial(model, slots, context, chunk=0):
    with socket.socket() as sock:
        sock.bind(('127.0.0.1', 0))
        port = sock.getsockname()[1]
    url = f'http://127.0.0.1:{port}'
    secret = secrets.token_hex(24)
    env = dict(os.environ, COLI_API_KEY=secret, COLI_KV_PREFIX='0', COLI_PREFIX_STORE='0',
               COLIBRI_PREFILL_CHUNK=str(chunk))
    command = [sys.executable, '-B', '-u', 'coli', 'serve', '--model', str(model),
               '--ctx', str(context), '--ngen', '64', '--kv-slots', str(slots),
               '--model-id', 'local', '--port', str(port), '--queue-timeout', '600']
    with tempfile.TemporaryFile() as logs:
        server = subprocess.Popen(command, env=env, stdout=logs, stderr=logs, start_new_session=True)
        def terminate(signum, frame):
            # Release sockets immediately so executor shutdown can join all six clients.
            try:
                os.killpg(server.pid, signal.SIGTERM)
            except ProcessLookupError:
                pass
            raise SystemExit(128 + signum)
        prior = signal.signal(signal.SIGTERM, terminate)
        def request(path, data=None, timeout=600):
            req = urllib.request.Request(url + path, data=data, headers={
                'Authorization':'Bearer ' + secret, 'Content-Type':'application/json'})
            with urllib.request.urlopen(req, timeout=timeout) as response:
                return json.load(response)
        try:
            for _ in range(240):
                if server.poll() is not None:
                    raise RuntimeError('avvio server fallito')
                try:
                    health = request('/health', timeout=1)
                    if health.get('kv_slots') == slots and health.get('context_tokens') == context:
                        break
                except OSError:
                    pass
                time.sleep(0.5)
            else:
                raise RuntimeError('timeout avvio gateway')
            if b'[qwen36-metal] graph ready on' not in os.pread(logs.fileno(), 200000, 0):
                raise RuntimeError('Metal non confermato')
            barrier = threading.Barrier(6)
            def run(i):
                prompt = ''.join(f'func count{i}_{j}() -> Int {{ return {j+i} }}\n' for j in range(600+i*45))
                data = json.dumps(dict(model='local',messages=[dict(role='user',content=prompt+
                    '\nList the last ten functions with their return values.')],temperature=0,max_tokens=48,
                    stream=True, stream_options={'include_usage': True})).encode()
                req = urllib.request.Request(url + '/v1/chat/completions', data=data, headers={
                    'Authorization':'Bearer ' + secret, 'Content-Type':'application/json'})
                barrier.wait(timeout=20)
                started = time.monotonic()
                first = None
                usage = None
                done = False
                with urllib.request.urlopen(req,timeout=600) as response:
                    for line in response:
                        if not line.startswith(b'data:'):
                            continue
                        payload = line[5:].strip()
                        if payload == b'[DONE]':
                            done = True
                            break
                        event = json.loads(payload)
                        if event.get('usage'):
                            usage = event['usage']
                        for choice in event.get('choices', []):
                            delta = choice.get('delta', {})
                            if first is None and (delta.get('content') or delta.get('reasoning_content')):
                                first = time.monotonic()
                ended = time.monotonic()
                if not done or first is None or not usage or usage['prompt_tokens'] < 5000 or usage['completion_tokens'] < 1:
                    raise RuntimeError('risposta streaming incompleta')
                return dict(started=started,first=first,ended=ended,ttft=first-started,usage=usage)
            with concurrent.futures.ThreadPoolExecutor(6) as pool:
                rows = list(pool.map(run,range(6)))
            start = min(row['started'] for row in rows)
            return dict(slots=slots,context=context,chunk=chunk,
                        seconds=max(row['ended'] for row in rows)-start,
                        first_token=min(row['first'] for row in rows)-start,
                        first_response=min(row['ended'] for row in rows)-start,
                        median_ttft=statistics.median(row['ttft'] for row in rows),
                        ttfts=[row['ttft'] for row in rows],usage=[row['usage'] for row in rows])
        finally:
            try:
                os.killpg(server.pid,signal.SIGTERM)
                server.wait(timeout=5)
            except subprocess.TimeoutExpired:
                os.killpg(server.pid,signal.SIGKILL)
                server.wait()
            except ProcessLookupError:
                pass
            finally:
                signal.signal(signal.SIGTERM,prior)


def select(args, model, cache):
    slots = int(args[args.index('--kv-slots')+1])
    window = int(args[args.index('--ctx')+1])
    candidates = list(dict.fromkeys([(slots,window), (max(2,slots//2),window),
                                     (max(2,slots//2),min(65536,window+8192))]))
    chunks = (0, 512, 2048)
    dest = cache.with_suffix('.group-v2.json')
    try:
        if os.environ.get("COLIBRI_NATIVE_TUNE") == "force":
            raise ValueError("Nuova misurazione richiesta")
        record = json.loads(dest.read_text())
        selected = tuple(record['selected'])
        if len(selected) == 3 and selected[:2] in candidates and selected[2] in chunks:
            print('Profilo gruppo recuperato', selected, flush=True)
            return selected
    except (OSError,ValueError,TypeError,KeyError):
        pass
    results = []
    def measure(n,ctx,chunk):
        print('Calibrazione sei richieste con contesto lungo', n,ctx,chunk,flush=True)
        try:
            result = trial(model,n,ctx,chunk)
            results.append(result)
            print('Tempo gruppo',round(result['seconds'],2),'primo token',
                  round(result['first_token'],2),'prima risposta',round(result['first_response'],2),flush=True)
        except (RuntimeError,OSError,ValueError,KeyError) as error:
            print('Prova esclusa',error,flush=True)
    for n,ctx in candidates:
        measure(n,ctx,0)
    if not results:
        raise ValueError('Nessun profilo gruppo verificato')
    baseline = min(results,key=lambda r:r['seconds'])
    for chunk in chunks[1:]:
        measure(baseline['slots'],baseline['context'],chunk)
    # Keep six-request throughput within 10% of the fastest measured profile.
    limit = min(row['seconds'] for row in results) * 1.10
    best = min((row for row in results if row['seconds'] <= limit),
               key=lambda row:(row['first_token'],row['first_response'],row['median_ttft']))
    selected = best['slots'],best['context'],best['chunk']
    dest.parent.mkdir(parents=True,exist_ok=True)
    with tempfile.NamedTemporaryFile(mode='w',dir=dest.parent,delete=False) as f:
        json.dump(dict(selected=selected,trials=results),f)
    os.replace(f.name,dest)
    return selected
