import SwiftUI
struct LiveExperts:View {
    @LocalState var snapshot:Object = [:]
    @LocalState var lit = Set<Int>()
    @LocalState var frame = 0
    @LocalState var problem = ""
    var body:some View {
        VStack(alignment:.leading){
            Text("Instradamento · passo \(frame)").font(.headline)
            if !problem.isEmpty {Text(problem)}
            ExpertMap(data:snapshot,lit:lit)
        }.task {
            var n = 0
            while !Task.isCancelled {
                do {
                    if n%8 == 0 {snapshot = try await request("/experts")}
                    let d = try await request("/experts?since=\(frame)")
                    frame = d["live_seq"] as? Int ?? 0
                    let steps = d["steps"] as? [String] ?? []
                    var active = Set<Int>()
                    for step in steps.suffix(4) {
                        let bytes = Array(step.utf8)
                        for i in stride(from:0,to:bytes.count-3,by:4) {
                            if let idx = Int(String(decoding:bytes[i..<i+4],as:UTF8.self),radix:16){active.insert(idx)}
                        }
                    }
                    lit = active; problem = ""
                } catch {problem = error.localizedDescription}
                n += 1
                try? await Task.sleep(for:.milliseconds(240))
            }
        }
    }
}
struct Profiles:View {
    let turns:[Object]
    var body:some View {
        if turns.isEmpty {Text("I tempi appariranno alla fine della prima risposta.")}
        ForEach(turns.indices.reversed().map{$0},id:\.self){i in
            let row = turns[i]
            let total = row["wall_s"] as? Double ?? 0
            let tokens = row["completion_tokens"] as? Int ?? 0
            VStack(alignment:.leading,spacing:8) {
                Text(String(format:"Turno %d   ·   %d token   ·   %.2f s   ·   %.2f token/s",i+1,tokens,total,Double(tokens)/max(total,0.001))).bold()
                ForEach(["expert_wait_s","expert_matmul_s","attention_s","lm_head_s"],id:\.self){key in
                    let value = row[key] as? Double ?? 0
                    HStack {
                        Text(["expert_wait_s":"Attesa I/O","expert_matmul_s":"Esperti","attention_s":"Attenzione","lm_head_s":"Proiezione finale"][key] ?? key).frame(width:135,alignment:.leading)
                        ProgressView(value:min(1,max(0,value/max(total,0.001))))
                        Text(String(format:"%.3f s",value)).monospacedDigit()
                    }
                }
            }.padding().background(.quaternary,in:RoundedRectangle(cornerRadius:12))
        }
    }
}
struct ModelEstimates:View {
    let models:[Object]
    var body:some View {
        ForEach(models.indices,id:\.self){i in
            let m = models[i]
            let tiers = m["tiers"] as? Object ?? [:]
            VStack(alignment:.leading){
                Text(m["name"] as? String ?? m["id"] as? String ?? "Modello").bold()
                HStack {
                    ForEach(["ram","gpu","ssd"],id:\.self){key in
                        if let tier = tiers[key] as? Object {
                            let fits = tier["fits"] as? Bool == true
                            let estimate = (tier["est"] ?? tier["est_lo"]) as? Double
                            Text(key.uppercased()+" · "+(fits ? estimate.map{String(format:"~%.2f token/s",$0)} ?? "compatibile":"insufficiente"))
                                .foregroundStyle(fits ? Color.teal:Color.secondary).help(tier["why"] as? String ?? "")
                        }
                    }
                }
            }.padding(.vertical,4)
        }
    }
}
struct NativeResults:View {
    let result:Object
    var body:some View {
        if let answers = result["answers"] as? Object,let q = answers["q"] as? Object,let p = q["probabilities"] as? [String:Double] {
            ForEach(p.keys.sorted{p[$0]! > p[$1]!},id:\.self){key in
                HStack {Text(key).bold(); Spacer();Text((p[key] ?? 0).formatted(.percent.precision(.fractionLength(1))))}
                ProgressView(value:p[key] ?? 0)
            }
        }
        if let turns = result["turns"] as? [Object] {Profiles(turns:turns)}
        if let rows = result["catalog"] as? [Object] {
            ModelEstimates(models:(result["installed"] as? [Object] ?? [])+rows)
        }
        if let text = result["text"] as? String {Text(text).textSelection(.enabled)}
        if let arch = result["arch"] as? String {
            Text("Motore · "+arch).font(.headline)
            Readings()
            Text((result["capabilities"] as? [String] ?? []).joined(separator:"   ·   "))
        }
    }
}
struct ActivityBird:View {
    let busy:Bool
    let phase:String
    var body:some View {
        HStack {
            Image(systemName:busy ? "bird.fill":"bird").foregroundStyle(.teal)
                .symbolEffect(.bounce,options:.repeating,isActive:busy)
            Text(phase).font(.caption).foregroundStyle(.secondary)
        }.accessibilityElement(children:.combine)
    }
}
struct MetricSheet:View {
    @Environment(\.dismiss) var dismiss
    @LocalState var metrics = ""
    @LocalState var filter = ""
    var body:some View {
        VStack {
            HStack {Text("Metriche locali").font(.title2);Spacer();Button("Chiudi"){dismiss()}}
            TextField("Filtra",text:$filter)
            ScrollView([.vertical,.horizontal]){
                Text(metrics.components(separatedBy:"\n").filter{filter.isEmpty || $0.localizedCaseInsensitiveContains(filter)}.joined(separator:"\n")).font(.system(.caption,design:.monospaced)).textSelection(.enabled)
            }
        }.frame(width:720,height:480).padding().task {
            while !Task.isCancelled {
                do {let (data,_) = try await URLSession.shared.data(from:URL(string:api+"/metrics")!);metrics = String(decoding:data,as:UTF8.self)}
                catch {metrics = error.localizedDescription}
                try? await Task.sleep(for:.seconds(2))
            }
        }
    }
}
struct Trial:Decodable,Identifiable {
    let run:Int
    let device:String
    let speed,ttft,wall,rss:Double
    var id:Int {run}
}
struct ResultsSheet:View {
    @Environment(\.dismiss) var dismiss
    @LocalState var field = "Token/s"
    let runs = (try? JSONDecoder().decode([Trial].self,from:Data(contentsOf:resources.appendingPathComponent("results.json")))) ?? []
    func value(_ trial:Trial)->Double {
        switch field {
        case "Primo token (s)":return trial.ttft
        case "Totale (s)":return trial.wall
        case "RSS (GB)":return trial.rss
        default:return trial.speed
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:18){
            HStack {Text("Qwen3.6-35B-A3B · Apple M4").font(.title2.bold());Spacer();Button("Chiudi"){dismiss()}}
            Text("Misure registrate il 13 dicembre 2026 · 41 token in ingresso e 32 generati per prova").foregroundStyle(.secondary)
            Picker("Misura",selection:$field){ForEach(["Token/s","Primo token (s)","Totale (s)","RSS (GB)"],id:\.self){Text($0)}}.pickerStyle(.segmented)
            ForEach(runs){run in
                HStack {
                    Text("\(run.run) · \(run.device)").frame(width:84,alignment:.leading)
                    ProgressView(value:value(run),total:runs.map(value).max() ?? 1).tint(run.device=="CPU" ? .indigo:.teal)
                    Text(String(format:"%.3f",value(run))).monospacedDigit().frame(width:64)
                }
            }
            Text("Mediana di 3 prove per modalità · CPU 3,84 token/s · Metal 7,75 token/s").bold()
            Text("La velocità include il prompt. Il tempo totale include anche il caricamento del modello. Il picco RSS riguarda il processo.").font(.caption)
        }.padding(24).frame(width:660)
    }
}
