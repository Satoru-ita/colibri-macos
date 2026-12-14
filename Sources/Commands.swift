import SwiftUI
struct Option:Decodable {
    let name,help:String
    let flag,multiple,repeatable:Bool
    let choices:[String]
}
let schema = (try? JSONDecoder().decode([String:[Option]].self,from:Data(contentsOf:resources.appendingPathComponent("commands.json")))) ?? [:]
struct CommandForm:View {
    let command:String
    @Binding var args:String
    @Environment(\.dismiss) var dismiss
    @LocalState var values:[String:String] = [:]
    @LocalState var filter = ""
    var options:[Option] {schema[command] ?? []}
    var body:some View {
        VStack {
            HStack {Text("coli "+command).font(.title2.bold()); Spacer();TextField("Filtra opzioni",text:$filter).frame(width:220)}
            Form {
                ForEach(options.filter{filter.isEmpty || ($0.name+$0.help).localizedCaseInsensitiveContains(filter)},id:\.name){o in
                    VStack(alignment:.leading){
                        if o.flag {
                            Toggle(o.name,isOn:Binding(get:{values[o.name]=="1"},set:{values[o.name]=$0 ? "1":""}))
                        } else if !o.choices.isEmpty {
                            Picker(o.name,selection:Binding(get:{values[o.name] ?? ""},set:{values[o.name]=$0})){
                                Text("Automatico").tag("")
                                ForEach(o.choices,id:\.self){Text($0)}
                            }
                        } else {
                            TextField(o.name+(o.multiple ? " · separa con |":""),text:Binding(get:{values[o.name] ?? ""},set:{values[o.name]=$0}))
                        }
                        if !o.help.isEmpty {Text(o.help).font(.caption).foregroundStyle(.secondary)}
                    }
                }
            }.formStyle(.grouped)
            HStack {
                Button("Annulla"){dismiss()}; Spacer()
                Button("Prepara argomenti"){
                    var lines = [String]()
                    for o in options {
                        guard let v = values[o.name],!v.isEmpty else {continue}
                        let prefix = o.name.hasPrefix("-") ? [o.name]:[]
                        let items = o.multiple ? v.components(separatedBy:"|"):[v]
                        if o.repeatable {for item in items {lines += prefix+[item]}}
                        else {lines += prefix; if !o.flag {lines += items}}
                    }
                    args = lines.joined(separator:"\n"); dismiss()
                }.buttonStyle(.borderedProminent)
            }
        }.padding().frame(width:680,height:530)
    }
}
