import SwiftUI

struct Editor: View {
    @ObservedObject var panel:Panel
    @State private var draft:Double?
    var body:some View {
        VStack(alignment:.leading,spacing:15) {
            if let v = panel.current {
                HStack {
                    Label(panel.hw.builtIn ? "MacBook brightness" : "Dell brightness · DDC/CI",systemImage:"sun.max.fill")
                    Spacer()
                    Text("\(Int(draft ?? Double(v)))%").font(.title2.monospacedDigit().weight(.medium))
                }
                Slider(value:Binding(get:{draft ?? Double(v)},set:{draft = $0}),in:5...100,step:1,onEditingChanged:{ editing in
                    if !editing, let next = draft { panel.manual(Int(next));draft = nil }
                })
                if panel.failed {Text("Display not responding. Refresh the display list.").foregroundStyle(.orange)}
                Divider()
                Toggle("Auto-dim when idle",isOn:$panel.profile.enabled).toggleStyle(.switch).font(.headline)
                VStack(spacing:12) {
                    ForEach(0..<3,id:\.self) { i in
                        HStack(spacing:10) {
                            Stepper("\(panel.profile.minutes[i]) min",value:$panel.profile.minutes[i],in:range(i)).frame(width:94)
                            Slider(value:Binding(get:{Double(panel.profile.limits[i])},set:{panel.profile.limits[i] = Int($0)}),in:5...100,step:1)
                            Text("\(panel.profile.limits[i])%").frame(width:44,alignment:.trailing)
                        }.monospacedDigit()
                    }
                    Divider()
                    Stepper("Fade over \(panel.profile.fade) s",value:$panel.profile.fade,in:1...60)
                }.padding(14).background(.primary.opacity(0.05),in:RoundedRectangle(cornerRadius:14))
                Text("Each step limits brightness after the time shown. Move the pointer or press a key to restore your previous brightness.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            } else {
                Text("Brightness control unavailable. Make sure DDC/CI is on and the Dell S3225QC is your only external display.").fixedSize(horizontal:false,vertical:true)
            }
        }
    }
    func range(_ i:Int) -> ClosedRange<Int> {
        let m = panel.profile.minutes
        return (i == 0 ? 1 : m[i-1]+1)...(i == 2 ? 240 : m[i+1]-1)
    }
}

struct Content: View {
    @ObservedObject var model:Controller
    @State private var selected = ""
    var body:some View {
        VStack(alignment:.leading,spacing:16) {
            HStack {
                Image(systemName:"sun.horizon.fill").font(.title).foregroundStyle(.orange)
                Text("Dimly").font(.title2.bold())
                Spacer()
                if model.paused {
                    Button("Resume"){model.pauseUntil = .distantPast}
                } else {
                    Menu {
                        ForEach([15,30,60,120],id:\.self){ min in
                            Button("For \(min) min"){model.pauseUntil = Date().addingTimeInterval(Double(min*60));model.restore()}
                        }
                    } label:{Label("Pause",systemImage:"pause.circle")}.fixedSize()
                }
                Button {model.reload()} label:{Image(systemName:"arrow.clockwise")}.buttonStyle(.plain).help("Refresh displays")
            }
            if let active = model.panels.first(where:{$0.id==selected}) ?? model.panels.first {
                Picker("Display",selection:Binding(get:{active.id},set:{selected = $0})) {
                    ForEach(model.panels){ p in Text(p.name).tag(p.id) }
                }.labelsHidden().pickerStyle(.segmented)
                Editor(panel:active).id(active.id)
            }
            Divider()
            HStack {
                Toggle("Open at login",isOn:Binding(get:{model.login},set:{_ in model.toggleLogin()}))
                Spacer()
                Button("Quit Dimly"){NSApp.terminate(nil)}.buttonStyle(.plain).foregroundStyle(.secondary)
            }
            if !model.loginError.isEmpty {Text(model.loginError).font(.caption)}
        }.padding(20).frame(width:390).tint(.teal)
    }
}
final class Delegate:NSObject,NSApplicationDelegate {
    let model = Controller()
    let pop = NSPopover()
    var item:NSStatusItem!
    func applicationDidFinishLaunching(_ notification: Notification) {
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier:"local.solovyev.Dimly")
        if apps.count > 1 {NSApp.terminate(nil);return}
        model.start()
        item = NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName:"sun.horizon.fill",accessibilityDescription:"Dimly")
        item.button?.target = self
        item.button?.action = #selector(toggle)
        item.button?.toolTip = "Dimly"
        pop.behavior = .transient
        let host = NSHostingController(rootView:Content(model:model))
        host.sizingOptions = [.preferredContentSize]
        pop.contentViewController = host
        if CommandLine.arguments.contains("--show") {toggle()}
    }
    @objc func toggle() {
        if pop.isShown {pop.performClose(nil)}
        else if let button = item.button {
            NSApp.activate(ignoringOtherApps:true)
            pop.show(relativeTo:button.bounds,of:button,preferredEdge:.minY)
        }
    }
    func applicationWillTerminate(_ notification:Notification) {model.restore()}
}

@main struct Dimly {
    static func main() {
        let app = NSApplication.shared
        if CommandLine.arguments.contains("--probe") {
            let model = Controller()
            model.reload()
            for p in model.panels {
                print(p.name,p.current as Any)
                if !p.hw.builtIn, let v = p.current, v >= 10 {
                    let ok = p.hw.write(v-1)
                    usleep(350000)
                    let actual = p.hw.read()
                    for _ in 0..<3 {
                        _ = p.hw.write(v)
                        usleep(350000)
                        if p.hw.read()==v {break}
                    }
                    print("write",ok,"observed",actual as Any,"restored",p.hw.read() as Any)
                }
            }
            return
        }
        let delegate = Delegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate){app.run()}
    }
}
