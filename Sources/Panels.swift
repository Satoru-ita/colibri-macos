import SwiftUI
extension Workspace {
    var library:some View {
        VStack {
            HStack {
                TextField("Cerca fra \(models.count) modelli",text:$search).textFieldStyle(.roundedBorder)
                Button("Apri cartella modello"){if let path = choose(){archive.prefs.model = path; page = .chat}}
                Button("Importa GGUF"){
                    if let path = choose(false) {
                        let dest = cfg.folder+"/"+URL(fileURLWithPath:path).deletingPathExtension().lastPathComponent
                        job.run(["import",path,"--out",dest,"--mode","link"],cfg){if $0 == 0 {archive.prefs.model = dest}}
                        page = .tools
                    }
                }.help("Mantieni il file originale al suo posto dopo l’importazione.")
            }.padding(.horizontal)
            List {
                Section("SSD · "+cfg.folder) {
                    HStack {
                        Button("Cambia destinazione"){if let path = choose(){archive.prefs.folder = path}}
                        Button("Mostra nel Finder"){NSWorkspace.shared.open(URL(fileURLWithPath:cfg.folder))}
                    }
                    ForEach(local,id:\.self){name in
                        HStack {
                            Label(name,systemImage:cfg.model == cfg.folder+"/"+name ? "checkmark.circle.fill":"shippingbox")
                            Spacer()
                            Button("Usa nella chat"){archive.prefs.model = cfg.folder+"/"+name; page = .chat}
                        }
                    }
                }
                Section("Catalogo Colibri · Hugging Face"){
                    ForEach(models.filter{search.isEmpty || ($0.name+$0.repo).localizedCaseInsensitiveContains(search)}.sorted{$0.disk_gb < $1.disk_gb}) { m in
                        HStack {
                            VStack(alignment:.leading,spacing:4){
                                Text(m.name).font(.headline)
                                Text("\(m.modality) · \(m.disk_gb.formatted()) GB su disco · RAM minima \(m.ram_min_gb.formatted()) GB").foregroundStyle(.secondary)
                                Link(m.repo,destination:URL(string:"https://huggingface.co/"+m.repo)!).font(.caption)
                            }
                            Spacer()
                            Button(local.contains(m.id) ? "Verifica":"Scarica"){pending = m}
                        }.padding(.vertical,6)
                    }
                }
            }
        }.disabled(engine.busy || job.busy)
        .safeAreaInset(edge:.top){if engine.busy || job.busy {Text("Ferma il motore o attendi la fine del comando per modificare i modelli.").padding(8)}}
        .alert("Scaricare il modello?",isPresented:Binding(get:{pending != nil},set:{if !$0 {pending = nil}}),presenting:pending){m in
            Button("Scarica"){
                let dest = cfg.folder
                job.run(["setup","--yes","--no-start","--reconfigure","--model",m.id,"--dir",dest],cfg){code in
                    if code == 0 {archive.prefs.model = dest+"/"+m.id; page = .chat}
                    else {error = "Download interrotto. Controlla il registro e ripeti per riprendere."}
                }
                page = .tools
            }
            Button("Annulla",role:.cancel){}
        } message:{m in Text("\(m.name) · \(m.disk_gb.formatted()) GB\n\(cfg.folder)\n\(m.license_note)")}
    }
    var settings:some View {
        Form {
            Section("Memoria unificata · \(ProcessInfo.processInfo.physicalMemory / 1073741824) GiB") {
                if !cfg.automatic { Stepper(cfg.ram == 0 ? "RAM automatica":"Budget RAM · \(cfg.ram) GB",value:$archive.prefs.ram,in:0...Int(ProcessInfo.processInfo.physicalMemory/1000000000)) }
                Text("\(Hardware.current.cpu) · \(Hardware.current.cores) core CPU · \(Hardware.current.performance) ad alte prestazioni")
                Text("GPU · "+(Hardware.current.gpu?.name ?? "Metal non disponibile"))
                Button("Autocalibrazione") {
                    start(recalibrate: true)
                    page = .monitor
                }
                .disabled(cfg.model.isEmpty || engine.busy || job.busy || (cfg.optimized && !cfg.automatic))
                .help("A motore fermo, misura di nuovo il modello selezionato e avvialo. Per il profilo agenti Qwen attiva Adatta al processore e alla RAM.")
                Button("Verifica Metal"){let alert = NSAlert(); alert.messageText = Hardware.current.check(); alert.runModal()}
                Toggle("Metal sui motori compatibili",isOn:$archive.prefs.metal)
                Toggle("Tempi dettagliati di esecuzione",isOn:Binding(get:{cfg.counters ?? false},set:{archive.prefs.counters = $0}))
                if cfg.model.hasSuffix("/qwen36-35b") {
                    Toggle("Qwen · profilo agenti",isOn:Binding(get:{cfg.agentProfile ?? true},set:{archive.prefs.agentProfile = $0}))
                    if cfg.metal && (cfg.agentProfile ?? true) {
                        Toggle("Adatta al processore e alla RAM",isOn:Binding(get:{cfg.automatic},set:{archive.prefs.adaptive = $0}))
                        if cfg.automatic {
                            if !engine.groupProfile.isEmpty { Text(engine.groupProfile) }
                            Text("Profilo iniziale · \(cfg.activeSlots) slot · cache \(cfg.expertMB) MiB · batch \(cfg.promptRows)").foregroundStyle(.secondary)
                        }
                    }
                    if cfg.optimized {
                        if !cfg.pool && !cfg.automatic { Picker("Cache esperti",selection:Binding(get:{cfg.cacheMB ?? 1024},set:{archive.prefs.cacheMB = $0})){
                            ForEach([1024,2048,3072],id:\.self){Text("\($0/1024) GiB")}
                        }
                        }
                        Toggle("Prelettura degli esperti",isOn:Binding(get:{cfg.prefetch ?? true},set:{archive.prefs.prefetch = $0}))
                        Text("Base Metal · \(cfg.threads) thread per processo · \(cfg.window) token per slot").foregroundStyle(.secondary)
                    }
                }
                if cfg.metal, let data = try? Data(contentsOf:URL(fileURLWithPath:cfg.model).appendingPathComponent("config.json")),
                   let config = try? JSONSerialization.jsonObject(with:data) as? [String:Any],
                   ["qwen4_moe_text","qwen4_moe"].contains(config["model_type"] as? String ?? ""),
                   fm.fileExists(atPath:cfg.model+"/gguf.json") {
                    if let cap = engine.output.components(separatedBy:"\n").last(where:{$0.hasPrefix("Cache esperti Qwen4 ")}) {
                        Text(cap)
                    }
                    Picker("Qwen4 Metal · priorità",selection:Binding(get:{cfg.qwen4Priority ?? "energy"},set:{archive.prefs.qwen4Priority=$0})) {
                        Text("Minore energia per token").tag("energy")
                        Text("Bilanciato").tag("balanced")
                        Text("Massima velocità").tag("speed")
                    }
                }
                Text("Metal è incluso per colibri, inkling, kimi_k3 e Qwen36 MoE compatibile, oltre a Qwen4-35B-A3B GGUF. Bonsai usa la CPU. Gli altri motori del pacchetto ufficiale usano la CPU.").foregroundStyle(.secondary)
                HStack {
                    Text("Secondo SSD · "+(cfg.mirror.isEmpty ? "Disattivato":cfg.mirror))
                    Spacer()
                    Button("Scegli copia del modello"){if let p = choose(){archive.prefs.mirror = p}}
                    Button("Scollega"){archive.prefs.mirror = ""}
                }
            }
            Section("Generazione"){
                Picker("Ragionamento",selection:$archive.prefs.thinking){
                    Text("Automatico").tag(nil as Bool?)
                    Text("Attivo").tag(Optional(true))
                    Text("Disattivato").tag(Optional(false))
                }
                if !cfg.automatic {
                Stepper("Conversazioni simultanee · \(cfg.slots ?? 1)",value:Binding(get:{cfg.slots ?? 1},set:{archive.prefs.slots = $0;archive.prefs.slot = 0}),in:1...16)
                if (cfg.slots ?? 1)>1 {
                    Stepper("Slot cache · \(cfg.slot ?? 0)",value:Binding(get:{cfg.slot ?? 0},set:{archive.prefs.slot = $0}),in:0...max(0,(cfg.slots ?? 1)-1))
                    Text(cfg.pool ? "Metal · grafo unico · cache condivisa da 1 GiB" : "Qwen36 multislot su CPU")
                }
                Stepper("Contesto · \(cfg.ctx) token",value:$archive.prefs.ctx,in:1024...262144,step:1024)
                }
                Stepper("Risposta · \(cfg.limit) token",value:$archive.prefs.limit,in:128...32768,step:128)
                Slider(value:$archive.prefs.temperature,in:0...2,step:0.1){Text("Temperatura · \(cfg.temperature.formatted())")}
                TextField("Istruzioni di sistema",text:$archive.prefs.system,axis:.vertical).lineLimit(2...8)
            }
            Text(engine.busy ? "Ferma il motore prima di modificare le risorse.":"Il motore applicherà le impostazioni al prossimo avvio.")
        }.formStyle(.grouped).disabled(engine.busy)
    }
    func logView(_ text:String)->some View {
        ScrollViewReader{proxy in
            ScrollView {
                Text(text.isEmpty ? "Nessuna attività":text).font(.system(.caption,design:.monospaced)).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)
                Color.clear.frame(height:1).id("tail")
            }.onChange(of:text,initial:true){_,_ in proxy.scrollTo("tail")}.padding().background(.quaternary,in:RoundedRectangle(cornerRadius:14))
        }
    }
    var tools:some View {
        VStack(alignment:.leading,spacing:12){
            HStack {
                Picker("coli",selection:$command) {
                    ForEach((Array(schema.keys)+["mcp"]).sorted(),id:\.self){Text($0)}
                }.onChange(of:command){_,_ in args = ""}.frame(width:180)
                Button("Configura"){configuring = true}.disabled(schema[command] == nil).sheet(isPresented:$configuring){CommandForm(command:command,args:$args)}
                Button("Sessioni"){page = .agents}
                Button("Opzioni"){job.run(command.components(separatedBy:" ")+["--help"],cfg)}.disabled(job.busy)
                Spacer()
                if job.busy {ProgressView().controlSize(.small); Button("Interrompi"){job.stop()}}
                else {Button("Esegui"){
                    var a = args.components(separatedBy:"\n").filter{!$0.isEmpty}
                    if ["info","plan","doctor","tune","mirror","run","chat","serve","web","bench","convert"].contains(command), !cfg.model.isEmpty,!a.contains("--model"){a += ["--model",cfg.model]}
                    if command=="tui" {sessions.tui(a); page = .agents;return}
                    job.run(command.components(separatedBy:" ")+a,cfg)
                }.buttonStyle(.borderedProminent)}
            }
            Text("Un argomento per riga, senza virgolette. La TUI si apre in Sessioni.").foregroundStyle(.secondary)
            TextEditor(text:$args).font(.system(.body,design:.monospaced)).frame(height:78).border(.quaternary)
            logView(job.output)
            HStack {
                TextField("Input al processo",text:$line)
                Button("Invia"){try? job.input.fileHandleForWriting.write(contentsOf:Data((line+"\n").utf8)); line = ""}
            }.disabled(!job.busy)
        }.padding()
    }
    var monitor:some View {
        VStack(alignment:.leading,spacing:12){
            Text("Colibri "+appVersion+" · Apple Silicon").font(.title2.bold())
            if ready {
                Readings()
                if let line = engine.output.components(separatedBy:"\n").last(where:{$0.localizedCaseInsensitiveContains("metal")}) {Text(line).font(.caption).textSelection(.enabled)}
            }
            Text("API OpenAI  \(api)/v1     ·     Anthropic  \(api)").textSelection(.enabled)
            HStack {
                Text(chat.messages.last?.stats ?? "")
                Spacer()
                Button("CPU e Metal"){showResults = true}.sheet(isPresented:$showResults){ResultsSheet()}
                Button("Metriche"){metricSheet = true}.sheet(isPresented:$metricSheet){MetricSheet()}
                Button("Servizi"){page = .lab}
            }
            Text("Velocità media inclusa la preparazione del prompt").font(.caption).foregroundStyle(.secondary)
            logView(engine.output)
        }.padding()
    }
}
