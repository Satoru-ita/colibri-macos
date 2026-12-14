"""Adapter for the 2.4.0 agent plans. Invoked from a local PTY on user request."""
import os, sys, json, urllib.request, shutil
from pathlib import Path
sys.path.insert(0,str(Path(__file__).parent/"engine"/"ui"))
import agents
name=sys.argv[1]
if name not in agents.WIRED: raise SystemExit("Agente sconosciuto")
program=sys.argv[2] if len(sys.argv)>2 else shutil.which(name)
if not program: raise SystemExit("Eseguibile non trovato nel PATH di Terminale: "+name)
api="http://127.0.0.1:18440"
with urllib.request.urlopen(api+"/health",timeout=5) as r:
    ctx=json.load(r).get("context_tokens") or 4096
root=Path.home()/"Library/Application Support/ColibriNative/agents"
env,args=agents._plan(name,"mac","local",ctx,"",api,"http://127.0.0.1:19230")
if name=="codex":
    args+=["-c",'model_reasoning_effort="minimal"']
elif name=="claude":
    args=["--bare","--model","local"]
    env.update(API_TIMEOUT_MS="900000",MAX_THINKING_TOKENS="0")
elif name=="pi":
    d=root/"pi"
    d.mkdir(parents=True,exist_ok=True)
    env={"PI_CODING_AGENT_DIR":str(d)}
    provider=agents._pi_provider(str(d/"models.json"),api+"/v1","local",ctx,"")
    args=["--provider",provider,"--model","local","--thinking","off"]
elif name=="openclaw":
    import hashlib
    root=root/"openclaw"/hashlib.sha256(os.getcwd().encode()).hexdigest()[:20]
    agents._openclaw_profile(str(root),api+"/v1","local",ctx,"")
    profile=root/".openclaw-colibri/openclaw.json"
    cfg=json.loads(profile.read_text())
    cfg["agents"]["defaults"]["workspace"]=os.getcwd()
    agents._write_json(str(profile),cfg)
    env={"DO_NOT_TRACK":"1","OPENCLAW_HOME":str(root),"OPENCLAW_CONFIG_PATH":str(root/".openclaw-colibri/openclaw.json")}
    args=["--profile","colibri","chat","--local"]
elif name=="hermes":
    env={"HERMES_HOME":agents._hermes_home(str(root),api+"/v1","local",ctx,"")}
    args=[]
os.execve(program,[program]+args,{**os.environ,**env})
