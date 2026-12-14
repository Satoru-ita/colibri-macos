import Metal
import SwiftUI

struct Hardware {
    static let current = Hardware()
    let gpu = MTLCreateSystemDefaultDevice()
    let ram = Int(ProcessInfo.processInfo.physicalMemory >> 30)
    let cores = ProcessInfo.processInfo.processorCount
    let performance:Int = {
        var count:Int32 = 0
        var size = MemoryLayout.size(ofValue:count)
        return sysctlbyname("hw.perflevel0.physicalcpu",&count,&size,nil,0)==0 ? max(1,Int(count)):2
    }()
    let cpu:String = {
        var data = [CChar](repeating:0,count:256)
        var size = data.count
        return sysctlbyname("machdep.cpu.brand_string",&data,&size,nil,0)==0 ? String(cString:data):"Mac"
    }()
    var maxSlots:Int {plan.slots}
    func check() -> String {
        guard let gpu,let queue = gpu.makeCommandQueue(),let cmd = queue.makeCommandBuffer(),
              let buf = gpu.makeBuffer(length:4096,options:.storageModeShared),
              let encoder = cmd.makeBlitCommandEncoder() else {return "Metal non disponibile"}
        encoder.fill(buffer:buf,range:0..<4096,value:73)
        encoder.endEncoding()
        cmd.commit()
        cmd.waitUntilCompleted()
        return cmd.status == .completed && buf.contents().load(as:UInt8.self)==73 ? "Scrittura Metal verificata" : "Verifica Metal fallita"
    }
}

// Calculated on the host. Never persist machine-specific values in workspace.json.
struct MachinePlan {
    let slots, threads, cacheMB, rows, context:Int
    init(ram:Int, performance:Int, unified:Bool) {
        slots = !unified || ram < 12 ? 1 : ram < 16 ? 2 : 6
        threads = max(1,min(performance,ram >= 64 ? 12 : ram >= 32 ? 8 : 4))
        cacheMB = ram < 16 ? 512 : ram < 32 ? 1024 : ram < 64 ? 2048 : ram < 96 ? 4096 : 8192
        rows = ram < 16 ? 1024 : 2048
        context = ram < 12 ? 8192 : ram < 32 ? 16384 : ram < 64 ? 32768 : 65536
    }
}
extension Hardware {
    var plan:MachinePlan {
        MachinePlan(ram:ram,performance:performance,unified:gpu?.hasUnifiedMemory == true)
    }
}
