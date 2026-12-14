import SwiftUI
import SwiftTerm

@MainActor final class Session:ObservableObject,Identifiable,LocalProcessTerminalViewDelegate {
    let id = UUID()
    let title:String
    let folder:String
    let terminal = LocalProcessTerminalView(frame:NSRect(x:0,y:0,width:850,height:490))
    @Published var status = "Attiva"
    init(_ title:String,folder:String,program:String,arguments:[String],extra:[String:String] = [:]){
        self.title = title
        self.folder = folder
        terminal.processDelegate = self
        var env = ProcessInfo.processInfo.environment
        env["TERM"] = "xterm-256color"
        env["COLORTERM"] = "truecolor"
        env["PWD"] = folder
        env["PATH"] = Sessions.path
        env["PYTHONDONTWRITEBYTECODE"] = "1"
        env["PYTHONHOME"] = nil
        env["PYTHONPATH"] = nil
        env.merge(extra){_,v in v}
        terminal.startProcess(executable:program,args:arguments,environment:env.map{$0.key+"="+$0.value},currentDirectory:folder)
    }
    func stop(){if terminal.process.running {terminal.terminate()}}
    func sizeChanged(source:LocalProcessTerminalView,newCols:Int,newRows:Int){}
    func setTerminalTitle(source:LocalProcessTerminalView,title:String){}
    func hostCurrentDirectoryUpdate(source:TerminalView,directory:String?){}
    func processTerminated(source:TerminalView,exitCode:Int32?){status = "Terminata · "+(exitCode.map(String.init) ?? "segnale")}
    func processFailedToStart(source:TerminalView,error:LocalProcessError){status = "Errore di avvio"}
}
@MainActor final class Sessions:ObservableObject {
    static let names = ["codex","claude","opencode","pi","openclaw","hermes"]
    static let path = ["/opt/homebrew/bin","/usr/local/bin",NSHomeDirectory()+"/.local/bin",NSHomeDirectory()+"/.npm-global/bin","/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS",ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin"].joined(separator:":")
    @Published var list:[Session] = []
    @Published var selected:UUID?
    @Published var folder = ""
    @Published var name = "codex"
    @Published var custom = [String:String]()
    var current:Session? {list.first{$0.id==selected}}
    var program:String? {
        if let file = custom[name] {return file}
        if let group = ["claude":"claude-pi","pi":"claude-pi","openclaw":"claw-code","opencode":"claw-code","hermes":"hermes"][name] {
            let bin = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("Lab/"+group+"/bin/"+name)
            if fm.isExecutableFile(atPath:bin.path) {return bin.path}
        }
        return Self.path.split(separator:":").map{String($0)+"/"+name}.first{fm.isExecutableFile(atPath:$0)}
    }
    static let project = Bundle.main.bundleURL.deletingLastPathComponent()
    @Published var runID:String?
    static var auditScript:URL {project.appendingPathComponent("Lab/long/audit.py")}
    func audit(){
        guard list.isEmpty, fm.fileExists(atPath:Self.auditScript.path) else {return}
        let run = UUID().uuidString
        runID = run
        for agent in Self.names {
            let item = Session(agent,folder:Self.project.path,program:resources.appendingPathComponent("python/bin/python3").path,arguments:["-u",Self.auditScript.path,agent,run])
            list.append(item)
        }
        selected = list.first?.id
    }
    func startAgent(){
        guard let file = program,!folder.isEmpty else {return}
        let agent = Session(name,folder:folder,program:resources.appendingPathComponent("python/bin/python3").path,arguments:["-IB",resources.appendingPathComponent("agent_mac.py").path,name,file])
        list.append(agent); selected = agent.id
    }
    func tui(_ args:[String]){
        var flags = args
        if !flags.contains("--attach") && !flags.contains("--model") && !flags.contains("--no-attach"){flags += ["--attach",api]}
        let s = Session("Colibri TUI",folder:resources.appendingPathComponent("engine").path,program:resources.appendingPathComponent("python/bin/python3").path,arguments:["-B","coli","tui"]+flags)
        list.append(s);selected = s.id
    }
    func close(_ s:Session){s.stop();list.removeAll{$0.id==s.id};selected = list.last?.id}
    func stopAll(){list.forEach{$0.stop()}}
}
struct TerminalHost:NSViewRepresentable {
    let session:Session
    func makeNSView(context:Context)->LocalProcessTerminalView {
        let v = session.terminal
        DispatchQueue.main.async{v.window?.makeFirstResponder(v)}
        return v
    }
    func updateNSView(_ v:LocalProcessTerminalView,context:Context){}
}
struct SessionPanel:View {
    @ObservedObject var s:Session
    @ObservedObject var sessions:Sessions
    @LocalState var confirm = false
    var body:some View {
        VStack {
            HStack {
                Text(s.status).bold()
                Text(s.folder).truncationMode(.middle).lineLimit(1).foregroundStyle(.secondary)
                Spacer()
                Button("Interrompi"){s.terminal.send(txt:"\u{03}")}.disabled(s.status != "Attiva")
                Button("Chiudi"){if s.status=="Attiva"{confirm = true}else{sessions.close(s)}}
            }
            TerminalHost(session:s).id(s.id).frame(maxWidth:.infinity,maxHeight:.infinity)
        }.confirmationDialog("Terminare la sessione e chiudere la scheda?",isPresented:$confirm){
            Button("Termina",role:.destructive){sessions.close(s)}
        }
    }
}
struct AgentDesk:View {
    @ObservedObject var sessions:Sessions
    let ready:Bool
    let metal:Bool
    var body:some View {
        VStack(alignment:.leading,spacing:12){
            HStack {
                Picker("Agente",selection:$sessions.name){ForEach(Sessions.names,id:\.self){Text($0)}}.frame(width:190)
                Button("Eseguibile…"){let p = NSOpenPanel();if p.runModal() == .OK,let url = p.url,fm.isExecutableFile(atPath:url.path){sessions.custom[sessions.name] = url.path}}
                Button("Cartella…"){let p = NSOpenPanel();p.canChooseDirectories = true;p.canChooseFiles = false;if p.runModal() == .OK {sessions.folder = p.url?.path ?? ""}}
                Spacer()
                Button("Nuova sessione"){sessions.startAgent()}.buttonStyle(.borderedProminent).disabled(!ready || sessions.program == nil || sessions.folder.isEmpty)
            }
            if fm.fileExists(atPath:Sessions.auditScript.path) {
                HStack {
                    Button("Collauda 6 agenti su Colibri"){sessions.audit()}.disabled(!ready || !metal || !sessions.list.isEmpty)
                    if let id = sessions.runID {Text("Rapporti · Lab/long/"+id).font(.caption).textSelection(.enabled)}
                }
            }
            Text(sessions.program ?? "Eseguibile non trovato. Scegli il programma installato.").font(.caption).textSelection(.enabled)
            Text(sessions.folder.isEmpty ? "Scegli una cartella di lavoro. L’agente potrà accedere ai suoi file.":sessions.folder).lineLimit(1).truncationMode(.middle)
            if !ready {Text("Avvia il modello locale per collegare un agente.").foregroundStyle(.orange)}
            ScrollView(.horizontal){
                HStack {ForEach(Array(sessions.list.enumerated()),id:\.element.id){i,item in
                    Button("\(item.title) · \(i+1)"){sessions.selected = item.id}.tint(sessions.selected==item.id ? .teal:.secondary)
                }}
            }
            if let s = sessions.current {SessionPanel(s:s,sessions:sessions).id(s.id)}
            else {ContentUnavailableView("Nessuna sessione",systemImage:"terminal",description:Text("Gli agenti vengono eseguiti sul Mac. Le schede restano attive fino alla chiusura dell’app."))}
        }.padding()
    }
}
