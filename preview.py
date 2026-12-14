"""Private, ephemeral Chromium renderer for inline code previews."""
import os, json, time, sys, tempfile, signal, html, select, threading, queue, pathlib, base64
from pathlib import Path
stop=threading.Event()
events=queue.Queue(maxsize=256)
def read_input():
    try:
        for line in sys.stdin:
            msg=json.loads(line)
            if msg.get("type")=="quit":break
            events.put(msg)
    finally:stop.set()
def output(**data):
    print(json.dumps(data,separators=(',',':')),flush=True)
def main():
    names=['Google Chrome','Chromium','Brave Browser','Microsoft Edge']
    candidates=[root/(name+'.app')/'Contents/MacOS'/name for root in (Path('/Applications'),Path.home()/'Applications') for name in names]
    browser=next((str(p) for p in candidates if os.access(p,os.X_OK)),None)
    if not browser: raise RuntimeError("Installa Chrome, Chromium, Brave o Edge in Applicazioni.")
    signal.signal(signal.SIGTERM,lambda *_:stop.set())
    init=json.loads(sys.stdin.readline())
    with tempfile.TemporaryDirectory(prefix='ColibriPreview-',ignore_cleanup_errors=True) as profile:
        args=[browser,'--headless=new','--remote-debugging-pipe','--user-data-dir='+profile,'--no-first-run','--disable-extensions','--disable-sync','--disable-background-networking','--disable-default-apps','--no-default-browser-check','--disable-component-update','--proxy-server=127.0.0.1:9','--proxy-bypass-list=<-loopback>','--disable-breakpad','--disable-features=MediaRouter','--mute-audio','--log-level=3','data:text,Colibri']
        import fcntl
        a,b=os.pipe(); c,d=os.pipe()
        x=fcntl.fcntl(a,fcntl.F_DUPFD_CLOEXEC,10);y=fcntl.fcntl(d,fcntl.F_DUPFD_CLOEXEC,10)
        pid=os.posix_spawn(browser,args,os.environ,file_actions=[(os.POSIX_SPAWN_DUP2,x,3),(os.POSIX_SPAWN_DUP2,y,4),(os.POSIX_SPAWN_OPEN,1,'/dev/null',os.O_WRONLY,0)])
        for fd in (x,y,a,d):os.close(fd)
        try:
            render(init,b,c)
        finally:
            os.close(b);os.close(c)
            for i in range(60):
                if os.waitpid(pid,os.WNOHANG)[0]:break
                if i==20:os.kill(pid,signal.SIGTERM)
                time.sleep(.05)
            else:
                os.kill(pid,signal.SIGKILL);os.waitpid(pid,0)
def render(init,b,c):
    serial=0; buf=bytearray(); session=None
    def send(method,params=None,attach=True,childID=None):
        nonlocal serial
        serial+=1
        body=dict(id=serial,method=method,params=params or {})
        if session and attach:body['sessionId']=childID or session
        raw=memoryview(json.dumps(body).encode()+b'\0')
        while raw:raw=raw[os.write(b,raw):]
        return serial
    def call(method,params=None):
        token=send(method,params)
        end=time.monotonic()+12
        while not stop.is_set():
            while 0 not in buf:
                if stop.is_set():raise InterruptedError
                if time.monotonic()>end:raise RuntimeError('Anteprima bloccata. Correggi il codice e riprova.')
                if not select.select([c],[],[],.2)[0]:continue
                data=os.read(c,65536)
                if not data:raise RuntimeError('Processo Chromium terminato.')
                buf.extend(data)
            n=buf.index(0); msg=json.loads(buf[:n]);del buf[:n+1]
            if msg.get('id')==token:
                if 'error' in msg:raise RuntimeError(msg['error']['message'])
                return msg.get('result',{})
            event=msg.get('method');p=msg.get('params',{})
            if event=='Target.attachedToTarget':
                send('Runtime.enable',childID=p['sessionId'])
                send('Runtime.runIfWaitingForDebugger',childID=p['sessionId'])
            if event=='Fetch.requestPaused':send('Fetch.failRequest',dict(requestId=p['requestId'],errorReason='BlockedByClient'))
            if event=='Runtime.exceptionThrown':output(console=p['exceptionDetails'].get('exception',{}).get('description','Errore JS')[:500])
            if event=='Runtime.consoleAPICalled':output(console=' '.join(str(v.get('value',v.get('description',''))) for v in p['args'])[:500])
        raise InterruptedError
    page=next(t for t in call('Target.getTargets')['targetInfos'] if t['type']=='page')
    session=call('Target.attachToTarget',dict(targetId=page['targetId'],flatten=True))['sessionId']
    call('Target.setAutoAttach',dict(autoAttach=True,waitForDebuggerOnStart=True,flatten=True))
    call('Page.enable');call('Runtime.enable')
    call('Fetch.enable',{'patterns':[{'urlPattern':'http://*'},{'urlPattern':'https://*'}]})
    call('Emulation.setDeviceMetricsOverride',dict(width=init['width'],height=init['height'],deviceScaleFactor=1,mobile=False))
    frame=call('Page.getFrameTree')['frameTree']['frame']['id']
    policy="default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; img-src data: blob:; media-src data: blob:; font-src data:; connect-src 'none'; form-action 'none'; base-uri 'none'; frame-src 'none'"
    child='<meta charset=utf-8><meta http-equiv="Content-Security-Policy" content="'+policy+'">'+init['html']
    document='<!doctype html><style>*{margin:0;border:0}iframe{display:block;width:100vw;height:100vh}</style><iframe sandbox="allow-scripts" srcdoc="'+html.escape(child,quote=True)+'"></iframe>'
    call('Page.setDocumentContent',{'frameId':frame,'html':document})
    threading.Thread(target=read_input,daemon=True).start()
    try:
        while not stop.is_set():
            t=time.monotonic()
            for _ in range(64):
                try:e=events.get_nowait()
                except queue.Empty:break
                kind=e.pop('type')
                if kind in ('dispatchMouseEvent','dispatchKeyEvent','insertText'):
                    send('Input.'+kind,e['params'])
            data=call('Page.captureScreenshot',dict(format='jpeg',quality=88,optimizeForSpeed=True))
            output(frame=data['data'])
            stop.wait(max(0,.075-(time.monotonic()-t)))
    except InterruptedError:pass
    finally:
        try:send('Browser.close',attach=False)
        except OSError:pass
if __name__=='__main__':
    try:main()
    except Exception as e:
        if not stop.is_set():output(error=str(e))
