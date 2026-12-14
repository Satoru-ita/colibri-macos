import Foundation
import SwiftMath
import SwiftUI
@MainActor func smoke(_ path:String) async {
    let formula = MTMathUILabel()
    formula.latex = #"\frac{1}{2}+\sqrt{x^2}"#
    let size = formula.sizeThatFits(CGSize(width:400,height:200))
    let parsed = Fragment.parse("Test $x$ e $$y$$\n```html\n<p>Ciao</p>\n```")
    let html = HTMLPreview.render("<html><body><h1>Ciao</h1><p>Prova</p><script>hidden</script></body></html>")
    let rendered = String(html.characters)
    print("Rendering",size,parsed.map{$0.kind},rendered)
    guard size.width>0, size.height>0,formula.error == nil, parsed.filter({$0.kind=="math"}).count == 2,parsed.last?.kind=="html",rendered.contains("Ciao"),!rendered.contains("hidden") else {exit(2)}
    var prefs = Settings()
    prefs.model = path
    prefs.metal = !CommandLine.arguments.contains("--cpu")
    prefs.limit = 64
    prefs.thinking = false
    print("Hardware",Hardware.current.cpu,Hardware.current.ram,"GiB","Auto",prefs.automatic,"threads",prefs.threads,"cache",prefs.expertMB,"batch",prefs.promptRows,prefs.flags)
    let r = Runner()
    r.run(["web","--no-browser","--port","18440","--ui-port","19230","--model-id","local"]+prefs.flags,prefs)
    var ok = false
    for _ in 0..<(prefs.automatic ? 3000 : 90) {
        try? await Task.sleep(for:.seconds(1))
        if !r.busy {break}
        if await healthy() {
            do {
                let (_,response) = try await URLSession.shared.data(from:URL(string:api+"/health")!)
                if prefs.automatic {
                    let h = try await request("/health")
                    guard let slots = h["kv_slots"] as? Int, (1...prefs.activeSlots).contains(slots), let context = h["context_tokens"] as? Int, context >= prefs.window else {print("Profilo inatteso");break}
                }
                print("Gateway", (response as? HTTPURLResponse)?.statusCode ?? 0)
                print("Comandi",schema.count,"parametri",schema.values.flatMap{$0}.count)
                for path in ["/health","/agents","/models/jobs","/web/status","/profile","/experts","/v1/models"] {
                    do {let info = try await request(path); print(path,info.keys.sorted())}
                    catch {print(path,error.localizedDescription)}
                }
                let doc = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString+".txt")
                try "prova estrazione".write(to:doc,atomically:true,encoding:.utf8)
                defer {try? fm.removeItem(at:doc)}
                let extracted = try await request("/doc/extract",file:doc)
                print("Documento",extracted["text"] ?? "errore")
                var last = Message(role:"assistant",content:"")
                try await stream([Message(role:"user",content:"Reply with just the word Ciao. /no_think")],prefs){last = $0}
                print(last.content,last.stats)
                var decisionOK = r.metalGraph
                if !r.metalGraph {do {
                    let result = try await request("/v1/systemone",["model":"local","state":"Il cielo è blu.","questions":["q":["type":"choice","instructions":"Il cielo è blu?","criteria":["Si":NSNull(),"No":NSNull()]]]])
                    decisionOK = result["answers"] != nil
                    print("System One",result.keys.sorted())
                } catch {print("System One",error.localizedDescription)}}
                ok = decisionOK && !last.content.isEmpty && last.stats.contains("token/s")
                if CommandLine.arguments.contains("--integration") {let checks = await integratedCheck(); ok = ok && checks}
            } catch {print(error)}
            break
        }
    }
    print(r.output.suffix(6000))
    r.stop()
    try? await Task.sleep(for:.seconds(1))
    exit(ok ? 0:1)
}

@MainActor func integratedCheck() async -> Bool {
    let dir = fm.temporaryDirectory.appendingPathComponent("ColibriTests-"+UUID().uuidString)
    do {try fm.createDirectory(at:dir,withIntermediateDirectories:true)}
    catch {return false}
    defer {try? fm.removeItem(at:dir)}
    let renderer = Renderer()
    defer {renderer.stop()}
    renderer.launch("<style>button{width:190px;height:80px;color:#007777}</style><button onclick=\"console.log('clicked')\">Test</button><script>console.log(getComputedStyle(document.querySelector('button')).color)</script>",width:600,height:320)
    for _ in 0..<90 {
        if renderer.image != nil && renderer.console.contains("rgb(0, 119, 119)") {break}
        if !renderer.issue.isEmpty {break}
        try? await Task.sleep(for:.milliseconds(150))
    }
    for kind in ["mousePressed","mouseReleased"] {
        renderer.input("dispatchMouseEvent",["type":kind,"x":35,"y":38,"button":"left","clickCount":1])
    }
    try? await Task.sleep(for:.seconds(1))
    let screen = renderer.image != nil && renderer.console.contains("clicked")
    print("HTML/CSS/JS",screen,renderer.issue,renderer.console)
    renderer.stop()
    let term = Session("Check",folder:dir.path,program:"/bin/sh",arguments:["-c","read word; printf 'OK-%s' \"$word\""])
    try? await Task.sleep(for:.milliseconds(350))
    term.terminal.send(txt:"swifttest\r")
    try? await Task.sleep(for:.seconds(1))
    let output = String(decoding:term.terminal.getBufferAsData(),as:UTF8.self)
    let valid = output.contains("OK-swifttest")
    print("PTY",valid,term.status)
    term.stop()
    let desk = Sessions()
    guard let file = desk.program else {print("Codex non installato");return false}
    let agent = Session("Codex",folder:dir.path,program:resources.appendingPathComponent("python/bin/python3").path,arguments:["-IB",resources.appendingPathComponent("agent_mac.py").path,"codex",file],extra:["CODEX_HOME":dir.path,"HOME":dir.path])
    defer {agent.stop()}
    try? await Task.sleep(for:.seconds(4))
    let content = String(decoding:agent.terminal.getBufferAsData(),as:UTF8.self).trimmingCharacters(in:.whitespacesAndNewlines)
    print("Codex PTY",agent.status,agent.terminal.process.running,content.prefix(320))
    let agentOK = agent.terminal.process.running && !content.isEmpty
    desk.tui([])
    defer {desk.stopAll()}
    try? await Task.sleep(for:.seconds(2))
    guard let tui = desk.current else {return false}
    let tuiText = String(decoding:tui.terminal.getBufferAsData(),as:UTF8.self).trimmingCharacters(in:.whitespacesAndNewlines)
    let tuiOK = tui.terminal.process.running && !tuiText.isEmpty
    print("Colibri TUI",tuiOK,tuiText.prefix(150))
    return valid && screen && agentOK && tuiOK
}
