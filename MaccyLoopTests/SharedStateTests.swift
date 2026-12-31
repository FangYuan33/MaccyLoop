import AppKit
import Carbon.HIToolbox
import Testing
@testable import MaccyLoop

@Suite(.serialized)
enum SharedStateTests {
  @Test("Repeated Command-V selects silently and pastes only on release")
  @MainActor
  static func cycleWithoutOverlay() throws {
    let hotKey = LoopHotKey.shared
    let originalTarget = hotKey.target
    let originalHistory = hotKey.history
    let originalPaste = hotKey.paste
    let originalCycle = hotKey.cycleEnabled
    defer {
      hotKey.stop()
      hotKey.target = originalTarget
      hotKey.history = originalHistory
      hotKey.paste = originalPaste
      hotKey.cycleEnabled = originalCycle
    }
    let previous = UUID()
    let older = UUID()
    var pasted: [UUID?] = []
    hotKey.target = { .init(pid: 42, changeCount: 1) }
    hotKey.history = { _ in [nil, previous, older] }
    hotKey.paste = { pasted.append($0) }
    hotKey.cycleEnabled = true
    let visible = Set(NSApp.windows.filter(\.isVisible).map(ObjectIdentifier.init))
    for _ in 0..<3 {
      let event = try #require(CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true))
      event.flags = .maskCommand
      #expect(hotKey.handle(.keyDown, event))
      #expect(hotKey.handle(.keyUp, event))
      #expect(pasted.isEmpty)
      #expect(NSApp.windows.filter(\.isVisible).allSatisfy { visible.contains(ObjectIdentifier($0)) })
    }
    let release = try #require(CGEvent(source: nil))
    release.flags = []
    #expect(!hotKey.handle(.flagsChanged, release))
    #expect(pasted == [older])
  }

  @Test("Holding Command-V opens the panel within 400 ms and an empty list stays open")
  @MainActor
  static func holdOpensHistory() async throws {
    let hotKey = LoopHotKey.shared
    let panel = try #require(AppState.shared.appDelegate?.panel)
    let originalTarget = hotKey.target
    let originalPaste = hotKey.paste
    AppState.shared.history.clearAll()
    var pastes = 0
    defer {
      hotKey.cancel()
      hotKey.target = originalTarget
      hotKey.paste = originalPaste
      panel.close()
    }
    hotKey.target = { .init(pid: 42, changeCount: 1) }
    hotKey.paste = { _ in pastes += 1 }
    let down = try #require(CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true))
    down.flags = .maskCommand
    #expect(hotKey.handle(.keyDown, down))
    try await Task.sleep(for: .milliseconds(400))
    #expect(panel.isVisible)
    let up = try #require(CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false))
    #expect(hotKey.handle(.keyUp, up))
    let release = try #require(CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_Command), keyDown: false))
    release.flags = []
    #expect(!hotKey.handle(.flagsChanged, release))
    try await Task.sleep(for: .milliseconds(100))
    #expect(panel.isVisible)
    #expect(pastes == 0)
  }
}
