import AppKit
import IOKit

final class Hardware {
    private typealias Create = @convention(c) (CFAllocator?,io_service_t)->UnsafeRawPointer?
    private typealias Transfer = @convention(c) (UnsafeRawPointer,UInt32,UInt32,UnsafeMutableRawPointer,UInt32)->Int32
    private typealias Get = @convention(c) (UInt32,UnsafeMutablePointer<Float>)->Int32
    private typealias SetValue = @convention(c) (UInt32,Float)->Int32
    private let io = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit",RTLD_NOW)
    private let ds = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices",RTLD_NOW)
    let id: UInt32
    let builtIn: Bool
    private var av: UnsafeRawPointer?
    init(_ id: UInt32, single: Bool) {
        self.id = id
        builtIn = CGDisplayIsBuiltin(id) != 0
        guard !builtIn, single, CGDisplayVendorNumber(id) == 4268, CGDisplayModelNumber(id) == 53685,
              let io, let fn = dlsym(io,"IOAVServiceCreateWithService") else { return }
        var it: io_iterator_t = 0
        guard IOServiceGetMatchingServices(0,IOServiceMatching("DCPAVServiceProxy"),&it) == 0 else { return }
        defer { IOObjectRelease(it) }
        var found = false
        while case let s = IOIteratorNext(it), s != 0 {
            defer { IOObjectRelease(s) }
            guard IORegistryEntryCreateCFProperty(s,"Location" as CFString,nil,0)?.takeRetainedValue() as? String == "External" else {continue}
            if found { releaseAV(); return }
            found = true
            av = unsafeBitCast(fn,to:Create.self)(nil,s)
        }
    }
    private func releaseAV() {
        if let av { Unmanaged<AnyObject>.fromOpaque(av).release() }
        av = nil
    }
    deinit {
        releaseAV()
        if let io { dlclose(io) }
        if let ds { dlclose(ds) }
    }
    private func send(_ payload: [UInt8]) -> Bool {
        guard let av, let io, let f = dlsym(io,"IOAVServiceWriteI2C") else { return false }
        var data = payload + [payload.reduce(UInt8(0x3f), ^)]
        let count = UInt32(data.count)
        return unsafeBitCast(f,to:Transfer.self)(av,0x37,0x51,&data,count) == 0
    }
    func read() -> Int? {
        if builtIn {
            guard let ds, let f = dlsym(ds,"DisplayServicesGetBrightness") else { return nil }
            var v: Float = 0
            guard unsafeBitCast(f,to:Get.self)(id,&v) == 0, (0...1).contains(v) else { return nil }
            return Int((v*100).rounded())
        }
        guard let av, let io, let f = dlsym(io,"IOAVServiceReadI2C") else {return nil}
        for _ in 0..<3 {
            guard send([0x82,1,16]) else {continue}
            usleep(80000)
            var r = [UInt8](repeating:0,count:11)
            if unsafeBitCast(f,to:Transfer.self)(av,0x37,0,&r,11) == 0,
               r.prefix(5).elementsEqual([110,136,2,0,16]), r[6]==0, r[7]==100, r[8]==0, r[9]<=100,
               r.reduce(UInt8(0x50),^) == 0 { return Int(r[9]) }
            usleep(100000)
        }
        return nil
    }
    func write(_ percent: Int) -> Bool {
        guard (0...100).contains(percent) else {return false}
        if builtIn {
            guard let ds, let f = dlsym(ds,"DisplayServicesSetBrightness") else {return false}
            return unsafeBitCast(f,to:SetValue.self)(id,Float(percent)/100) == 0
        }
        return send([0x84,3,16,0,UInt8(percent)])
    }
}
