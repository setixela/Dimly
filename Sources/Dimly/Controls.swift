import SwiftUI

extension Color {
  static let ink = Color(
    nsColor: NSColor(name: nil) { appearance in
      appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        ? NSColor(srgbRed: 0.37, green: 0.85, blue: 0.78, alpha: 1)
        : NSColor(srgbRed: 0.01, green: 0.41, blue: 0.38, alpha: 1)
    })
  static let quiet = Color.primary.opacity(0.68)
}

struct NumberBox: View {
  let label: String
  let range: ClosedRange<Int>
  @Binding var value: Int
  var unit = "%"
  var large = false
  var idleTime = false
  private var shown: String { idleTime ? IdleTime.display(value) : String(value) }
  @State private var edit: String?
  @State private var hover = false
  @FocusState private var focus: Bool
  func submit() {
    if let edit, let number = idleTime ? IdleTime.ticks(edit) : Int(edit) {
      value = min(range.upperBound, max(range.lowerBound, number))
    }
    edit = nil
  }
  var body: some View {
    HStack(spacing: unit == "%" ? 1 : 3) {
      if edit != nil {
        TextField(
          "",
          text: Binding(
            get: { edit ?? "" }, set: { edit = idleTime ? $0 : String($0.filter { $0.isNumber }.prefix(3)) })
        )
        .textFieldStyle(.plain).multilineTextAlignment(.trailing)
        .focused($focus).onAppear { focus = true }
        .onSubmit { submit() }.onExitCommand { edit = nil }
        .onChange(of: focus) { _, now in if !now { submit() } }
        .accessibilityLabel(label)
      } else {
        Button {
          edit = shown
        } label: {
          Text(shown).frame(maxWidth: .infinity, alignment: .trailing).contentShape(
            Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(label).accessibilityValue("\(shown) \(unit)")
          .onKeyPress(.upArrow) {
            value = min(value + 1, range.upperBound)
            return .handled
          }
          .onKeyPress(.downArrow) {
            value = max(value - 1, range.lowerBound)
            return .handled
          }
      }
      Text(unit).font(.system(size: large ? 12 : 11, weight: .medium)).foregroundStyle(Color.quiet)
        .onTapGesture { edit = shown }
    }
    .font(.system(size: large ? 15 : 12, weight: .medium).monospacedDigit())
    .frame(width: idleTime ? 75 : (large || unit != "%" ? 50 : 40), height: 22)
    .background(
      hover || edit != nil ? Color.primary.opacity(0.07) : .clear,
      in: RoundedRectangle(cornerRadius: 5)
    )
    .onHover { hover = $0 }.help(idleTime ? "Enter minutes or m:ss. ↑/↓ changes by 30 seconds." : "Click to edit \(label.lowercased())")
  }
}

// Drag locally, preview at a bounded rate, then commit the final value.
struct Meter: View {
  let label: String
  var minValue: Int = 0
  @Binding var value: Int
  var wide = false
  var live = false
  var secondary = false
  @State private var draft: Int?
  @State private var hover = false
  @State private var lastPreview: TimeInterval = 0
  private var shown: Int { draft ?? value }
  private var limits: ClosedRange<Int> { minValue...100 }
  private func position(_ x: CGFloat, _ width: CGFloat) -> Int {
    min(100, max(minValue, Int((100 * x / max(1, width)).rounded())))
  }
  var body: some View {
    HStack(spacing: 6) {
      GeometryReader { geo in
        let width = geo.size.width
        let x = width * Double(shown) / 100
        ZStack(alignment: .leading) {
          if wide {
            let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
            let ink = secondary ? Color.primary.opacity(0.72) : Color.ink
            shape.fill(Color.primary.opacity(0.085)).frame(height: 16)
            Rectangle().fill(ink.opacity(hover ? 1 : 0.94)).frame(height: 16)
              .frame(width: x).frame(maxWidth: .infinity, alignment: .leading).clipShape(shape)
            Capsule().fill(Color(nsColor: .windowBackgroundColor))
              .frame(width: 2, height: 9).offset(x: max(0, x - 7)).opacity(x > 10 ? 1 : 0)
          } else {
            Capsule().fill(Color.primary.opacity(0.12)).frame(height: 4)
            Capsule().fill(Color.ink).frame(width: x, height: 4)
            Circle().fill(Color.ink)
              .overlay(Circle().stroke(Color(nsColor: .windowBackgroundColor), lineWidth: 1.5))
              .frame(width: 12, height: 12).scaleEffect(hover ? 1.16 : 1)
              .offset(x: max(0, min(width - 12, x - 6)))
          }
        }
        .frame(width: width, height: geo.size.height, alignment: .leading).contentShape(Rectangle())
        .onHover { hover = $0 }
        .gesture(
          DragGesture(minimumDistance: 0).onChanged { event in
            let next = position(event.location.x, width)
            draft = next
            let now = ProcessInfo.processInfo.systemUptime
            if live && now - lastPreview > 0.12 {
              value = next
              lastPreview = now
            }
          }.onEnded { event in
            value = position(event.location.x, width)
            draft = nil
          })
      }
      .frame(height: wide ? 23 : 22).focusable()
      .onKeyPress(.leftArrow) {
        value = max(minValue, value - 1)
        return .handled
      }
      .onKeyPress(.rightArrow) {
        value = min(100, value + 1)
        return .handled
      }
      .accessibilityRepresentation {
        Slider(
          value: Binding(get: { Double(value) }, set: { value = Int($0) }),
          in: Double(minValue)...100, step: 1
        ) { Text(label) }
        .accessibilityValue("\(value)%")
      }.help(label)
      NumberBox(
        label: label, range: limits, value: Binding(get: { shown }, set: { value = $0 }),
        large: wide)
    }
  }
}

struct HardwareRow: View {
  @ObservedObject var panel: Panel
  let control: Control
  var body: some View {
    if let v = panel.values[control] {
      let primary = control == .brightness || control == .volume
      HStack(spacing: 9) {
        if control == .volume {
          Button {
            panel.mute()
          } label: {
            Image(
              systemName: v == 0
                ? "speaker.slash.fill" : (v < 45 ? "speaker.wave.1.fill" : "speaker.wave.2.fill")
            )
            .frame(width: 21, height: 24).contentShape(Rectangle())
          }.buttonStyle(.plain).help(v == 0 ? "Restore volume" : "Mute monitor speakers")
            .accessibilityLabel(v == 0 ? "Unmute" : "Mute")
        } else if control == .brightness {
          Image(systemName: "sun.max.fill").frame(width: 21).accessibilityHidden(true)
        } else {
          Text(control.title).frame(width: 70, alignment: .leading)
        }
        Meter(
          label: control.title, minValue: control == .brightness ? 5 : 0,
          value: Binding(get: { panel.values[control] ?? v }, set: { panel.set(control, $0) }),
          wide: primary, live: primary, secondary: control == .volume)
      }.font(.system(size: primary ? 15 : 12, weight: .medium))
    }
  }
}
