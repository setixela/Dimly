import ServiceManagement
import SwiftUI

final class Panel: ObservableObject, Identifiable {
  let id: String
  let name: String
  let hw: DisplayDevice
  let defaults: UserDefaults
  @Published var profile: Profile {
    didSet { defaults.set(try? JSONEncoder().encode(profile), forKey: id) }
  }
  @Published var automation: Automation {
    didSet { defaults.set(try? JSONEncoder().encode(automation), forKey: "options-" + id) }
  }
  @Published private(set) var values = [Control: Int]()
  @Published private(set) var error: String?
  @Published private(set) var loading = true
  @Published private(set) var original: Int?
  @Published private(set) var activeRule: String?
  @Published private(set) var awakeMinutes = 0
  @Published private(set) var brightMinutes = 0
  private var awakeSeconds = 0.0
  private var brightSeconds = 0.0
  private var lastTick = ProcessInfo.processInfo.systemUptime
  private var lastCheck = ProcessInfo.processInfo.systemUptime
  private var start = 0
  private var end = -1
  private var since = 0.0
  private var lastVolume = 20
  private var restoring: Int?
  private var restoreRetries = 0
  private var lastFailure = 0.0
  private let queue = DispatchQueue(label: "Dimly.display", qos: .userInitiated)
  private var versions = [Control: Int]()
  private var verification = [Control: DispatchWorkItem]()
  private var generation = 0
  private var scanning = false
  var current: Int? { values[.brightness] }
  var reminder: Bool { automation.remind && awakeMinutes >= 240 }
  @Published private(set) var software = false
  @Published private(set) var choices = [Control: [Int]]()
  private let shade = ScreenShade()
  private var capabilities: Capabilities?
  private var scanned = false
  private var finished = false
  private var lastStep: Int?
  var hasPicture: Bool { values.keys.contains { $0.picture } }
  var controls: [Control] {
    if hw.builtIn { return [.brightness] }
    return Control.allCases.filter { key in
      if key == .brightness { return !software }
      if key.choices { return (capabilities?.options[key]?.count ?? 0) > 1 }
      return capabilities?.supported.contains(key) ?? true
    }
  }

  init(hw: DisplayDevice, id: String, name: String, defaults: UserDefaults) {
    self.hw = hw
    self.id = id
    self.name = name
    self.defaults = defaults
    profile =
      defaults.data(forKey: id).flatMap { try? JSONDecoder().decode(Profile.self, from: $0) }
      ?? Profile()
    automation =
      defaults.data(forKey: "options-" + id).flatMap {
        try? JSONDecoder().decode(Automation.self, from: $0)
      } ?? Automation()
    refresh()
  }

  // Yield between reads so actions take priority over a full DDC scan.
  func refresh() {
    guard !scanning, !finished else { return }
    scanning = true
    error = nil
    let token = generation
    if scanned || hw.builtIn {
      scan(controls[...], token)
      return
    }
    // Make brightness available before asking for the longer capabilities string.
    read(.brightness) { [weak self] in
      guard let self, self.generation == token else { return }
      if self.current == nil {
        self.software = true
        self.values[.brightness] = 100
      }
      self.queue.async { [weak self, hw = self.hw] in
        let info = hw.discoverControls()
        DispatchQueue.main.async { [weak self] in
          guard let self, self.generation == token else { return }
          self.scanned = true
          self.capabilities = info
          self.choices = info?.options ?? [:]
          self.scan(self.controls.filter { $0 != .brightness }[...], token)
        }
      }
    }
  }
  private func scan(_ remaining: ArraySlice<Control>, _ token: Int) {
    guard let key = remaining.first else {
      loading = false
      scanning = false
      return
    }
    read(key) { [weak self] in
      guard let self, token == self.generation else { return }
      self.scan(remaining.dropFirst(), token)
    }
  }
  private func read(_ key: Control, expecting: Int? = nil, completion: (() -> Void)? = nil) {
    let version = versions[key, default: 0]
    let token = generation
    queue.async { [weak self, hw] in
      let result = hw.read(key)
      let expected = expecting.map { hw.normalized($0, for: key) }
      DispatchQueue.main.async { [weak self] in
        guard let self, self.generation == token else { return }
        if self.versions[key, default: 0] == version {
          if let result, self.values[key] != result {
            if key.choices && !(self.choices[key] ?? []).contains(result) {
              self.choices[key, default: []].append(result)
            }
            self.values[key] = result
          }
          if key == .brightness, let restoring = self.restoring, result == restoring {
            self.restoring = nil
          }
          if let expected, result != expected {
            self.failure(key, result == nil ? "no response" : "monitor kept a different value")
          }
        }
        completion?()
      }
    }
  }
  private func failure(_ key: Control, _ reason: String) {
    error = "\(key.title) · \(reason). Refresh to retry."
    if key == .brightness {
      lastFailure = ProcessInfo.processInfo.systemUptime
      end = -1
    }
  }
  func set(_ key: Control, _ value: Int, automatic: Bool = false) {
    guard !finished, let previous = values[key], key.canWrite(value) else { return }
    if key.choices && !(capabilities?.options[key] ?? []).contains(value) { return }
    if key == .brightness { restoring = nil }
    if !automatic {
      error = nil
      if key == .brightness {
        original = nil
        end = -1
        lastFailure = 0
      }
    }
    guard previous != value else { return }
    if key == .volume && previous > 0 { lastVolume = previous }
    versions[key, default: 0] += 1
    let version = versions[key]!
    values[key] = value
    if key == .brightness && software {
      shade.show(value, on: hw.id)
      return
    }
    verification[key]?.cancel()
    let token = generation
    queue.async { [weak self, hw] in
      let success = hw.write(value, to: key)
      DispatchQueue.main.async { [weak self] in
        guard let self, token == self.generation, self.versions[key] == version else { return }
        if !success {
          self.values[key] = previous
          self.failure(key, "write failed")
          return
        }
        if key == .input {
          // An input change may disconnect DDC altogether. Confirm only on a responsive display.
          DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            guard let self, token == self.generation, self.versions[key] == version else { return }
            self.read(key)
          }
          return
        }
        let check = DispatchWorkItem { [weak self] in
          guard let self, self.generation == token, self.versions[key] == version else { return }
          self.read(key, expecting: value) { [weak self] in
            if key == .color { self?.refresh() }
          }
        }
        self.verification[key] = check
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.38, execute: check)
      }
    }
  }
  func mute() { set(.volume, values[.volume] == 0 ? lastVolume : 0) }
  func adjust(_ key: Control, _ delta: Int) {
    if let v = values[key] { set(key, min(100, max(key == .brightness ? 5 : 0, v + delta))) }
  }
  func apply(_ preset: Preset) {
    set(.brightness, preset.brightness)
    if let v = preset.contrast { set(.contrast, v) }
    if let v = preset.sharpness { set(.sharpness, v) }
  }
  func pin(_ preset: Preset) {
    automation.saved = [preset] + automation.saved.filter { $0.id != preset.id }
  }
  func save(_ name: String) {
    guard let current else { return }
    let preset = Preset(
      name: name, brightness: current, contrast: values[.contrast], sharpness: values[.sharpness])
    if let i = automation.saved.firstIndex(where: { $0.name == name }) {
      automation.saved[i] = preset
    } else {
      pin(preset)
    }
  }
  func restore() {
    guard let v = original else { return }
    if current != v {
      restoreRetries = 0
      set(.brightness, v, automatic: true)
      restoring = v
    }
    original = nil
    end = -1
  }
  func finish() {
    finished = true
    shade.clear()
    generation += 1
    verification.values.forEach { $0.cancel() }
    let baseline = software ? nil : original
    queue.sync { if let baseline { _ = hw.write(baseline, to: .brightness) } }
    original = nil
  }
  func resetStats() {
    awakeSeconds = 0
    brightSeconds = 0
    awakeMinutes = 0
    brightMinutes = 0
  }
  func tick(idle: Double, paused: Bool, hour: Int, app: String?) {
    guard let value = current else { return }
    let now = ProcessInfo.processInfo.systemUptime
    let elapsed = min(1, now - lastTick)
    lastTick = now
    awakeSeconds += elapsed
    if value >= 80 { brightSeconds += elapsed }
    if awakeMinutes != Int(awakeSeconds / 60) { awakeMinutes = Int(awakeSeconds / 60) }
    if brightMinutes != Int(brightSeconds / 60) { brightMinutes = Int(brightSeconds / 60) }
    if !software && original == nil && now - lastCheck > 15 && !scanning
      && (profile.enabled || automation.evening || !automation.rules.isEmpty)
    {
      lastCheck = now
      read(.brightness)
    }
    if let retry = restoring, restoreRetries < 1, now - lastFailure > 2, retry != value {
      restoreRetries += 1
      set(.brightness, retry, automatic: true)
      restoring = retry
      return
    }
    let base = original ?? value
    let rule =
      paused
      ? nil
      : automation.rules.first(where: { $0.id == app })?.name
        ?? (automation.isNight(hour) ? "Night limit" : nil)
    if rule != activeRule { activeRule = rule }
    let target = automation.target(
      profile: profile, baseline: base, idle: idle, paused: paused, hour: hour, app: app)
    if target == base {
      restore()
      return
    }
    guard now - lastFailure > 15 else { return }
    if end != target {
      if original == nil { original = base }
      start = value
      end = target
      lastStep = nil
      since = now
    }
    let fraction = min(1, (now - since) / Double(max(1, profile.fade)))
    let next = start + Int((Double(end - start) * fraction).rounded())
    if value != next && next != lastStep {
      lastStep = next
      set(.brightness, next, automatic: true)
    }
  }
}
final class Controller: NSObject, ObservableObject {
  @Published var panels = [Panel]()
  @Published var pauseUntil = Date.distantPast
  @Published var reminder = false
  @Published var hotkeys = false
  private let shortcuts = Shortcuts()
  private var frontmost: String?
  private var lastHour = 0
  private var clockUpdate = Date.distantPast
  func setKeys(_ enabled: Bool) {
    loginError = ""
    if enabled && !shortcuts.start() {
      loginError = "Shortcut in use. Turn off conflicting Control–Option shortcuts."
      hotkeys = false
    } else {
      if !enabled { shortcuts.stop() }
      hotkeys = enabled
    }
    UserDefaults.standard.set(hotkeys, forKey: "hotkeys")
  }
  func handle(_ action: Shortcuts.Action) {
    guard !sleeping else { return }
    let point = NSEvent.mouseLocation
    let screen = NSScreen.screens.first { $0.frame.contains(point) }
    let number = (screen?.deviceDescription[.init("NSScreenNumber")] as? NSNumber)?.uint32Value
    switch action {
    case .brighter, .darker:
      let panel = panels.first { $0.hw.id == number }
      panel?.adjust(.brightness, action == .brighter ? 5 : -5)
    case .louder, .quieter, .mute:
      let audio = panels.filter { $0.values[.volume] != nil }
      guard
        let panel = audio.first(where: { $0.hw.id == number })
          ?? (audio.count == 1 && !panels.contains(where: { $0.loading && !$0.hw.builtIn })
            ? audio.first : nil)
      else { return }
      if action == .mute { panel.mute() } else { panel.adjust(.volume, action == .louder ? 5 : -5) }
    }
  }
  @Published var loginError = ""
  @Published var login = SMAppService.mainApp.status == .enabled
  var paused: Bool { pauseUntil > Date() }
  private var timer: Timer?
  private var reloadTask: DispatchWorkItem?
  private var sleeping = false
  func start() {
    shortcuts.handler = { [weak self] in self?.handle($0) }
    if UserDefaults.standard.bool(forKey: "hotkeys") { setKeys(true) }
    reload()
    let center = NSWorkspace.shared.notificationCenter
    center.addObserver(
      self, selector: #selector(sleep), name: NSWorkspace.screensDidSleepNotification, object: nil)
    center.addObserver(
      self, selector: #selector(changed), name: NSWorkspace.screensDidWakeNotification, object: nil)
    NotificationCenter.default.addObserver(
      self, selector: #selector(changed), name: NSApplication.didChangeScreenParametersNotification,
      object: nil)
    timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in self?.tick() }
    RunLoop.main.add(timer!, forMode: .common)
  }
  @objc func sleep() {
    reloadTask?.cancel()
    sleeping = true
    panels.forEach { $0.finish() }
  }
  @objc func changed() {
    sleeping = true
    reloadTask?.cancel()
    let task = DispatchWorkItem { [weak self] in self?.reload() }
    reloadTask = task
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: task)
  }
  func restore() { panels.forEach { $0.restore() } }
  func reload() {
    panels.forEach { $0.finish() }
    panels = ScreenDevice.discover().map {
      Panel(hw: $0.hardware, id: $0.key, name: $0.name, defaults: .standard)
    }
    sleeping = false
  }
  func tick() {
    if sleeping { return }
    let events: [CGEventType] = [
      .mouseMoved, .leftMouseDown, .rightMouseDown, .keyDown, .scrollWheel, .leftMouseDragged,
      .flagsChanged, .otherMouseDown, .rightMouseDragged,
    ]
    let seconds =
      events.map { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) }
      .min() ?? 0
    if seconds.isFinite && seconds >= 0 && seconds < 1e8 {
      let now = Date()
      if pauseUntil != .distantPast && pauseUntil <= now { pauseUntil = .distantPast }
      if now >= clockUpdate {
        lastHour = Calendar.current.component(.hour, from: now)
        clockUpdate = now.addingTimeInterval(5)
      }
      if let active = NSWorkspace.shared.frontmostApplication,
        active.processIdentifier != ProcessInfo.processInfo.processIdentifier
      {
        frontmost = active.bundleIdentifier
      }
      panels.forEach { $0.tick(idle: seconds, paused: paused, hour: lastHour, app: frontmost) }
      let alert = panels.contains { $0.reminder }
      if reminder != alert { reminder = alert }
    }
  }
  func toggleLogin() {
    do {
      if login {
        try SMAppService.mainApp.unregister()
      } else {
        try SMAppService.mainApp.register()
      }
      loginError =
        SMAppService.mainApp.status == .requiresApproval
        ? "Allow Dimly to open at login in System Settings." : ""
    } catch { loginError = error.localizedDescription }
    login = SMAppService.mainApp.status == .enabled
  }
}
