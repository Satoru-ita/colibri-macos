import SwiftUI
import SwiftMath

struct Formula:NSViewRepresentable {
    let source:String
    func makeNSView(context:Context)->MTMathUILabel { MTMathUILabel() }
    func updateNSView(_ label:MTMathUILabel,context:Context) {
        label.fontSize = 19
        label.textColor = .labelColor
        label.latex = source
        label.invalidateIntrinsicContentSize()
    }
    func sizeThatFits(_ proposal:ProposedViewSize,nsView:MTMathUILabel,context:Context)->CGSize? {
        guard let width = proposal.width,width.isFinite,width > 0 else {return nil}
        nsView.preferredMaxLayoutWidth = width
        return nsView.sizeThatFits(CGSize(width:width,height:.greatestFiniteMagnitude))
    }
}
struct Fragment {
    var kind:String
    var value:String
    static func parse(_ text:String)->[Fragment] {
        let pattern = #"(?s)```[^\n]*\n.*?(?:```|\z)|\$\$.+?\$\$|\\\[.+?\\\]|\\\(.+?\\\)|(?<![\\$])\$[^$\n]+\$"#
        guard let re = try? NSRegularExpression(pattern:pattern) else {return [Fragment(kind:"text",value:text)]}
        let src = text as NSString
        var parts = [Fragment](),pos = 0
        for match in re.matches(in:text,range:NSRange(location:0,length:src.length)) {
            let r = match.range
            if r.location>pos {parts.append(Fragment(kind:"text",value:src.substring(with:NSRange(location:pos,length:r.location-pos))))}
            let token = src.substring(with:r)
            if token.hasPrefix("```") {
                let lines = token.dropFirst(3).split(separator:"\n",maxSplits:1,omittingEmptySubsequences:false)
                let lang = String(lines.first ?? "").trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
                let code = String(lines.last ?? "")
                parts.append(Fragment(kind:["html","css","js","javascript"].contains(lang) ? lang:"code",value:code.hasSuffix("```") ? String(code.dropLast(3)):code))
            } else {
                let n = token.hasPrefix("$") && !token.hasPrefix("$$") ? 1:2
                parts.append(Fragment(kind:"math",value:String(token.dropFirst(n).dropLast(n))))
            }
            pos = NSMaxRange(r)
        }
        if pos<src.length {parts.append(Fragment(kind:"text",value:src.substring(from:pos)))}
        return parts
    }
}
struct RichMessage:View {
    let text:String
    var body:some View {
        let parts = Fragment.parse(text)
        VStack(alignment:.leading,spacing:6) {
            ForEach(parts.indices,id:\.self){i in
                let p = parts[i]
                switch p.kind {
                case "math":Formula(source:p.value).fixedSize(horizontal:false,vertical:true).contextMenu{Button("Copia LaTeX"){copyText(p.value)}}
                case "code","html","css","js","javascript":CodeCard(part:p,parts:parts)
                default:Text((try? AttributedString(markdown:p.value,options:.init(interpretedSyntax:.inlineOnlyPreservingWhitespace))) ?? AttributedString(p.value)).lineSpacing(4)
                }
            }
        }
    }
}
func copyText(_ value:String){NSPasteboard.general.clearContents();NSPasteboard.general.setString(value,forType:.string)}
struct CodeCard:View {
    let part:Fragment
    let parts:[Fragment]
    @LocalState var studio = false
    @LocalState var preview = false
    var body:some View {
        VStack(alignment:.leading) {
            HStack {
                Text(part.kind.uppercased()).font(.caption.bold())
                Spacer()
                if part.kind=="html" {Toggle("Anteprima",isOn:$preview).toggleStyle(.button)}
                if part.kind != "code" {Button("Interattiva"){studio = true}}
                Button("Copia codice"){copyText(part.value)}
            }
            if preview {HTMLPreview(html:part.value)}
            else {ScrollView(.horizontal){Text(part.value).font(.system(.body,design:.monospaced))}}
        }.padding().background(.quaternary,in:RoundedRectangle(cornerRadius:12))
        .sheet(isPresented:$studio){
            Studio(html:part.kind=="html" ? part.value:parts.first{$0.kind=="html"}?.value ?? "",css:parts.filter{$0.kind=="css"}.map{$0.value}.joined(separator:"\n"),js:parts.filter{["js","javascript"].contains($0.kind)}.map{$0.value}.joined(separator:"\n"))
        }
    }
}
struct HTMLPreview:View {
    let html:String
    static func render(_ source:String)->AttributedString {
        guard !source.localizedCaseInsensitiveContains("<!ENTITY"),
              let doc = try? XMLDocument(xmlString:source,options:[.documentTidyHTML,.nodeLoadExternalEntitiesNever]),
              let root = doc.rootElement() else {return AttributedString("Documento HTML non valido")}
        var output = AttributedString()
        func visit(_ node:XMLNode,_ font:Font,_ level:Int) {
            guard level<80 else {return}
            if node.kind == .text {
                var chunk = AttributedString(node.stringValue ?? "")
                chunk.font = font;output += chunk;return
            }
            let tag = node.name?.lowercased() ?? ""
            if ["head","script","style","iframe","object","template","noscript"].contains(tag){return}
            var style = font
            switch tag {
            case "h1":style = .largeTitle.bold()
            case "h2":style = .title2.bold()
            case "h3","h4","th","strong","b":style = font.bold()
            case "i","em":style = font.italic()
            case "pre","code":style = .system(.body,design:.monospaced)
            case "li":output += AttributedString("• ")
            case "img":output += AttributedString((node as? XMLElement)?.attribute(forName:"alt")?.stringValue ?? "[immagine]")
            default:break
            }
            for child in node.children ?? [] {visit(child,style,level+1)}
            if ["p","br","h1","h2","h3","div","section","li","tr","pre","blockquote","hr"].contains(tag){output += AttributedString("\n")}
            if ["td","th"].contains(tag){output += AttributedString("\t")}
        }
        visit(root,.body,0)
        return output
    }
    var body:some View {
        Text(Self.render(html)).frame(maxWidth:.infinity,alignment:.leading).padding().background(.background,in:RoundedRectangle(cornerRadius:10))
        Text("Anteprima statica · senza script, CSS o contenuti remoti").font(.caption).foregroundStyle(.secondary)
    }
}
