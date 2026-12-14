import SwiftUI

struct Picture: View {
  @ObservedObject var panel: Panel
  @State private var rgb = false
  @State private var pending: Int?
  var body: some View {
    VStack(spacing: 5) {
      ForEach([Control.contrast, .sharpness], id: \.self) { HardwareRow(panel: panel, control: $0) }
      if let color = panel.values[.color] {
        HStack {
          Text("Color preset")
          Spacer()
          Picker("Color preset", selection: Binding(get: { color }, set: { panel.set(.color, $0) }))
          {
            ForEach(panel.choices[.color] ?? [], id: \.self) { value in
              Text(Control.color.label(value)).tag(value)
            }
          }.labelsHidden().fixedSize()
        }
      }
      if [.red, .green, .blue].contains(where: { panel.values[$0] != nil }) {
        DisclosureGroup("RGB gain", isExpanded: $rgb) {
          ForEach([Control.red, .green, .blue], id: \.self) {
            HardwareRow(panel: panel, control: $0)
          }
          Text("Some presets lock RGB. If needed, choose a custom mode on the display.")
            .foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
        }
      }
      if let input = panel.values[.input] {
        Divider()
        if let next = pending {
          Text("The Mac may lose the display. Use the monitor buttons to switch back.").fixedSize(
            horizontal: false, vertical: true)
          HStack {
            Button("Cancel") { pending = nil }
            Button("Switch to \(Control.input.label(next))") {
              pending = nil
              panel.set(.input, next)
            }
          }
        } else {
          HStack {
            Text("Input")
            Spacer()
            Picker(
              "Input", selection: Binding(get: { input }, set: { if $0 != input { pending = $0 } })
            ) {
              ForEach(panel.choices[.input] ?? [], id: \.self) { code in
                Text(Control.input.label(code)).tag(code)
              }
            }.labelsHidden().fixedSize()
          }
        }
      }
      if panel.loading { Text("Reading settings…").foregroundStyle(Color.quiet) }
    }.controlSize(.small)
  }
}

struct RulesView: View {
  @ObservedObject var panel: Panel
  private var apps: [AppRule] {
    var seen = Set(panel.automation.rules.map(\.id))
    return NSWorkspace.shared.runningApplications.compactMap { app -> AppRule? in
      guard app.activationPolicy == .regular, let id = app.bundleIdentifier,
        let name = app.localizedName, seen.insert(id).inserted
      else { return nil }
      return AppRule(id: id, name: name)
    }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
  }
  private func clock(_ label: String, _ hour: Binding<Int>, except: Int) -> some View {
    Picker(label, selection: hour) {
      ForEach(0..<24) { h in Text(String(format: "%02d:00", h)).tag(h).disabled(h == except) }
    }.labelsHidden().fixedSize()
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack {
        Toggle("Night limit", isOn: $panel.automation.evening).toggleStyle(.switch)
        Spacer()
        clock("Start", $panel.automation.start, except: panel.automation.end)
        Text("–")
        clock("End", $panel.automation.end, except: panel.automation.start)
      }
      if panel.automation.evening {
        Meter(label: "Night limit", minValue: 5, value: $panel.automation.cap)
      }
      Divider()
      HStack {
        Text("App rules").fontWeight(.medium)
        Spacer()
        Menu("Add app") {
          ForEach(apps) { app in Button(app.name) { panel.automation.rules.append(app) } }
        }.fixedSize()
      }
      if !panel.automation.rules.isEmpty {
        ScrollView {
          VStack(spacing: 3) {
            ForEach($panel.automation.rules) { $rule in
              HStack {
                Text(rule.name).lineLimit(1)
                Spacer()
                Picker("Brightness", selection: $rule.limit) {
                  Text("Keep bright").tag(nil as Int?)
                  ForEach(1..<20) { i in Text("Max \(i*5)%").tag(Optional(i * 5)) }
                }.labelsHidden().fixedSize()
                Button {
                  let id = rule.id
                  panel.automation.rules.removeAll { $0.id == id }
                } label: {
                  Image(systemName: "xmark.circle")
                }.buttonStyle(.plain).help("Remove rule")
              }.frame(height: 24)
            }
          }
        }.frame(height: CGFloat(min(panel.automation.rules.count, 5) * 27))
      }
      Text(
        "When the app is in front, its rule replaces idle dimming. The night limit still applies."
      ).foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
    }.controlSize(.small)
  }
}

struct Usage: View {
  @ObservedObject var panel: Panel
  func duration(_ m: Int) -> String { "\(m/60) h \(m%60) min" }
  func metric(_ label: String, _ value: String) -> some View {
    HStack {
      Text(label)
      Spacer()
      Text(value).foregroundStyle(Color.quiet)
    }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 7) {
      if let h = panel.values[.hours] {
        metric("Monitor hours", "\(h) h").help("Reported by the display via DDC/CI")
      }
      metric("Awake this session", duration(panel.awakeMinutes))
      metric("At 80% brightness or higher", duration(panel.brightMinutes))
      Divider()
      HStack {
        Toggle("4-hour reminder", isOn: $panel.automation.remind).toggleStyle(.switch)
        Spacer()
        Button("Reset session") { panel.resetStats() }
      }.controlSize(.small)
      Text(
        panel.reminder
          ? "Consider letting the display sleep."
          : "A moon in the menu bar signals four hours awake. Sleep or reconnect to restart the timer."
      )
      .foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
    }.monospacedDigit()
  }
}
