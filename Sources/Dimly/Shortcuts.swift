import AppKit
import Carbon

// Explicit, opt-in shortcuts leave the Mac's own media keys alone.
final class Shortcuts {
  enum Action: UInt32, CaseIterable {
    case brighter = 1
    case darker, louder, quieter, mute
    var key: Int {
      switch self {
      case .brighter: return kVK_UpArrow
      case .darker: return kVK_DownArrow
      case .louder: return kVK_RightArrow
      case .quieter: return kVK_LeftArrow
      case .mute: return kVK_ANSI_M
      }
    }
  }
  static let signature: OSType = 0x4469_6D6C
  var handler: ((Action) -> Void)?
  private var keys: [EventHotKeyRef] = []
  private var listener: EventHandlerRef?
  init() {
    var event = EventTypeSpec(
      eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    InstallEventHandler(
      GetApplicationEventTarget(),
      { _, event, ptr in
        guard let event, let ptr else { return OSStatus(eventNotHandledErr) }
        var id = EventHotKeyID()
        let status = GetEventParameter(
          event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
          MemoryLayout<EventHotKeyID>.size, nil, &id)
        guard status == noErr, id.signature == Shortcuts.signature,
          let action = Action(rawValue: id.id)
        else { return OSStatus(eventNotHandledErr) }
        Unmanaged<Shortcuts>.fromOpaque(ptr).takeUnretainedValue().handler?(action)
        return noErr
      }, 1, &event, Unmanaged.passUnretained(self).toOpaque(), &listener)
  }
  func stop() {
    keys.forEach { UnregisterEventHotKey($0) }
    keys = []
  }
  func start() -> Bool {
    stop()
    guard listener != nil else { return false }
    for action in Action.allCases {
      let id = EventHotKeyID(signature: Self.signature, id: action.rawValue)
      var ref: EventHotKeyRef?
      guard
        RegisterEventHotKey(
          UInt32(action.key), UInt32(controlKey | optionKey), id, GetApplicationEventTarget(), 0,
          &ref) == noErr, let ref
      else {
        stop()
        return false
      }
      keys.append(ref)
    }
    return true
  }
  deinit {
    stop()
    if let listener { RemoveEventHandler(listener) }
  }
}
