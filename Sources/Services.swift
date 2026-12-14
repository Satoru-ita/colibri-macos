import SwiftUI
import Metal
func encoded(_ s:String)->String {s.addingPercentEncoding(withAllowedCharacters:.alphanumerics) ?? ""}
struct Services:View {
    @Binding var draft:String
    @Binding var page:Page
    let requiresCPU:Bool
    let usingMetal:Bool
    let canRestart:Bool
    let switchBackend:()->Void
    @LocalState var mode = "System One"
    @LocalState var query = ""; @LocalState var context = ""; @LocalState var options = "Sì,No"; @LocalState var folder = ""; @LocalState var repo = ""
    @LocalState var result:Object = [:]
    @LocalState var busy = false
    @LocalState var issue = ""
    func execute(_ path:String,_ body:Object? = nil){
        busy = true; issue = ""; result = [:]
        Task {
            defer {busy = false}
            do {result = try await request(path,body)}
            catch {issue = error.localizedDescription}
        }
    }
    var json:String {
        guard let data = try? JSONSerialization.data(withJSONObject:result,options:[.prettyPrinted,.sortedKeys,.withoutEscapingSlashes]) else {return ""}
        return String(decoding:data,as:UTF8.self)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:14){
            Picker("",selection:$mode){
                ForEach(["System One","Web","Agenti","GGUF","Esperti","Profilo","Stato"],id:\.self){Text($0)}
            }.pickerStyle(.segmented).disabled(busy).onChange(of:mode){_,_ in
                query = ""; result = [:]; issue = ""
                if let path = ["Profilo":"/profile","Stato":"/health"][mode] {execute(path)}
            }
            controls.disabled(busy)
            if busy {ProgressView().controlSize(.small)}
            if !issue.isEmpty {Text(issue).foregroundStyle(.orange).textSelection(.enabled)}
            ScrollView {
                VStack(alignment:.leading,spacing:10) {
                    if mode == "Esperti" {LiveExperts()}
                    NativeResults(result:result)
                    rows
                    if !result.isEmpty {
                        DisclosureGroup("Dati completi"){Text(json).font(.system(.caption,design:.monospaced)).textSelection(.enabled)}
                    }
                }.frame(maxWidth:.infinity,alignment:.leading)
            }
            if mode == "Web" && !result.isEmpty {
                Button("Inserisci fonti nella bozza"){draft += "\n"+json;page = .chat}
            }
        }.padding(20)
    }
    @ViewBuilder var controls:some View {
        switch mode {
        case "System One":
            if requiresCPU {
                Text("System One richiede la CPU con il modello Qwen36 attivo. Il riavvio mantiene i campi compilati.").foregroundStyle(.secondary)
                Button("Riavvia sulla CPU",action:switchBackend).disabled(!canRestart)
            } else if !usingMetal {
                Button("Riavvia con Metal",action:switchBackend).disabled(!canRestart)
            }
            Text("Classifica un testo e confronta le probabilità").font(.headline)
            TextField("Testo o contesto",text:$context,axis:.vertical).lineLimit(2...6)
            TextField("Domanda",text:$query)
            TextField("Risposte separate da virgola",text:$options)
            Button("Valuta"){
                var criteria:Object = [:]
                for part in options.split(separator:","){criteria[part.trimmingCharacters(in:.whitespaces)] = NSNull()}
                execute("/v1/systemone",["model":"local","state":context,"questions":["q":["type":"choice","instructions":query,"criteria":criteria]]])
            }.disabled(query.isEmpty || requiresCPU)
        case "Web":
            Text("La ricerca invia la query al servizio web configurato.").foregroundStyle(.secondary)
            HStack {TextField("Cerca o incolla un URL",text:$query)
                Button("Cerca"){execute("/web/search?n=6&q="+encoded(query))}
                Button("Leggi pagina"){execute("/web/page?max=4000&url="+encoded(query))}}
        case "Agenti":
            Button("Apri sessioni integrate"){page = .agents}
        case "GGUF":
            HStack {
                TextField("Hugging Face",text:$query)
                Button("Cerca"){execute("/models/search?q="+encoded(query))}
                Button("Stime"){execute("/models/catalog")}
                Button("Misura"){execute("/models/machine/measure",[:])}
                Button("Coda"){execute("/models/jobs")}
            }
        case "Esperti":Text("Giallo · esperti attivi in tempo reale").foregroundStyle(.secondary)
        default:
            Button("Aggiorna"){execute(mode == "Esperti" ? "/experts":mode == "Profilo" ? "/profile":"/health")}
        }
    }
    @ViewBuilder var rows:some View {
        let items = (result["agents"] ?? result["results"] ?? result["variants"] ?? result["jobs"]) as? [Object] ?? []
        ForEach(items.indices,id:\.self){i in
            let row = items[i]
            HStack {
                if let address = row["url"] as? String,mode == "Web" {
                    Button(row["title"] as? String ?? address){execute("/web/page?max=4000&url="+encoded(address))}
                } else if let stem = row["stem"] as? String {
                    Text(stem)
                    Button("Scarica \(ByteCountFormatter.string(fromByteCount:(row["bytes"] as? NSNumber)?.int64Value ?? 0,countStyle:.file))"){execute("/models/download",["repo":repo,"stem":stem])}
                } else if let id = row["id"],let state = row["state"] as? String {
                    Text((row["title"] as? String ?? "")+" · "+state)
                    if !["done","error","cancelled"].contains(state){Button("Annulla"){execute("/models/jobs/\(id)/cancel",[:])}}
                } else if let name = row["repo"] as? String {
                    Button(name){repo = name;execute("/models/files?repo="+encoded(name))}.disabled(row["supported"] as? Bool == false)
                }
            }.disabled(busy)
        }
    }
}
struct ExpertMap:View {
    let data:Object
    var lit = Set<Int>()
    var body:some View {
        if let rows = data["rows"] as? Int,let cols = data["cols"] as? Int,let map = data["map"] as? String,rows>0,cols>0 {
            Text("\(rows) blocchi × \(cols) esperti · grigio SSD · verde RAM · viola GPU")
            Canvas {ctx,size in
                let bytes = Array(map.utf8)
                let w = size.width/CGFloat(cols)
                for i in 0..<min(rows*cols,bytes.count/2) {
                    let v = Int(String(decoding:bytes[i*2...i*2+1],as:UTF8.self),radix:16) ?? 0
                    let color:[Color] = [.gray,.teal,.purple,.orange]
                    let box = CGRect(x:CGFloat(i%cols)*w,y:CGFloat(i/cols)*9,width:max(1,w-0.5),height:8)
                    ctx.fill(Path(box),with:.color(lit.contains(i) ? .yellow:color[v>>6].opacity(0.35+Double(v&63)/100)))
                }
            }.frame(height:CGFloat(rows)*9)
        } else {Text("Mappa non disponibile per questo modello.")}
    }
}
struct Readings:View {
    @LocalState var sample:Object = [:]
    var body:some View {
        let sys = sample["system"] as? Object ?? [:]
        let live = (sample["live"] as? [Object])?.first ?? [:]
        HStack(spacing:24){
            tile("CPU %",sys["engine_cpu_pct"])
            tile("Motore GB",sys["engine_rss_gb"])
            tile("RAM libera GB",sys["ram_avail_gb"])
            tile("Token",live["tokens"])
            tile("Token/s",live["tok_s_now"] ?? live["tok_s"])
        }.task {
            while !Task.isCancelled {
                sample = (try? await request("/health")) ?? [:]
                try? await Task.sleep(for:.seconds(1))
            }
        }
    }
    func tile(_ title:String,_ value:Any?)->some View {
        VStack(alignment:.leading){Text(title).foregroundStyle(.secondary);Text((value as? NSNumber)?.doubleValue.formatted(.number.precision(.fractionLength(0...2))) ?? "—").font(.title2.monospacedDigit())}
    }
}
