import SwiftUI
typealias LocalState<Value> = SwiftUI.State<Value>

@main struct Entry {
    @MainActor static func main() {
        if CommandLine.arguments.contains("--smoke-test") {
            _ = NSApplication.shared
            Task { await smoke(CommandLine.arguments.last!) }
            NSApp.run()
        } else {ColibriApp.main()}
    }
}
struct ColibriApp: App {
    var body: some Scene {
        Window("Colibri",id:"main") {
            Workspace().frame(minWidth:900,minHeight:600).tint(.teal)
        }.defaultSize(width:1120,height:760)
    }
}
enum Page:String,CaseIterable {
    case chat = "Chat", library = "Modelli", settings = "Risorse", tools = "Strumenti", monitor = "Monitor", lab = "Servizi", agents = "Sessioni"
    var icon:String {
        switch self {
        case .agents:return "rectangle.split.2x1"
        case .chat:return "bubble.left.and.bubble.right"
        case .library:return "square.stack.3d.up"
        case .settings:return "slider.horizontal.3"
        case .tools:return "terminal"
        case .lab:return "square.grid.2x2"
        case .monitor:return "waveform.path.ecg"
        }
    }
}
struct Archive: Codable {
    var prefs = Settings()
    var chats = [ThreadLog()]
}
struct Workspace: View {
    @LocalState private var availableRelease: String?
    @StateObject var sessions = Sessions()
    @LocalState var studio = false
    @StateObject var engine = Runner()
    @StateObject var job = Runner()
    @LocalState var archive = Archive()
    @LocalState var index = 0
    @LocalState var page = Page.chat
    @LocalState var restarting = false
    @LocalState var ready = false
    @LocalState var draft = ""
    @LocalState var error = ""
    @LocalState var generation:Task<Void,Never>?
    @LocalState var search = ""
    @LocalState var command = "info"
    @LocalState var args = ""
    @LocalState var line = ""
    @LocalState var pending:Model?
    @LocalState var locked = false
    @LocalState var showResults = false
    @LocalState var metricSheet = false
    @LocalState var showMap = false
    @LocalState var configuring = false
    @LocalState var photos:[String] = []
    @LocalState var online = false
    @LocalState var drawing = false
    @LocalState var deleting = false
    let file = home.appendingPathComponent("workspace.json")
    let models = (try? JSONDecoder().decode([Model].self,from:Data(contentsOf:resources.appendingPathComponent("catalog.json")))) ?? []
    var cfg:Settings {archive.prefs}
    var chat:ThreadLog {archive.chats[index]}
    var activeName:String {URL(fileURLWithPath:cfg.model).lastPathComponent}
    var local:[String] {
        ((try? fm.contentsOfDirectory(atPath:cfg.folder)) ?? []).sorted().filter{fm.fileExists(atPath:cfg.folder+"/"+$0+"/config.json")}
    }
    func save() {
        guard !locked else {return}
        do {
            try fm.createDirectory(at:home,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
            try JSONEncoder().encode(archive).write(to:file,options:.atomic)
        } catch {self.error = error.localizedDescription}
    }
    func load() {
        if fm.fileExists(atPath:file.path) {
            do {
                archive = try JSONDecoder().decode(Archive.self,from:Data(contentsOf:file))
                if archive.chats.isEmpty {archive.chats = [ThreadLog()]}
            } catch {locked = true; self.error = "Archivio illeggibile. Salvataggio sospeso per proteggerlo."; return}
        } else {
            let folder = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("Models").path
            if fm.fileExists(atPath:folder+"/qwen36-35b/model-globals.safetensors") {
                archive.prefs.folder = folder
                archive.prefs.model = folder+"/qwen36-35b"
            } else if fm.fileExists(atPath:folder+"/bonsai-4b/config.json") {
                archive.prefs.folder = folder
                archive.prefs.model = folder+"/bonsai-4b"
            }
        }
        if cfg.model.isEmpty {page = .library}
    }
    func choose(_ directory:Bool = true)->String? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = directory
        panel.canChooseFiles = !directory
        return panel.runModal() == .OK ? panel.url?.path:nil
    }
    func start(recalibrate: Bool = false) {
        guard !cfg.model.isEmpty else {page = .library; return}
        error = ""
        engine.run(["web","--no-browser","--port","18440","--ui-port","19230","--model-id","local"]+cfg.flags,cfg,recalibrate: recalibrate){code in
            ready = false
            if code != 0 && code != 15 {error = "Motore terminato. Consulta Monitor per i dettagli."}
        }
    }
    func switchBackend(){
        guard !restarting,ready,generation == nil,!job.busy else {return}
        restarting = true
        ready = false
        engine.stop()
        Task {
            defer {restarting = false}
            for _ in 0..<100 {
                if !engine.busy {break}
                try? await Task.sleep(for:.milliseconds(100))
            }
            guard !engine.busy else {error = "Arresto ancora in corso.";return}
            archive.prefs.metal.toggle()
            try? await Task.sleep(for:.milliseconds(500))
            start()
        }
    }
    func send() {
        let prompt = draft.trimmingCharacters(in:.whitespacesAndNewlines)
        guard generation == nil, !prompt.isEmpty,ready else {return}
        draft = ""
        error = ""
        archive.chats[index].messages.append(Message(role:"user",content:prompt,images:photos))
        photos = []
        save()
        respond()
    }
    func respond(_ previous:Message? = nil) {
        let history = chat.messages, slot = history.count
        archive.chats[index].messages.append(Message(role:"assistant",content:""))
        generation = Task {
            defer {generation = nil; save()}
            do {
                if drawing,let question = history.last {
                    let result = try await draw(question)
                    archive.chats[index].messages[slot] = result
                } else {
                    try await stream(history,cfg,search:online && previous == nil){part in
                        var answer = part
                        answer.content = (previous?.content ?? "")+part.content
                        answer.reasoning = (previous?.reasoning ?? "")+part.reasoning
                        archive.chats[index].messages[slot] = answer
                    }
                    if previous != nil {archive.chats[index].messages.remove(at:slot-1)}
                }
            } catch {
                if !Task.isCancelled {self.error = error.localizedDescription}
                archive.chats[index].messages[slot].stats = "Interrotto"
            }
        }
    }
    var body:some View {
        NavigationSplitView {
            List {
                ForEach(Page.allCases,id:\.self) { item in
                    Button {page = item} label:{
                        Label(item.rawValue,systemImage:item.icon).frame(maxWidth:.infinity,alignment:.leading).padding(6).contentShape(Rectangle())
                    }.buttonStyle(.plain).listRowBackground(page == item ? Color.teal.opacity(0.16):Color.clear)
                }
                Section("Conversazioni") {
                    Button {
                        if let empty = archive.chats.firstIndex(where: { $0.messages.isEmpty }) {
                            index = empty
                        } else {
                            archive.chats.insert(ThreadLog(), at: 0)
                            index = 0
                            save()
                        }
                        page = .chat
                        draft = ""
                        photos = []
                    } label: {
                        Label("Nuova chat", systemImage: "plus.circle")
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(6).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut("n", modifiers: .command)
                    .disabled(generation != nil)
                    ForEach(Array(archive.chats.enumerated()),id:\.element.id){i,t in
                        if !t.messages.isEmpty {
                            Button {
                                index = i; page = .chat; draft = ""; photos = []
                            } label: {
                                Text(t.title).lineLimit(1)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(6).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain).disabled(generation != nil)
                            .listRowBackground(page == .chat && index == i ? Color.teal.opacity(0.16) : Color.clear)
                        }
                    }
                }
            }.navigationSplitViewColumnWidth(min:190,ideal:235)
            .safeAreaInset(edge:.bottom){
                VStack(alignment: .leading, spacing: 4) {
                    HStack {Circle().fill(ready ? .green:engine.busy ? .orange:.secondary).frame(width:9)
                        Text(ready ? "Online in locale":engine.busy ? "Avvio in corso":"Motore fermo")
                        Spacer()
                    }
                    Text("Versione "+appVersion).font(.caption).foregroundStyle(.secondary)
                    if let version = availableRelease,
                       let url = URL(string: "https://github.com/Satoru-ita/colibri-macos/releases/tag/v"+version) {
                        Link("Disponibile la versione "+version, destination: url).font(.caption)
                    }
                }.padding()
            }
        } detail:{
            VStack(spacing:0){
                if !error.isEmpty {HStack{Text(error).textSelection(.enabled); Spacer(); Button("Chiudi"){error = ""}}.padding().background(.orange.opacity(0.12))}
                switch page {
                case .chat:conversation.dropDestination(for:URL.self){urls,_ in
                    guard ready,generation == nil,urls.allSatisfy({$0.isFileURL}) else {return false}
                    for url in urls {attachURL(url)}
                    return true
                }.inspector(isPresented:$showMap){ScrollView{LiveExperts().padding()}.inspectorColumnWidth(min:245,ideal:315,max:520)}
                case .agents:AgentDesk(sessions:sessions,ready:ready,metal:engine.metalGraph && cfg.optimized)
                case .library:library
                case .settings:settings
                case .tools:tools
                case .monitor:monitor
                case .lab:
                    Services(draft:$draft,page:$page,requiresCPU:engine.metalGraph,usingMetal:cfg.metal,canRestart:generation == nil && !job.busy,switchBackend:switchBackend)
                        .disabled(!ready || restarting)
                        .overlay {if !ready || restarting {offline.background(.regularMaterial)}}
                }
            }.navigationTitle(page.rawValue)
            .toolbar {
                if page == .chat && ready {Button("Mappa esperti",systemImage:"square.grid.3x3"){showMap.toggle()}}
                Button("Editor HTML",systemImage:"chevron.left.forwardslash.chevron.right"){studio = true}
                Text(cfg.model.isEmpty ? "Nessun modello":activeName).foregroundStyle(.secondary)
                Button(engine.busy ? "Ferma":"Avvia",systemImage:engine.busy ? "stop.fill":"play.fill"){
                    if engine.busy {generation?.cancel(); ready = false; engine.stop()} else {start()}
                }.disabled(restarting || (job.busy && !engine.busy))
            }
        }
        .sheet(isPresented:$studio){Studio(html:"<button id='b'>Premi qui</button>",css:"button { color: white; background: teal; padding: 18px; border: 0; border-radius: 12px; }",js:"let n=0; document.getElementById('b').onclick = e => e.target.textContent = 'Clic: ' + (++n);")}
        .onAppear {
            if CommandLine.arguments.contains("--orchestra") {
                locked = true
                page = .agents
                archive.prefs.slots = CommandLine.arguments.contains("--six") ? Hardware.current.maxSlots:1
                archive.prefs.adaptive = CommandLine.arguments.contains("--six")
                archive.prefs.model = Sessions.project.appendingPathComponent("Models/qwen36-35b").path
                start()
            } else {load()}
        }
        .task {
            while !Task.isCancelled {
                availableRelease = await PublishedRelease.latest(than: appVersion)
                do { try await Task.sleep(for: .seconds(86_400)) } catch { return }
            }
        }
        .onChange(of:cfg){_,_ in save()}
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.willTerminateNotification)){_ in save(); sessions.stopAll(); engine.stop(); job.stop()}
        .task {
            while !Task.isCancelled {
                if engine.busy {let up = await healthy(); ready = engine.busy && up}
                if locked && CommandLine.arguments.contains("--orchestra") {
                    try? engine.output.write(to:Sessions.project.appendingPathComponent("Lab/batch/server.log"),atomically:true,encoding:.utf8)
                    if ready && engine.metalGraph && sessions.runID == nil {sessions.audit()}
                }
                try? await Task.sleep(for:.seconds(2))
            }
        }
    }
    var conversation:some View {
        VStack {
            if chat.messages.isEmpty {
                Spacer()
                Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:86,height:86)
                Text("Come posso aiutarti?").font(.largeTitle.bold())
                Text(ready ? "La conversazione rimane su questo Mac.":"Avvia il motore per iniziare.").foregroundStyle(.secondary)
                if !engine.busy {Button(cfg.model.isEmpty ? "Scegli un modello":"Avvia "+activeName){start()}.buttonStyle(.borderedProminent).disabled(job.busy)}
                Spacer()
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment:.leading,spacing:22){
                            ForEach(chat.messages){m in
                                let mine = m.role == "user"
                                VStack(alignment:.leading,spacing:8) {
                                    HStack {
                                        Text(mine ? "Tu":"Colibri").font(.headline)
                                        Spacer()
                                        Button("Copia",systemImage:"doc.on.doc"){NSPasteboard.general.clearContents(); NSPasteboard.general.setString(m.content,forType:.string)}.labelStyle(.iconOnly).buttonStyle(.plain)
                                    }
                                    if !m.reasoning.isEmpty {DisclosureGroup("Ragionamento"){Text(m.reasoning).foregroundStyle(.secondary)}}
                                    if !m.content.isEmpty {
                                        RichMessage(text:m.content)
                                    } else if m.stats.isEmpty {ProgressView().controlSize(.small)}
                                    ForEach(m.images ?? [],id:\.self){PhotoView(uri:$0)}
                                    if !m.stats.isEmpty {Text(m.stats).font(.caption.monospacedDigit()).foregroundStyle(.secondary)}
                                }.textSelection(.enabled).padding(16).background(mine ? Color.teal.opacity(0.09):Color.clear,in:RoundedRectangle(cornerRadius:18))
                            }
                            Color.clear.frame(height:1).id("end")
                        }.padding(24)
                    }.onChange(of:chat.messages.last?.content,initial:true){_,_ in proxy.scrollTo("end")}
                }
            }
            if ready {
                ActivityBird(busy:generation != nil,phase:generation == nil ? (chat.messages.last?.stats == "Interrotto" ? "Interrotto":"Pronto") : drawing ? "Disegno in corso" : chat.messages.last?.content.isEmpty == false ? "Scrivo…" : chat.messages.last?.reasoning.isEmpty == false ? "Ragiono…" : "Leggo il messaggio…")
            }
            HStack {
                Button("Allega",systemImage:"paperclip"){attach()}.disabled(!ready)
                if !photos.isEmpty {Button("Rimuovi immagini (\(photos.count))"){photos = []}}
                Toggle("Web",isOn:$online).toggleStyle(.button).disabled(drawing).help("Il modello può inviare ricerche a un servizio esterno.")
                Toggle("Disegno",isOn:$drawing).toggleStyle(.button)
                Spacer()
                if let last = chat.messages.last,last.role == "assistant" {
                    Button("Rigenera"){archive.chats[index].messages.removeLast(); drawing = !(last.images ?? []).isEmpty; respond()}
                    Button("Continua"){respond(last)}.disabled(last.content.isEmpty || drawing)
                }
            }.disabled(!ready || generation != nil).padding(.horizontal,24)
            if online && !drawing {Text("Web attivo · Le ricerche del modello possono includere dati della chat e vengono inviate al provider esterno.").font(.caption).foregroundStyle(.orange)}
            HStack(alignment:.bottom){
                TextField("Scrivi un messaggio…",text:$draft,axis:.vertical).lineLimit(1...8).textFieldStyle(.plain).padding(7).onSubmit{send()}
                if generation != nil {Button("Interrompi",systemImage:"stop.fill"){generation?.cancel()}}
                else {Button("Invia",systemImage:"arrow.up"){send()}.keyboardShortcut(.return,modifiers:.command).disabled(!ready || draft.isEmpty).buttonStyle(.borderedProminent)}
            }.padding(12).background(.quaternary,in:RoundedRectangle(cornerRadius:20)).padding(.horizontal,22)
            HStack {
                Text("⌘ Invio per inviare · Cronologia locale").foregroundStyle(.secondary)
                Spacer()
                Button("Esporta chat"){
                    let panel = NSSavePanel()
                    panel.nameFieldStringValue = "Conversazione.json"
                    if panel.runModal() == .OK,let url = panel.url {
                        do {try JSONEncoder().encode(chat).write(to:url,options:.atomic)} catch {self.error = error.localizedDescription}
                    }
                }
                Button("Elimina chat",role:.destructive){deleting = true}.disabled(generation != nil)
            }.font(.caption).padding(.horizontal,28).padding(.bottom,14)
            .confirmationDialog("Eliminare questa conversazione?",isPresented:$deleting){
                Button("Elimina",role:.destructive){archive.chats.remove(at:index); if archive.chats.isEmpty {archive.chats = [ThreadLog()]}; index = 0; save()}
            }
        }
    }
}
