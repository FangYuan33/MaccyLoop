import AppKit
import Carbon.HIToolbox

nonisolated enum HoldDelay {
  static let range = 100...800
  static let initial = 200

  static func clamped(_ milliseconds: Int) -> Int {
    min(max(milliseconds, range.lowerBound), range.upperBound)
  }
}

/// Each distinct V press advances the selection and can open history while Command stays down.
/// Cycling is optional. Hold-to-open is always available when the tap is active.
@MainActor
final class LoopHotKey {
  static let shared = LoopHotKey()
  static let pasteMarker: Int64 = 0x4D4C5053

  struct Target: Equatable {
    let pid: pid_t
    let changeCount: Int
  }

  nonisolated static let defaultCycleEnabled = true
  var cycleEnabled = LoopHotKey.defaultCycleEnabled
  var openHistory: (Target, UUID?) -> Void = { _, _ in }
  var commandReleased: () -> Void = {}
  private var holdTimer: Timer?
  var holdDelay: () -> Int = { HoldDelay.initial }
  private var pendingHold: (start: UInt64, threshold: UInt64)?
  private static let modifiers: CGEventFlags = [.maskCommand, .maskShift, .maskControl, .maskAlternate, .maskSecondaryFn]

  var target: () -> Target? = { nil }
  var history: (Int) -> [UUID?] = { _ in [] }
  var paste: (UUID?) -> Void = { _ in }

  private var tap: CFMachPort?
  private var source: CFRunLoopSource?
  private var selection = LoopSelection<UUID?>()
  private var origin: Target?
  private var consumed = Set<Int64>()

  func start() -> Bool {
    if let tap {
      CGEvent.tapEnable(tap: tap, enable: true)
      return CGEvent.tapIsEnabled(tap: tap)
    }
    let mask = [CGEventType.keyDown, .keyUp, .flagsChanged, .leftMouseDown, .rightMouseDown]
      .reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
    guard AXIsProcessTrusted(),
          let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask, callback: { _, type, event, _ in
              let handled = MainActor.assumeIsolated { LoopHotKey.shared.handle(type, event) }
              return handled ? nil : Unmanaged.passUnretained(event)
            }, userInfo: nil
          ), let runSource = CFMachPortCreateRunLoopSource(nil, port, 0) else { return false }
    tap = port
    source = runSource
    CFRunLoopAddSource(CFRunLoopGetMain(), runSource, .commonModes)
    CGEvent.tapEnable(tap: port, enable: true)
    return true
  }

  func stop() {
    cancel()
    consumed.removeAll()
    if let source { CFRunLoopSourceInvalidate(source) }
    if let tap { CFMachPortInvalidate(tap) }
    source = nil
    tap = nil
  }

  func cancel() {
    cancelHold()
    guard origin != nil else { return }
    origin = nil
    selection.cancel()
  }

  private func cancelHold() {
    holdTimer?.invalidate()
    holdTimer = nil
    pendingHold = nil
  }

  // A V-up ends just this timer. The selection survives until Command-up or panel handoff.
  private func beginHold(at time: UInt64) {
    // Snapshot once so the timer and the key-up fallback agree throughout the gesture.
    let milliseconds = HoldDelay.clamped(holdDelay())
    pendingHold = (time, UInt64(milliseconds) * 1_000_000)
    let delay = TimeInterval(milliseconds) / 1_000
    let timer = Timer(fire: Date().addingTimeInterval(delay), interval: 0, repeats: false) { [weak self] _ in
      MainActor.assumeIsolated {
        guard let self, self.pendingHold?.start == time else { return }
        self.presentHistory()
      }
    }
    holdTimer = timer
    RunLoop.main.add(timer, forMode: .common)
  }

  private func presentHistory() {
    guard let origin else { return }
    let selectedID = selection.selectedEntry ?? nil
    // Hand off to the panel so the background selection cannot paste a second time.
    cancel()
    if target() == origin { openHistory(origin, selectedID) }
  }

  private func finishHold(at time: UInt64) {
    guard let hold = pendingHold else { return }
    // The main run loop may deliver key-up before an overdue timer.
    if time >= hold.start && time - hold.start >= hold.threshold {
      presentHistory()
    } else {
      cancelHold()
    }
  }

  private func commitPaste() {
    guard let origin else { return }
    let action = selection.release()
    cancel()
    guard target() == origin else { return }
    switch action {
    case .pasteCurrent: paste(nil)
    case .pasteHistory(let id): paste(id)
    case .none: break
    }
  }

  // True means that this event belongs to our gesture and should not reach the app.
  func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
      cancel()
      consumed.removeAll()
      if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
      return false
    }
    guard event.getIntegerValueField(.eventSourceUserData) != Self.pasteMarker else { return false }
    let key = event.getIntegerValueField(.keyboardEventKeycode)
    let flags = event.flags.intersection(Self.modifiers)
    if type == .keyUp {
      guard consumed.remove(key) != nil else { return false }
      if key == kVK_ANSI_V {
        finishHold(at: event.timestamp)
        // Cycling needs the selection to survive V-up until the next tap or Command-up.
        if !cycleEnabled { commitPaste() }
      }
      return true
    }
    if type == .flagsChanged {
      if flags.isEmpty {
        finishHold(at: event.timestamp)
        if origin != nil {
          commitPaste()
        } else if key == kVK_Command || key == kVK_RightCommand {
          commandReleased()
        }
      } else if flags != .maskCommand {
        cancel()
      }
      return false
    }
    guard type == .keyDown, key == kVK_ANSI_V, flags == .maskCommand else {
      guard origin != nil else { return false }
      cancel()
      if type == .keyDown && key == kVK_Escape {
        consumed.insert(key)
        return true
      }
      return false
    }
    if consumed.contains(key) { return true }
    if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 {
      return false
    }
    guard let current = target() else {
      cancel()
      return false
    }
    if let origin, current != origin { cancel() }
    beginHold(at: event.timestamp)
    origin = current
    consumed.insert(key)
    selection.tap(history(current.changeCount))
    return true
  }
}
