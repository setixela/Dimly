import SwiftUI

enum Page: String, CaseIterable {
  case dimming = "Dimming"
  case picture = "Picture"
  case rules = "Rules"
  case usage = "Usage"
}

struct Content: View {
  @ObservedObject var model: Controller
  @ObservedObject var updates: Updates
  @AppStorage("screen") private var selected = ""
  @State var page: Page = .dimming
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      if let panel = model.panels.first(where: { $0.id == selected }) ?? model.panels.first {
        HStack(spacing: 10) {
          Menu {
            ForEach(model.panels) { p in
              Button {
                selected = p.id
                page = .dimming
                p.refresh()
              } label: {
                Label(
                  p.name,
                  systemImage: p.id == panel.id
                    ? "checkmark" : (p.hw.builtIn ? "laptopcomputer" : "display"))
              }
            }
          } label: {
            HStack(spacing: 7) {
              Image(systemName: panel.hw.builtIn ? "laptopcomputer" : "display")
              Text(panel.name).lineLimit(1).truncationMode(.tail)

            }.font(.system(size: 14, weight: .semibold))
          }.menuStyle(.borderlessButton).menuIndicator(.visible).tint(.primary).fixedSize().frame(
            maxWidth: 186, alignment: .leading
          ).help("Choose display")
          Spacer(minLength: 0)
          if model.paused {
            Button("Resume") { model.pauseUntil = .distantPast }.foregroundStyle(Color.ink)
              .buttonStyle(.plain).help(
                "Paused until " + model.pauseUntil.formatted(date: .omitted, time: .shortened))
          } else {
            Menu {
              ForEach([15, 30, 60, 120], id: \.self) { m in
                Button("Pause all for \(m) min") {
                  model.pauseUntil = Date().addingTimeInterval(Double(m * 60))
                  model.restore()
                }
              }
            } label: {
              Image(systemName: "pause.circle").frame(width: 21, height: 22)
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help(
              "Pause automation on all displays")
          }
          Menu {
            Button("Refresh displays") { model.reload() }
            Toggle(
              "Open at login",
              isOn: Binding(get: { model.login }, set: { _ in model.toggleLogin() }))
            Toggle(
              "Global shortcuts", isOn: Binding(get: { model.hotkeys }, set: { model.setKeys($0) }))
            if updates.available {
              Divider()
              Button("Check for Updates…") {
                NSApp.activate(ignoringOtherApps: true)
                updates.check()
              }
              Toggle(
                "Automatic updates",
                isOn: Binding(get: { updates.automatic }, set: { updates.setAutomatic($0) }))
            }
            Section("Control + Option") {
              Text("↑ ↓   Brightness under pointer")
              Text("← →   Monitor volume")
              Text("M   Mute monitor")
            }
            Divider()
            Button("Quit Dimly") { NSApp.terminate(nil) }.keyboardShortcut("q")
          } label: {
            Image(systemName: "gearshape").frame(width: 21, height: 22)
          }
          .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("Dimly settings")
        }.font(.system(size: 15)).tint(.primary)
        PanelView(panel: panel, page: $page).id(ObjectIdentifier(panel))
      } else {
        Button("Find displays") { model.reload() }
      }
      if !model.loginError.isEmpty {
        Text(model.loginError).fixedSize(horizontal: false, vertical: true)
      }
    }
    .padding(.horizontal, 15).padding(.vertical, 12)
    .frame(width: 336).font(.system(size: 12)).tint(Color.ink)
    .background(Color(nsColor: .windowBackgroundColor))
  }
}

struct PanelView: View {
  @ObservedObject var panel: Panel
  @Binding var page: Page
  @State private var naming = false
  @State private var name = ""
  @FocusState private var focused: Bool
  private var pages: [Page] { Page.allCases.filter { $0 != .picture || panel.hasPicture } }
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      if panel.current != nil {
        if panel.software {
          HStack {
            Text("Software dimming").foregroundStyle(Color.quiet)
              .help(
                "No hardware brightness response. This dims the image without changing the backlight."
              )
            Spacer()
            Button("Reset") { panel.set(.brightness, 100) }.buttonStyle(.plain)
          }
        }
        HardwareRow(panel: panel, control: .brightness)
        HardwareRow(panel: panel, control: .volume)
        presets
        if let error = panel.error {
          Button(error) { panel.refresh() }.buttonStyle(.plain).fixedSize(
            horizontal: false, vertical: true)
        }
        HStack(spacing: 0) {
          ForEach(pages, id: \.self) { tab in
            Button {
              page = tab
            } label: {
              Text(tab.rawValue).font(.system(size: 12, weight: page == tab ? .semibold : .medium))
                .foregroundStyle(page == tab ? Color.ink : Color.quiet)
                .frame(maxWidth: .infinity).frame(height: 28)
                .contentShape(Rectangle())
                .overlay(alignment: .bottom) {
                  if page == tab { Capsule().fill(Color.ink).frame(height: 2) }
                }
            }.buttonStyle(.plain).accessibilityAddTraits(page == tab ? .isSelected : [])
          }
        }.background(alignment: .bottom) { Divider() }
        switch pages.contains(page) ? page : .dimming {
        case .dimming: Dimming(panel: panel)
        case .picture: Picture(panel: panel)
        case .rules: RulesView(panel: panel)
        case .usage: Usage(panel: panel)
        }
      } else if panel.loading {
        HStack {
          ProgressView().controlSize(.small)
          Text("Reading display…")
        }.frame(height: 48)
      } else {
        Text(
          panel.hw.builtIn
            ? "Couldn’t read screen brightness."
            : "Check DDC/CI in the display menu and reconnect."
        ).fixedSize(horizontal: false, vertical: true)
        Button("Retry") { panel.refresh() }
      }
    }
  }
  var presetName: String { String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(22)) }
  func save() {
    guard !presetName.isEmpty else { return }
    panel.save(presetName)
    naming = false
  }
  @ViewBuilder var presets: some View {
    HStack(spacing: 6) {
      if naming {
        TextField("Preset name", text: $name).focused($focused).onAppear { focused = true }.onSubmit
        { save() }.onExitCommand { naming = false }
        Button("Cancel") { naming = false }
        Button(panel.automation.saved.contains { $0.name == presetName } ? "Replace" : "Save") {
          save()
        }.disabled(presetName.isEmpty)
      } else {
        ForEach(panel.automation.saved.prefix(3)) { p in
          let active =
            panel.current == p.brightness
            && (p.contrast == nil || p.contrast == panel.values[.contrast])
            && (p.sharpness == nil || p.sharpness == panel.values[.sharpness])
          Button {
            panel.apply(p)
          } label: {
            HStack(spacing: 4) {
              if let icon = ["Work": "desktopcomputer", "Cinema": "film", "Night": "moon"][p.name] {
                Image(systemName: icon)
              }
              Text(p.name).lineLimit(1)
            }.font(.system(size: 11, weight: .medium)).frame(maxWidth: .infinity).frame(height: 23)
              .foregroundStyle(active ? Color.ink : Color.primary)
              .background(
                active ? Color.ink.opacity(0.14) : Color.primary.opacity(0.055),
                in: RoundedRectangle(cornerRadius: 6))
          }.buttonStyle(.plain).help("\(p.name) · \(p.brightness)%")
        }
        Menu {
          Button("Save current settings…") {
            name = ""
            naming = true
          }
          if !panel.automation.saved.isEmpty {
            Section("Presets") {
              ForEach(panel.automation.saved) { p in
                Button("\(p.name) · \(p.brightness)%") { panel.apply(p) }
              }
            }
            Menu("Update with current settings") {
              ForEach(panel.automation.saved) { p in Button(p.name) { panel.save(p.name) } }
            }
            Menu("Move to front") {
              ForEach(panel.automation.saved) { p in Button(p.name) { panel.pin(p) } }
            }
            Menu("Remove preset") {
              ForEach(panel.automation.saved) { p in
                Button(p.name) { panel.automation.saved.removeAll { $0.id == p.id } }
              }
            }
          }
        } label: {
          Image(systemName: "ellipsis").frame(width: 20, height: 22)
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).tint(.primary).fixedSize().help(
          "Manage presets")
      }
    }.controlSize(.small)
  }
}

struct Dimming: View {
  @ObservedObject var panel: Panel
  var body: some View {
    VStack(spacing: 4) {
      HStack(spacing: 6) {
        Toggle("Auto-dim", isOn: $panel.profile.enabled).toggleStyle(.switch).controlSize(.small)
          .help("Dim after the selected minutes of keyboard and mouse inactivity")
        Spacer()
        Text("Fade").foregroundStyle(Color.quiet).padding(.trailing, -9)
        NumberBox(label: "Fade duration", range: 1...60, value: $panel.profile.fade, unit: "sec")
      }.fontWeight(.medium)
      ForEach(0..<3, id: \.self) { i in
        HStack(spacing: 12) {
          NumberBox(
            label: "Step \(i+1) idle time", range: range(i), value: $panel.profile.minutes[i],
            unit: "min")
          Meter(label: "Step \(i+1) limit", minValue: 5, value: $panel.profile.limits[i])
        }
      }
      if let rule = panel.activeRule {
        Text("Active rule · " + rule).foregroundStyle(Color.ink).lineLimit(1)
      }
    }
  }
  func range(_ i: Int) -> ClosedRange<Int> {
    let m = panel.profile.minutes
    return (i == 0 ? 1 : m[i - 1] + 1)...(i == 2 ? 240 : m[i + 1] - 1)
  }
}
