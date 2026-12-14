import SwiftUI
import AppKit

@MainActor final class Renderer:ObservableObject {
    @Published var image:NSImage?
    @Published var console = ""
    @Published var issue = ""
    private var child:Process?
    private var writer:FileHandle?
    private let queue = DispatchQueue(label:"colibri.preview.input")
    private var token = UUID()
    func launch(_ html:String,width:Int,height:Int) {
        stop()
        issue = ""; console = ""
        let p = Process(),input = Pipe(),output = Pipe(),id = token
        p.executableURL = resources.appendingPathComponent("python/bin/python3")
        p.arguments = ["-IBu",resources.appendingPathComponent("preview.py").path]
        p.standardInput = input
        p.standardOutput = output
        p.standardError = FileHandle.nullDevice
        do {try p.run()} catch {issue = error.localizedDescription;return}
        child = p
        writer = input.fileHandleForWriting
        _ = fcntl(input.fileHandleForWriting.fileDescriptor,F_SETNOSIGPIPE,1)
        transmit(["width":width,"height":height,"html":html])
        DispatchQueue.global(qos:.userInitiated).async { [weak self] in
            var buffer = Data()
            while true {
                let part = output.fileHandleForReading.availableData
                if part.isEmpty {break}
                buffer.append(part)
                while let n = buffer.firstIndex(of:10) {
                    let line = Data(buffer[..<n])
                    buffer.removeSubrange(...n)
                    guard let event = try? JSONSerialization.jsonObject(with:line) as? Object else {continue}
                    let data = (event["frame"] as? String).flatMap{Data(base64Encoded:$0)}
                    let message = event["console"] as? String, problem = event["error"] as? String
                    DispatchQueue.main.async { [weak self] in
                        guard let self,self.token==id else {return}
                        if let data {self.image = NSImage(data:data)}
                        if let message {self.console = String((self.console+message+"\n").suffix(6000))}
                        if let problem {self.issue = problem}
                    }
                }
            }
            DispatchQueue.main.async { [weak self] in
                guard let self,self.token==id,self.issue.isEmpty else {return}
                self.writer = nil
                self.issue = "Anteprima terminata. Premi Esegui per riavviarla."
            }
        }
    }
    func transmit(_ object:Object) {
        guard let writer,var data = try? JSONSerialization.data(withJSONObject:object) else {return}
        data.append(10)
        let bytes = data
        queue.async {try? writer.write(contentsOf:bytes)}
    }
    func input(_ kind:String,_ params:Object) {transmit(["type":kind,"params":params])}
    func stop(){
        token = UUID()
        image = nil
        guard let p = child else {return}
        DispatchQueue.main.asyncAfter(deadline:.now()+2){if p.isRunning {p.terminate()}}
        if let writer {queue.async{try? writer.close()}}
        child = nil; writer = nil
    }
}
final class PreviewCanvas:NSView {
    weak var renderer:Renderer?
    var picture:NSImage? {didSet {needsDisplay = true}}
    override var acceptsFirstResponder:Bool {true}
    override func draw(_ dirtyRect:NSRect) {picture?.draw(in:bounds)}
    override func updateTrackingAreas(){
        super.updateTrackingAreas()
        trackingAreas.forEach{removeTrackingArea($0)}
        addTrackingArea(NSTrackingArea(rect:bounds,options:[.activeInKeyWindow,.mouseMoved,.inVisibleRect],owner:self))
    }
    func pointer(_ e:NSEvent,_ kind:String,_ down:Bool=false){
        guard let size = picture?.size,bounds.width>0,bounds.height>0 else {return}
        let pt = convert(e.locationInWindow,from:nil)
        var params:Object = ["type":kind,"x":pt.x*size.width/bounds.width,"y":(bounds.height-pt.y)*size.height/bounds.height,"buttons":down ? 1:0]
        if kind=="mouseWheel" {params["deltaX"] = -e.scrollingDeltaX;params["deltaY"] = -e.scrollingDeltaY}
        else if kind != "mouseMoved" {params["button"]="left";params["clickCount"]=e.clickCount}
        renderer?.input("dispatchMouseEvent",params)
    }
    override func mouseDown(with event:NSEvent){window?.makeFirstResponder(self);pointer(event,"mousePressed",true)}
    override func mouseUp(with event:NSEvent){pointer(event,"mouseReleased")}
    override func mouseDragged(with event:NSEvent){pointer(event,"mouseMoved",true)}
    override func mouseMoved(with event:NSEvent){pointer(event,"mouseMoved")}
    override func scrollWheel(with event:NSEvent){pointer(event,"mouseWheel")}
    override func performKeyEquivalent(with event:NSEvent)->Bool {
        if window?.firstResponder === self,event.modifierFlags.contains(.command),event.charactersIgnoringModifiers=="v",let text = NSPasteboard.general.string(forType:.string) {
            renderer?.input("insertText",["text":text]);return true
        }
        return super.performKeyEquivalent(with:event)
    }
    override func keyDown(with event:NSEvent){key(event,false)}
    override func keyUp(with event:NSEvent){key(event,true)}
    func key(_ event:NSEvent,_ up:Bool){
        let flags = event.modifierFlags
        let keys:[UInt16:(String,Int)] = [36:("Enter",13),48:("Tab",9),51:("Backspace",8),53:("Escape",27),117:("Delete",46),123:("ArrowLeft",37),124:("ArrowRight",39),125:("ArrowDown",40),126:("ArrowUp",38),115:("Home",36),119:("End",35)]
        let chars = event.characters ?? ""
        let mapped = keys[event.keyCode]
        let code = mapped?.1 ?? Int(chars.uppercased().utf16.first ?? 0)
        let modifiers = (flags.contains(.shift) ? 8:0)+(flags.contains(.option) ? 1:0)+(flags.contains(.control) ? 2:0)+(flags.contains(.command) ? 4:0)
        var p:Object = ["type":up ? "keyUp":"keyDown","key":mapped?.0 ?? chars,"windowsVirtualKeyCode":code,"modifiers":modifiers]
        if !up && (mapped == nil || code==13) {p["text"] = chars}
        renderer?.input("dispatchKeyEvent",p)
    }
}
struct CanvasHost:NSViewRepresentable {
    @ObservedObject var renderer:Renderer
    func makeNSView(context:Context)->PreviewCanvas {let v = PreviewCanvas();v.renderer = renderer;return v}
    func updateNSView(_ view:PreviewCanvas,context:Context){view.picture = renderer.image}
}
struct Studio:View {
    @Environment(\.dismiss) var dismiss
    @StateObject var renderer = Renderer()
    @LocalState var html:String
    @LocalState var css:String
    @LocalState var js:String
    @LocalState var selected = "HTML"
    @LocalState var mobile = false
    @LocalState var started = false
    @LocalState var split = true
    init(html:String,css:String="",js:String=""){
        _html = LocalState(initialValue:html);_css = LocalState(initialValue:css);_js = LocalState(initialValue:js)
    }
    func run(){
        started = true
        renderer.launch(html+"<style>"+css+"</style><script>"+js+"</script>",width:mobile ? 390:980,height:mobile ? 780:680)
    }
    var body:some View {
        VStack(spacing:12) {
            HStack {
                Text("Anteprima interattiva").font(.title2.bold())
                Spacer()
                Toggle("Editor",isOn:$split).toggleStyle(.button)
                Toggle("Mobile",isOn:$mobile).toggleStyle(.button).onChange(of:mobile){_,_ in if renderer.image != nil {run()}}
                Button("Esegui",action:run).buttonStyle(.borderedProminent).keyboardShortcut(.return,modifiers:.command)
                Button("Ferma"){renderer.stop();started = false}
                Button("Chiudi"){dismiss()}
            }
            HStack {
                if split {
                    VStack {
                        Picker("",selection:$selected){ForEach(["HTML","CSS","JS"],id:\.self){Text($0)}}.pickerStyle(.segmented)
                        TextEditor(text:selected=="HTML" ? $html:selected=="CSS" ? $css:$js).font(.system(.body,design:.monospaced)).disableAutocorrection(true)
                        Button("Copia sorgente"){copyText(html+"<style>"+css+"</style><script>"+js+"</script>")}
                    }.frame(width:300)
                }
                ZStack {
                    Color.black.opacity(0.06)
                    if renderer.image != nil {CanvasHost(renderer:renderer).aspectRatio(mobile ? 0.5:980.0/680,contentMode:.fit)}
                    else if started && renderer.issue.isEmpty {ProgressView("Avvio di Chromium…")}
                    else {Text(renderer.issue.isEmpty ? "Premi Esegui per avviare JavaScript":"Anteprima non disponibile")}
                }.clipped()
            }
            if !renderer.issue.isEmpty {Text(renderer.issue).foregroundStyle(.orange)}
            if !renderer.console.isEmpty {ScrollView {Text(renderer.console).font(.system(.caption,design:.monospaced)).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)}.frame(height:65)}
            Text("Chromium · Profilo temporaneo · Usa risorse incorporate. Gli script partono con Esegui.").font(.caption).foregroundStyle(.secondary)
        }.padding(18).frame(width:min(1100,(NSScreen.main?.visibleFrame.width ?? 1200)-80),height:min(740,(NSScreen.main?.visibleFrame.height ?? 850)-100))
        .onDisappear{renderer.stop()}
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.willTerminateNotification)){_ in renderer.stop()}
    }
}
