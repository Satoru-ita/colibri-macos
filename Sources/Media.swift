import SwiftUI
import PDFKit
typealias Object = [String:Any]
func request(_ route:String,_ body:Object? = nil,file:URL? = nil) async throws -> Object {
    guard let url = URL(string:web+route) else {throw URLError(.badURL)}
    var req = URLRequest(url:url)
    req.timeoutInterval = 900
    req.setValue("1",forHTTPHeaderField:"X-Colibri-UI")
    if let file {
        req.httpMethod = "POST"
        req.setValue("application/octet-stream",forHTTPHeaderField:"Content-Type")
        req.setValue(file.lastPathComponent.addingPercentEncoding(withAllowedCharacters:.alphanumerics),forHTTPHeaderField:"X-File-Name")
        req.httpBody = try Data(contentsOf:file)
    } else if let body {
        req.httpMethod = "POST"
        req.setValue("application/json",forHTTPHeaderField:"Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject:body)
    }
    let (data,response) = try await URLSession.shared.data(for:req)
    guard let status = response as? HTTPURLResponse,(200..<300).contains(status.statusCode) else {
        throw NSError(domain:"Colibri",code:1,userInfo:[NSLocalizedDescriptionKey:String(decoding:data.prefix(1500),as:UTF8.self)])
    }
    let json = try JSONSerialization.jsonObject(with:data)
    return json as? Object ?? ["data":json]
}
func draw(_ question:Message) async throws ->Message {
    var body:Object = ["model":"local","prompt":question.content,"n":1,"response_format":"b64_json"]
    let photo = question.images?.first
    body["image"] = photo
    let result = try await request(photo == nil ? "/v1/images/generations":"/v1/images/edits",body)
    guard let b64 = (result["data"] as? [Object])?.first?["b64_json"] as? String else {throw URLError(.cannotDecodeContentData)}
    return Message(role:"assistant",content:"",stats:"PNG",images:["data:image/png;base64,"+b64])
}
struct PhotoView:View {
    let uri:String
    var body:some View {
        if let part = uri.split(separator:",").last,let data = Data(base64Encoded:String(part)),let image = NSImage(data:data) {
            Image(nsImage:image).resizable().scaledToFit().frame(maxHeight:340)
            Button("Salva immagine"){
                let panel = NSSavePanel()
                panel.nameFieldStringValue = uri.hasPrefix("data:image/png") ? "Colibri.png":"Colibri.jpg"
                if panel.runModal() == .OK,let url = panel.url {
                    do {try data.write(to:url,options:.atomic)} catch {NSApp.presentError(error)}
                }
            }
        }
    }
}
extension Workspace {
    var offline:some View {ContentUnavailableView("Motore fermo",systemImage:"power",description:Text("Avvia un modello per usare i servizi locali."))}
    func attach(){
        guard let path = choose(false) else {return}
        attachURL(URL(fileURLWithPath:path))
    }
    func attachURL(_ url:URL){
        let target = chat.id
        Task {
            do {
                guard (try url.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0) <= 80000000 else {throw URLError(.dataLengthExceedsMaximum)}
                if url.pathExtension.lowercased()=="pdf",let pdf = PDFDocument(url:url) {
                    var text = ""
                    for i in 0..<pdf.pageCount {
                        guard let p = pdf.page(at:i) else {continue}
                        if let s = p.string,!s.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {text += s+"\n"}
                        else if photos.count<6 {try appendImage(p.thumbnail(of:NSSize(width:1024,height:1280),for:.mediaBox))}
                    }
                    draft += "\n"+url.lastPathComponent+"\n"+text
                } else if let image = NSImage(contentsOf:url) {try appendImage(image)}
                else {
                    let result = try await request("/doc/extract",file:url)
                    if chat.id == target {draft += "\n"+url.lastPathComponent+"\n"+(result["text"] as? String ?? "")}
                }
            } catch {self.error = error.localizedDescription}
        }
    }
    func appendImage(_ image:NSImage) throws {
        let factor = min(1,1280/max(image.size.width,image.size.height))
        let size = NSSize(width:image.size.width*factor,height:image.size.height*factor)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:max(1,Int(size.width)),pixelsHigh:max(1,Int(size.height)),bitsPerSample:8,samplesPerPixel:3,hasAlpha:false,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0),let context = NSGraphicsContext(bitmapImageRep:rep) else {throw URLError(.cannotDecodeContentData)}
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        image.draw(in:NSRect(origin:.zero,size:size))
        NSGraphicsContext.restoreGraphicsState()
        guard let data = rep.representation(using:.jpeg,properties:[.compressionFactor:0.85]) else {throw URLError(.cannotDecodeContentData)}
        photos.append("data:image/jpeg;base64,"+data.base64EncodedString())
    }
}
