import SwiftUI
import ServiceManagement

final class Panel: ObservableObject, Identifiable {
    let id: String
    let name: String
    let hw: Hardware
    @Published var profile: Profile {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(profile),forKey:id) }
    }
    @Published var current: Int?
    @Published var failed = false
    private var original: Int?
    private var start = 0
    private var end = -1
    private var since = 0.0
    private var lastCheck = 0.0
    var dimmed: Bool { original != nil }
    init(_ screen:NSScreen, single:Bool) {
        let number = (screen.deviceDescription[.init("NSScreenNumber")] as! NSNumber).uint32Value
        hw = Hardware(number,single:single)
        id = hw.builtIn ? "internal" : "panel-\(CGDisplayVendorNumber(number))-\(CGDisplayModelNumber(number))-\(CGDisplaySerialNumber(number))"
        name = hw.builtIn ? "MacBook Pro" : screen.localizedName
        profile = UserDefaults.standard.data(forKey:id).flatMap{try? JSONDecoder().decode(Profile.self,from:$0)} ?? Profile()
        current = hw.read()
    }
    func update(_ v:Int) {
        if hw.write(v) { current = v; failed = false }
        else { failed = true }
    }
    func manual(_ v:Int) {
        original = nil
        end = -1
        update(v)
    }
    func restore() {
        guard let v = original else {return}
        update(v)
        if !failed { original = nil; end = -1 }
    }
    func tick(idle:Double,paused:Bool) {
        guard let value = current else {return}
        let now = ProcessInfo.processInfo.systemUptime
        if original == nil && now-lastCheck > 12 {
            lastCheck = now
            if let v = hw.read(), v != value { current = v; return }
        }
        let base = original ?? value
        let target = profile.target(idle,baseline:base,paused:paused)
        if target == base { restore(); return }
        if failed { return }
        if end != target {
            if original == nil {
                guard let actual = hw.read() else {failed = true;return}
                if actual != value {current = actual;return}
                original = actual
            }
            start = value
            end = target
            since = now
        }
        let fraction = min(1,(now-since)/Double(max(1,profile.fade)))
        let next = start + Int((Double(end-start)*fraction).rounded())
        if value != next {update(next)}
    }
}

final class Controller: NSObject, ObservableObject {
    @Published var panels = [Panel]()
    @Published var pauseUntil = Date.distantPast
    @Published var idle = 0
    @Published var loginError = ""
    @Published var login = SMAppService.mainApp.status == .enabled
    var paused:Bool {pauseUntil > Date()}
    private var timer:Timer?
    private var reloadTask:DispatchWorkItem?
    private var sleeping = false
    func start() {
        reload()
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self,selector:#selector(sleep),name:NSWorkspace.screensDidSleepNotification,object:nil)
        center.addObserver(self,selector:#selector(changed),name:NSWorkspace.screensDidWakeNotification,object:nil)
        NotificationCenter.default.addObserver(self,selector:#selector(changed),name:NSApplication.didChangeScreenParametersNotification,object:nil)
        timer = Timer(timeInterval:0.25,repeats:true){[weak self] _ in self?.tick()}
        RunLoop.main.add(timer!,forMode:.common)
    }
    @objc func sleep() { sleeping = true; restore() }
    @objc func changed() {
        sleeping = true
        reloadTask?.cancel()
        let task = DispatchWorkItem { [weak self] in self?.reload() }
        reloadTask = task
        DispatchQueue.main.asyncAfter(deadline:.now()+1.5, execute:task)
    }
    func restore() {panels.forEach{$0.restore()}}
    func reload() {
        restore()
        let screens = NSScreen.screens
        let single = screens.filter{CGDisplayIsBuiltin(($0.deviceDescription[.init("NSScreenNumber")] as! NSNumber).uint32Value)==0}.count == 1
        panels = screens.map{ Panel($0,single:single) }.sorted{ !$0.hw.builtIn && $1.hw.builtIn }
        sleeping = false
    }
    func tick() {
        if sleeping {return}
        let events: [CGEventType] = [.mouseMoved,.leftMouseDown,.rightMouseDown,.keyDown,.scrollWheel,.leftMouseDragged,.flagsChanged,.otherMouseDown,.rightMouseDragged]
        let seconds = events.map{CGEventSource.secondsSinceLastEventType(.combinedSessionState,eventType:$0)}.min() ?? 0
        if seconds.isFinite && seconds >= 0 && seconds < 1e8 {
            if idle != Int(seconds) { idle = Int(seconds) }
            panels.forEach{$0.tick(idle:seconds,paused:paused)}
        }
    }
    func toggleLogin() {
        do {
            if login {try SMAppService.mainApp.unregister()}
            else {try SMAppService.mainApp.register()}
            loginError = SMAppService.mainApp.status == .requiresApproval ? "Allow Dimly to open at login in System Settings." : ""
        } catch {loginError = error.localizedDescription}
        login = SMAppService.mainApp.status == .enabled
    }
}
