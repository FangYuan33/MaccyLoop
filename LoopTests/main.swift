let clips = ["latest", "second", "third"]
var loop = LoopSelection<String>()
precondition(loop.release() == .none)
for count in 1...4 {
  for _ in 0..<count { loop.tap(clips) }
  let index = (count - 1) % clips.count
  let expected: LoopSelection<String>.Action = index == 0 ? .pasteCurrent : .pasteHistory(clips[index])
  precondition(loop.release() == expected)
  precondition(loop.release() == .none)
}
loop.tap(clips)
loop.tap(clips)
loop.tap([])
precondition(loop.release() == .pasteHistory("third"))
loop.tap(clips)
loop.tap(clips)
loop.cancel()
precondition(loop.release() == .none)
for short in [[], ["latest"]] {
  loop.tap(short)
  loop.tap(short)
  precondition(loop.release() == .pasteCurrent)
}
print("LoopSelection checks passed")

import AppKit
import Carbon.HIToolbox

// Drive the actual tap handler without installing a global monitor or posting keystrokes.
let hotKey = LoopHotKey.shared
precondition(hotKey.cycleEnabled, "Cycling should be enabled by default")
var destination: LoopHotKey.Target? = .init(pid: 7, changeCount: 10)
let older = UUID()
let oldest = UUID()
var reads = 0
var output: [UUID?] = []
var opens = 0
var anchors: [UUID?] = []
hotKey.openHistory = { _, id in
  opens += 1
  anchors.append(id)
}
hotKey.target = { destination }
hotKey.history = { _ in
  reads += 1
  return [nil, older, oldest]
}
hotKey.paste = { output.append($0) }

@discardableResult
func send(_ type: CGEventType, _ code: Int = kVK_ANSI_V, flags: CGEventFlags = .maskCommand,
          repeatKey: Bool = false, synthetic: Bool = false) -> Bool {
  let event = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(code), keyDown: type == .keyDown)!
  event.flags = flags
  event.setIntegerValueField(.keyboardEventAutorepeat, value: repeatKey ? 1 : 0)
  event.setIntegerValueField(.eventSourceUserData, value: synthetic ? LoopHotKey.pasteMarker : 0)
  return hotKey.handle(type, event)
}

func tapV() {
  precondition(send(.keyDown))
  precondition(send(.keyUp))
}

func releaseCommand() {
  precondition(!send(.flagsChanged, kVK_Command, flags: []))
}

precondition(!send(.keyDown, flags: [.maskShift, .maskCommand]))
precondition(!send(.keyDown, synthetic: true))
precondition(send(.keyDown))
precondition(send(.keyDown, repeatKey: true))
precondition(send(.keyUp))
precondition(reads == 0 && output.isEmpty)
releaseCommand()
releaseCommand()
precondition(output == [nil])
tapV()
tapV()
precondition(opens == 0 && reads == 1 && output == [nil])
releaseCommand()
precondition(output == [nil, older])
tapV()
tapV()
tapV()
tapV()
precondition(opens == 0 && reads == 2 && output == [nil, older])
releaseCommand()
precondition(output == [nil, older, nil])
tapV()
tapV()
precondition(send(.keyDown, kVK_Escape))
precondition(send(.keyUp, kVK_Escape))
releaseCommand()
tapV()
destination = .init(pid: 9, changeCount: 10)
releaseCommand()
tapV()
tapV()
destination = .init(pid: 9, changeCount: 11)
releaseCommand()
tapV()
precondition(!send(.keyDown, kVK_ANSI_C))
releaseCommand()
tapV()
send(.tapDisabledByTimeout)
releaseCommand()
tapV()
hotKey.stop()
releaseCommand()
destination = nil
precondition(!send(.keyDown))
precondition(output == [nil, older, nil])
print("LoopHotKey event checks passed")

// Hold alone: C is always native, a short V commits on key-up, a hold hands off to the panel.
hotKey.cycleEnabled = false
destination = .init(pid: 12, changeCount: 10)
output.removeAll()
precondition(!send(.keyDown, kVK_ANSI_C))
try await Task.sleep(for: .milliseconds(550))
precondition(!send(.keyUp, kVK_ANSI_C))
precondition(opens == 0 && output.isEmpty)
tapV()
releaseCommand()
precondition(output == [nil])
precondition(send(.keyDown))
try await Task.sleep(for: .milliseconds(100))
precondition(opens == 0)
precondition(send(.keyDown, repeatKey: true))
try await Task.sleep(for: .milliseconds(250))
precondition(opens == 1)
precondition(send(.keyUp))
releaseCommand()
precondition(output == [nil])

// With both modes on, releasing V disarms the timer but keeps selection until Command-up.
hotKey.cycleEnabled = true
tapV()
try await Task.sleep(for: .milliseconds(550))
precondition(opens == 1 && output == [nil])
tapV()
releaseCommand()
precondition(output == [nil, older])
precondition(send(.keyDown))
try await Task.sleep(for: .milliseconds(600))
releaseCommand()
precondition(send(.keyUp))
precondition(opens == 2 && output == [nil, older])
precondition(send(.keyDown))
releaseCommand()
precondition(send(.keyUp))
precondition(output == [nil, older, nil])
precondition(send(.keyDown))
precondition(send(.keyDown, kVK_Escape))
precondition(send(.keyUp, kVK_Escape))
precondition(send(.keyUp))
releaseCommand()
precondition(send(.keyDown))
destination = .init(pid: 13, changeCount: 10)
try await Task.sleep(for: .milliseconds(600))
precondition(send(.keyUp))
releaseCommand()
precondition(!send(.keyDown, flags: [.maskShift, .maskCommand]))
precondition(!send(.keyDown, synthetic: true))
precondition(opens == 2 && output == [nil, older, nil])
hotKey.stop()
print("Command-V hold and cycling checks passed")

// Timestamp boundaries exercise the fallback without relying on scheduler precision.
var delay = 800
hotKey.holdDelay = { delay }
hotKey.cycleEnabled = false
destination = .init(pid: 7, changeCount: 9)
func timedPress(_ duration: UInt64, nextDelay: Int) {
  let event = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true)!
  event.flags = .maskCommand
  event.timestamp = 1_000_000_000
  precondition(hotKey.handle(.keyDown, event))
  delay = nextDelay
  event.timestamp += duration
  precondition(hotKey.handle(.keyUp, event))
}
output.removeAll()
opens = 0
timedPress(799_999_999, nextDelay: 100)
precondition(output.count == 1 && opens == 0)
timedPress(100_000_000, nextDelay: 800)
precondition(output.count == 1 && opens == 1)
timedPress(800_000_000, nextDelay: 100)
precondition(output.count == 1 && opens == 2)
precondition(HoldDelay.clamped(Int.min) == 100 && HoldDelay.clamped(Int.max) == 800)
precondition(send(.keyDown))
try await Task.sleep(for: .milliseconds(200))
precondition(opens == 3)
precondition(send(.keyUp))
hotKey.stop()
print("Configurable hold delay checks passed")

// Each press advances once. Only the duration of the latest key-down counts.
hotKey.cycleEnabled = true
anchors.removeAll()
output.removeAll()
delay = 800
let currentID = UUID()
hotKey.history = { _ in [currentID, older, oldest] }
timedPress(700_000_000, nextDelay: 800)
timedPress(799_999_999, nextDelay: 800)
precondition(anchors.isEmpty && output.isEmpty)
timedPress(800_000_000, nextDelay: 800)
releaseCommand()
precondition(anchors == [oldest] && output.isEmpty)
tapV()
tapV()
tapV()
timedPress(800_000_000, nextDelay: 100)
releaseCommand()
precondition(anchors == [oldest, currentID] && output.isEmpty)
tapV()
precondition(send(.keyDown))
precondition(send(.keyDown, repeatKey: true))
try await Task.sleep(for: .milliseconds(200))
precondition(anchors == [oldest, currentID, older])
precondition(send(.keyUp))
releaseCommand()
precondition(output.isEmpty)
tapV()
precondition(send(.keyDown))
precondition(send(.keyDown, kVK_Escape))
precondition(send(.keyUp, kVK_Escape))
precondition(send(.keyUp))
releaseCommand()
try await Task.sleep(for: .milliseconds(150))
precondition(anchors.count == 3 && output.isEmpty)
hotKey.stop()
print("Cycle-to-hold handoff checks passed")
