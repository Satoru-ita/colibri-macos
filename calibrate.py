"""Measure the local Qwen backend before replacing this process with the gateway."""
import hashlib
import json
import os
import platform
import re
import signal
import statistics
import subprocess
import sys
import tempfile
import time
from pathlib import Path

KEYS = ('OMP_NUM_THREADS', 'QWEN_EXPERT_CACHE_BYTES', 'QWEN36_PROMPT_ROWS')
engine = Path.cwd() / 'qwen36'
args = sys.argv[1:]
model = Path(args[args.index('--model') + 1])
base = tuple(int(os.environ[k]) for k in KEYS)
threads, cache, rows = base
cores = int(os.environ['COLIBRI_PCORES'])
profiles = list(dict.fromkeys([base, (max(1, cores // 2), max(256 << 20, cache // 2), 1024),
                               (cores, min(cache * 2, int(os.environ['COLIBRI_RAM_GIB']) * (1 << 26)), rows)]))
identity = [os.environ['COLIBRI_CHIP'], cores, os.environ['COLIBRI_RAM_GIB'], platform.release(),
            str(model.resolve()), model.stat().st_mtime_ns, hashlib.sha256(engine.read_bytes()).hexdigest(), profiles, 1]
key = hashlib.sha256(json.dumps(identity).encode()).hexdigest()
dest = Path(os.environ['COLI_SETUP_HOME']).parent / 'calibrazione' / (key + '.json')
child = None

def stop(signum, frame):
    if child is not None:
        child.kill()
    raise SystemExit(128 + signum)

signal.signal(signal.SIGTERM, stop)

def measure(profile, prompt):
    global child
    env = dict(os.environ, SNAP=str(model), TOK=str(model/'tokenizer.json'), Q36_MAXT='4096',
               N_NEW='16', COLI_TEMP='0', COLI_LOOKUP='0', QWEN36_MTP='0')
    env.update(zip(KEYS, map(str, profile)))
    start = time.monotonic()
    child = subprocess.Popen([engine, '16', '4', prompt], env=env, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
    try:
        log = child.communicate(timeout=180)[1].decode(errors='replace')
        if child.returncode or 'graph ready on' not in log or not re.search(r'Speed: [1-9\d.]+',log):
            raise ValueError('prova Metal incompleta')
        return time.monotonic()-start
    finally:
        if child.poll() is None:
            child.kill()
            child.wait()
        child = None

def calibrate():
    try:
        if os.environ.get("COLIBRI_NATIVE_TUNE") == "force":
            raise ValueError("Nuova misurazione richiesta")
        selected = tuple(json.loads(dest.read_text())['selected'])
        if selected in profiles:
            print('Calibrazione locale recuperata', flush=True)
            return selected
    except (OSError, ValueError, KeyError, TypeError):
        pass
    print('Calibrazione Qwen in corso sul Mac', flush=True)
    with tempfile.TemporaryDirectory() as folder:
        prompt = Path(folder)/'prompt.txt'
        prompt.write_text('Summarize these measurements.\n'+''.join(f'Sample {i} took {i%13} milliseconds.\n' for i in range(160)))
        measure(base,prompt)
        times={p:[] for p in profiles}
        for p in profiles+profiles[::-1]:
            times[p].append(measure(p,prompt))
            print('Prova',p,round(times[p][-1],2),'s',flush=True)
    selected=min(profiles,key=lambda p:statistics.median(times[p]))
    dest.parent.mkdir(parents=True,exist_ok=True)
    with tempfile.NamedTemporaryFile(mode='w',dir=dest.parent,delete=False) as f:
        json.dump(dict(selected=selected,trials=[dict(profile=p,seconds=t) for p,t in times.items()]),f)
    os.replace(f.name,dest)
    return selected

try:
    chosen=calibrate()
except (OSError, ValueError, subprocess.TimeoutExpired) as error:
    print('Uso del profilo hardware iniziale',error,flush=True)
    chosen=base
os.environ.update(zip(KEYS,map(str,chosen)))
print('Profilo applicato',dict(zip(KEYS,chosen)),flush=True)
if "--kv-slots" in args and int(args[args.index("--kv-slots")+1]) >= 2:
    from group_calibration import select
    try:
        slots, window, chunk = select(args, model, dest)
        args[args.index("--kv-slots")+1] = str(slots)
        args[args.index("--ctx")+1] = str(window)
        os.environ["COLIBRI_PREFILL_CHUNK"] = str(chunk)
        print("Profilo gruppo applicato",slots,window,chunk,flush=True)
    except (ValueError,OSError) as exc:
        print("Profilo gruppo iniziale",exc,flush=True)
os.environ.pop("COLIBRI_NATIVE_TUNE", None)
os.execv(sys.executable,[sys.executable,'-B','-u','coli',*args])
