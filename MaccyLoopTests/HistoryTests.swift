import AppKit
import Carbon.HIToolbox
import Testing
import Defaults
import SwiftData
@testable import MaccyLoop

extension SharedStateTests {
  @MainActor
  final class HistoryTests { // swiftlint:disable:this type_body_length
    let savedSize = Defaults[.size]
    let savedSortBy = Defaults[.sortBy]
    let savedPinOrder = Defaults[.pinOrder]
    let savedPinTo = Defaults[.pinTo]
    let history = History.shared

    init() {
      History.shared.clearAll()
      Defaults[.size] = 10
      Defaults[.sortBy] = .firstCopiedAt
      Defaults[.pinOrder] = PinOrder()
      Defaults[.pinTo] = .bottom
    }

    deinit {
      Defaults[.size] = savedSize
      Defaults[.sortBy] = savedSortBy
      Defaults[.pinOrder] = savedPinOrder
      Defaults[.pinTo] = savedPinTo
    }

    @Test("Default is empty")
    func defaultIsEmpty() {
      #expect(history.items.toArray() == [])
    }

    @Test("A later V hold opens the selected row by ID and commits it once")
    func cycleIntoPanel() async throws {
      let app = AppState.shared
      let panel = try #require(app.appDelegate?.panel)
      let loop = LoopHotKey.shared
      let target = LoopHotKey.Target(pid: 42, changeCount: 12)
      let originalTarget = loop.target
      let originalHistory = loop.history
      let originalPaste = loop.paste
      let originalCycle = loop.cycleEnabled
      let originalDelay = loop.holdDelay
      var pasted: [UUID?] = []
      defer {
        panel.close()
        loop.stop()
        loop.target = originalTarget
        loop.history = originalHistory
        loop.paste = originalPaste
        loop.cycleEnabled = originalCycle
        loop.holdDelay = originalDelay
      }
      history.add(historyItem("A"))
      history.add(historyItem("B"))
      history.add(historyItem("C"))
      try await Task.sleep(for: .milliseconds(300))
      let rows = Array(history.items)
      try #require(rows.count == 3)
      // Deliberately use a different order from the panel to catch index-based selection.
      loop.history = { _ in [rows[0].id, rows[2].id, rows[1].id] }
      loop.target = { target }
      loop.paste = { pasted.append($0) }
      loop.holdDelay = { 800 }
      loop.cycleEnabled = true
      let v = try #require(CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true))
      v.flags = .maskCommand
      for _ in 0..<2 {
        #expect(loop.handle(.keyDown, v))
        #expect(loop.handle(.keyUp, v))
      }
      #expect(!panel.isVisible)
      #expect(loop.handle(.keyDown, v))
      v.timestamp += 800_000_000
      #expect(loop.handle(.keyUp, v))
      #expect(app.navigator.scrollTarget == rows[1].id)
      try await Task.sleep(for: .milliseconds(180))
      #expect(panel.isVisible)
      #expect(app.navigator.leadHistoryItem == rows[1])
      #expect(pasted.isEmpty)
      let up = try #require(CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_Command), keyDown: false))
      up.flags = []
      #expect(!loop.handle(.flagsChanged, up))
      try await Task.sleep(for: .milliseconds(120))
      #expect(!panel.isVisible)
      #expect(pasted == [rows[1].id])
      app.popup.openFromHold(target: target, selectedID: UUID())
      #expect(!panel.isVisible)
    }

    @Test("Held Command-V commits the highlight once, but keeps search and editing open")
    func heldRelease() async throws {
      let app = AppState.shared
      let panel = try #require(app.appDelegate?.panel)
      let loop = LoopHotKey.shared
      let originalTarget = loop.target
      let originalPaste = loop.paste
      let target = LoopHotKey.Target(pid: 42, changeCount: 1)
      var pasted: [UUID?] = []
      loop.target = { target }
      loop.paste = { pasted.append($0) }
      defer {
        app.isEditingItem = false
        panel.close()
        loop.cancel()
        loop.target = originalTarget
        loop.paste = originalPaste
      }
      history.add(historyItem("previous"))
      history.add(historyItem("latest"))
      try await Task.sleep(for: .milliseconds(300))
      func open() async throws {
        app.popup.openFromHold(target: target)
        try await Task.sleep(for: .milliseconds(200))
        try #require(panel.isKeyWindow)
      }
      func key(_ code: Int, _ text: String) throws {
        let event = try #require(NSEvent.keyEvent(
          with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
          windowNumber: panel.windowNumber, context: nil, characters: text,
          charactersIgnoringModifiers: text, isARepeat: false, keyCode: UInt16(code)
        ))
        NSApp.sendEvent(event)
      }
      func release(local: Bool = true) async throws {
        let up = try #require(CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_Command), keyDown: false))
        up.flags = []
        #expect(!loop.handle(.flagsChanged, up))
        if local {
          let flags = try #require(NSEvent.keyEvent(
            with: .flagsChanged, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: panel.windowNumber, context: nil, characters: "",
            charactersIgnoringModifiers: "", isARepeat: false, keyCode: UInt16(kVK_Command)
          ))
          _ = app.popup.handleEvent(flags)
        }
        try await Task.sleep(for: .milliseconds(120))
      }

      try await open()
      let first = try #require(history.firstVisibleItem)
      let last = try #require(history.lastVisibleItem)
      #expect(app.navigator.leadHistoryItem == first)
      try await release()
      #expect(!panel.isVisible)
      #expect(pasted == [first.id])

      try await open()
      try key(kVK_ANSI_V, "v")
      #expect(app.navigator.leadHistoryItem == last)
      try await release(local: false)
      #expect(!panel.isVisible)
      #expect(pasted == [first.id, last.id])

      try await open()
      try key(kVK_ANSI_F, "f")
      #expect(panel.firstResponder is NSTextView)
      try await release()
      #expect(panel.isVisible)
      app.popup.pasteHeldItem(last)
      try await Task.sleep(for: .milliseconds(120))
      #expect(!panel.isVisible)
      #expect(pasted == [first.id, last.id, last.id])

      // Clicking a different row supersedes both the highlight and a queued modifier release.
      try await open()
      #expect(app.navigator.leadHistoryItem == first)
      app.popup.scheduleReleaseFallback()
      app.popup.pasteHeldItem(last)
      try await release()
      #expect(!panel.isVisible)
      #expect(pasted == [first.id, last.id, last.id, last.id])

      try await open()
      app.isEditingItem = true
      try await release()
      #expect(panel.isVisible)
      app.isEditingItem = false
      panel.close()

      try await open()
      app.navigator.select(item: nil, footerItem: app.footer.items.first)
      try await release()
      #expect(panel.isVisible)
      #expect(pasted == [first.id, last.id, last.id, last.id])
    }

    @Test("Arrow selection and Return paste immediately in a held panel, including search results")
    func arrowReturnPaste() async throws {
      let app = AppState.shared
      let panel = try #require(app.appDelegate?.panel)
      let loop = LoopHotKey.shared
      let originalTarget = loop.target
      let originalPaste = loop.paste
      let originalDefault = Defaults[.pasteByDefault]
      let target = LoopHotKey.Target(pid: 42, changeCount: 1)
      var pasted: [UUID?] = []
      Defaults[.pasteByDefault] = false
      loop.target = { target }
      loop.paste = { pasted.append($0) }
      defer {
        panel.close()
        history.searchQuery = ""
        loop.target = originalTarget
        loop.paste = originalPaste
        Defaults[.pasteByDefault] = originalDefault
      }
      func key(_ code: Int, _ text: String, flags: NSEvent.ModifierFlags = []) throws {
        let event = try #require(NSEvent.keyEvent(
          with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
          windowNumber: panel.windowNumber, context: nil, characters: text,
          charactersIgnoringModifiers: text, isARepeat: false, keyCode: UInt16(code)
        ))
        NSApp.sendEvent(event)
      }
      history.add(historyItem("sample A"))
      history.add(historyItem("sample B"))
      try await Task.sleep(for: .milliseconds(300))
      app.popup.openFromHold(target: target)
      try await Task.sleep(for: .milliseconds(200))
      try #require(panel.isKeyWindow)
      let first = try #require(history.firstVisibleItem)
      let last = try #require(history.lastVisibleItem)
      try key(kVK_DownArrow, "\u{F701}", flags: [.command, .function])
      #expect(app.navigator.leadHistoryItem == last)
      app.popup.scheduleReleaseFallback()
      try key(kVK_Return, "\r", flags: .command)
      #expect(!panel.isVisible)
      try await Task.sleep(for: .milliseconds(100))
      #expect(pasted == [last.id])

      app.popup.openFromHold(target: target)
      try await Task.sleep(for: .milliseconds(200))
      try key(kVK_ANSI_F, "f", flags: .command)
      history.searchQuery = "sample"
      let deadline = ContinuousClock.now + .seconds(3)
      while (history.items.count != 2 || app.navigator.leadHistoryItem != history.firstVisibleItem)
          && ContinuousClock.now < deadline {
        try await Task.sleep(for: .milliseconds(20))
      }
      try #require(panel.isKeyWindow)
      try #require(history.items.count == 2)
      try #require(panel.firstResponder is NSTextView)
      try key(kVK_DownArrow, "\u{F701}", flags: [.function])
      #expect(app.navigator.leadHistoryItem == last)
      try key(kVK_UpArrow, "\u{F700}", flags: [.function])
      #expect(app.navigator.leadHistoryItem == first)
      try key(kVK_Return, "\r")
      #expect(!panel.isVisible)
      try await Task.sleep(for: .milliseconds(100))
      #expect(pasted == [last.id, first.id])
      // Let the background scene clear the search before another test opens the same panel.
      try await Task.sleep(for: .milliseconds(300))
    }

    @Test("Command-V in the held panel pastes in search and cycles again after Escape or an outside click")
    func cycleHeldPanel() async throws {
      let app = AppState.shared
      let panel = try #require(app.appDelegate?.panel)
      defer {
        panel.close()
        history.searchQuery = ""
        app.navigator.select(item: nil)
      }
      history.add(historyItem("match A"))
      history.add(historyItem("unrelated"))
      history.add(historyItem("match B"))
      // Allow the first SwiftUI layout and pending focus changes to settle before opening.
      try await Task.sleep(for: .milliseconds(300))
      app.popup.openFromHold()
      try await Task.sleep(for: .milliseconds(250))
      try #require(panel.isKeyWindow)
      try #require(!(panel.firstResponder is NSTextView))
      func filter(_ query: String, count: Int) async throws {
        history.searchQuery = query
        let deadline = ContinuousClock.now + .seconds(3)
        while history.items.count != count && ContinuousClock.now < deadline {
          try await Task.sleep(for: .milliseconds(20))
        }
        try #require(history.items.count == count)
      }
      try await filter("match", count: 2)
      let first = try #require(history.firstVisibleItem)
      let last = try #require(history.lastVisibleItem)
      app.navigator.select(item: first)
      func pressV(repeating: Bool = false) throws {
        let event = try #require(NSEvent.keyEvent(
          with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
          windowNumber: panel.windowNumber, context: nil, characters: "v",
          charactersIgnoringModifiers: "v", isARepeat: repeating, keyCode: UInt16(kVK_ANSI_V)
        ))
        NSApp.sendEvent(event)
      }
      try pressV()
      #expect(app.navigator.leadHistoryItem == last)
      #expect(app.navigator.scrollTarget == last.id)
      try pressV(repeating: true)
      #expect(app.navigator.leadHistoryItem == last)
      try pressV()
      #expect(app.navigator.leadHistoryItem == first)
      #expect(app.navigator.scrollTarget == first.id)
      #expect(app.footer.selectedItem == nil)
      #expect(history.searchQuery == "match")
      #expect(!(panel.firstResponder is NSTextView))
      #expect(panel.isVisible)
      try await filter("no results", count: 0)
      try pressV()
      #expect(app.navigator.leadSelection == nil)
      #expect(history.searchQuery == "no results")

      // Use the same Command-V event as navigation. Never paste from the system board in tests.
      let field = try #require(panel.searchField)
      try #require(panel.makeFirstResponder(field))
      let editor = try #require(panel.firstResponder as? NSTextView)
      let board = Clipboard.shared.pasteboard
      try #require(board.name != NSPasteboard.general.name)
      board.clearContents()
      board.setString("mat", forType: .string)
      Clipboard.shared.changeCount = board.changeCount
      editor.selectAll(nil)
      try pressV()
      #expect(editor.string == "mat")
      board.clearContents()
      board.setString("ch", forType: .string)
      Clipboard.shared.changeCount = board.changeCount
      try pressV()
      #expect(editor.string == "match")
      try await Task.sleep(for: .milliseconds(350))
      #expect(history.searchQuery == "match")
      try #require(history.items.count == 2)

      let escape = try #require(NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
        windowNumber: panel.windowNumber, context: nil, characters: "\u{1B}",
        charactersIgnoringModifiers: "\u{1B}", isARepeat: false, keyCode: UInt16(kVK_Escape)
      ))
      NSApp.sendEvent(escape)
      try await Task.sleep(for: .milliseconds(100))
      #expect(panel.isVisible)
      #expect(!(panel.firstResponder is NSTextView))
      #expect(history.searchQuery == "match")
      try pressV()
      #expect(app.navigator.leadHistoryItem == last)

      try #require(panel.makeFirstResponder(field))
      let click = try #require(NSEvent.mouseEvent(
        with: .leftMouseDown, location: NSPoint(x: 3, y: 3), modifierFlags: [], timestamp: 0,
        windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
      ))
      #expect(app.popup.handleEvent(click) === click)
      try await Task.sleep(for: .milliseconds(100))
      #expect(!(panel.firstResponder is NSTextView))
      try pressV()
      #expect(app.navigator.leadHistoryItem == first)
      #expect(history.searchQuery == "match")
      panel.close()
      try await Task.sleep(for: .milliseconds(100))
      app.popup.openFromHold()
      try await Task.sleep(for: .milliseconds(250))
      #expect(!(panel.firstResponder is NSTextView))
      let letter = try #require(NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
        windowNumber: panel.windowNumber, context: nil, characters: "m",
        charactersIgnoringModifiers: "m", isARepeat: false, keyCode: UInt16(kVK_ANSI_M)
      ))
      NSApp.sendEvent(letter)
      try await Task.sleep(for: .milliseconds(150))
      #expect(history.searchQuery == "m")
      #expect(panel.firstResponder is NSTextView)
    }

    @Test("Adding")
    func adding() {
      let first = history.add(historyItem("foo"))
      let second = history.add(historyItem("bar"))
      #expect(history.items.toArray() == [second, first])
    }

    @Test("Adding persisted duplicate")
    func addingPersistedDuplicate() throws {
      let first = historyItem("foo")
      first.title = "xyz"
      first.application = "iTerm.app"
      history.add(first)
      first.pin = "f"

      let third = historyItem("foo")
      third.application = "Xcode.app"
      let transferredContents = first.contents
      let merged = history.add(third)

      #expect(history.items.toArray() == [merged])
      #expect(Set(merged.item.contents) == Set(transferredContents))
      #expect(merged.item.lastCopiedAt > merged.item.firstCopiedAt)
      #expect(merged.item.numberOfCopies == 2)
      #expect(merged.item.pin == "f")
      #expect(merged.item.title == "xyz")
      #expect(merged.item.application == "iTerm.app")
      try assertStorageCounts(items: 1, contents: 1)
    }

    @Test("Adding unsaved duplicate")
    @available(macOS 15.0, *)
    func addingUnsavedDuplicate() throws {
      let first = historyItem("foo")
      first.title = "xyz"
      first.application = "iTerm.app"
      history.add(first)
      first.pin = "f"

      let second = historyItem("foo", persisted: false)
      second.application = "Xcode.app"
      let transferredContents = first.contents
      let merged = history.add(second)

      #expect(history.items.toArray() == [merged])
      #expect(Set(merged.item.contents) == Set(transferredContents))
      #expect(merged.item.lastCopiedAt > merged.item.firstCopiedAt)
      #expect(merged.item.numberOfCopies == 2)
      #expect(merged.item.pin == "f")
      #expect(merged.item.title == "xyz")
      #expect(merged.item.application == "iTerm.app")
      try assertStorageCounts(items: 1, contents: 1)
    }

    @Test("Adding item that is superseded by existing")
    func addingItemThatIsSupersededByExisting() throws {
      let firstContents = [
        HistoryItemContent(
          type: NSPasteboard.PasteboardType.string.rawValue,
          value: "one".data(using: .utf8)!
        ),
        HistoryItemContent(
          type: NSPasteboard.PasteboardType.rtf.rawValue,
          value: "two".data(using: .utf8)!
        )
      ]
      let firstItem = HistoryItem()
      Storage.shared.context.insert(firstItem)
      firstItem.application = "MaccyLoop.app"
      firstItem.contents = firstContents
      firstItem.title = firstItem.generateTitle()
      history.add(firstItem)

      let secondContents = [
        HistoryItemContent(
          type: NSPasteboard.PasteboardType.string.rawValue,
          value: "one".data(using: .utf8)!
        )
      ]
      let secondItem = HistoryItem()
      Storage.shared.context.insert(secondItem)
      secondItem.application = "MaccyLoop.app"
      secondItem.contents = secondContents
      secondItem.title = secondItem.generateTitle()
      let second = history.add(secondItem)

      #expect(history.items.toArray() == [second])
      #expect(Set(history.items[0].item.contents) == Set(firstContents))
      try assertStorageCounts(items: 1, contents: firstContents.count)
    }

    @Test("Adding item with different modified type")
    func addingItemWithDifferentModifiedType() {
      // A fresh test pasteboard can already be at count 1 or 2 after search paste tests.
      let current = Clipboard.shared.changeCount
      let firstContents = [
        HistoryItemContent(
          type: NSPasteboard.PasteboardType.string.rawValue,
          value: "one".data(using: .utf8)!
        ),
        HistoryItemContent(
          type: NSPasteboard.PasteboardType.modified.rawValue,
          value: String(current + 1).data(using: .utf8)!
        )
      ]
      let firstItem = HistoryItem()
      Storage.shared.context.insert(firstItem)
      firstItem.contents = firstContents
      history.add(firstItem)

      let secondContents = [
        HistoryItemContent(
          type: NSPasteboard.PasteboardType.string.rawValue,
          value: "one".data(using: .utf8)!
        ),
        HistoryItemContent(
          type: NSPasteboard.PasteboardType.modified.rawValue,
          value: String(current + 2).data(using: .utf8)!
        )
      ]
      let secondItem = HistoryItem()
      Storage.shared.context.insert(secondItem)
      secondItem.contents = secondContents
      let second = history.add(secondItem)

      #expect(history.items.toArray() == [second])
      #expect(Set(history.items[0].item.contents) == Set(firstContents))
    }

    @Test("Adding item from MaccyLoop")
    func addingItemFromMaccyLoop() {
      let firstContents = [
        HistoryItemContent(
          type: NSPasteboard.PasteboardType.string.rawValue,
          value: "one".data(using: .utf8)
        )
      ]
      let first = HistoryItem()
      Storage.shared.context.insert(first)
      first.application = "Xcode.app"
      first.contents = firstContents
      history.add(first)

      let secondContents = [
        HistoryItemContent(
          type: NSPasteboard.PasteboardType.string.rawValue,
          value: "one".data(using: .utf8)
        ),
        HistoryItemContent(
          type: NSPasteboard.PasteboardType.fromMaccyLoop.rawValue,
          value: "".data(using: .utf8)
        )
      ]
      let second = HistoryItem()
      Storage.shared.context.insert(second)
      second.application = "MaccyLoop.app"
      second.contents = secondContents
      let secondDecorator = history.add(second)

      #expect(history.items.toArray() == [secondDecorator])
      #expect(history.items[0].item.application == "Xcode.app")
      #expect(Set(history.items[0].item.contents) == Set(firstContents))
    }

    @Test("Modified after copying")
    func modifiedAfterCopying() {
      history.add(historyItem("foo"))

      let modifiedItem = historyItem("bar")
      modifiedItem.contents.append(HistoryItemContent(
        type: NSPasteboard.PasteboardType.modified.rawValue,
        value: String(Clipboard.shared.changeCount).data(using: .utf8)
      ))
      let modifiedItemDecorator = history.add(modifiedItem)

      #expect(history.items.toArray() == [modifiedItemDecorator])
      #expect(history.items[0].text == "bar")
    }

    @Test("Clearing unpinned")
    func clearingUnpinned() throws {
      let pinned = history.add(historyItem("foo"))
      history.togglePin(pinned)
      history.add(historyItem("bar"))
      let orphan = HistoryItemContent(
        type: NSPasteboard.PasteboardType.string.rawValue,
        value: "orphan".data(using: .utf8)
      )
      Storage.shared.context.insert(orphan)
      try Storage.shared.context.save()

      history.clear()

      #expect(history.items.toArray() == [pinned])
      try assertStorageCounts(items: 1, contents: 1)
    }

    @Test("Clearing all")
    func clearingAll() throws {
      history.add(historyItem("foo"))
      let pinned = history.add(historyItem("bar"))
      history.togglePin(pinned)
      Storage.shared.context.insert(HistoryItemContent(
        type: NSPasteboard.PasteboardType.string.rawValue,
        value: "orphan".data(using: .utf8)
      ))
      try Storage.shared.context.save()

      history.clearAll()

      #expect(history.items.toArray() == [])
      try assertStorageCounts(items: 0, contents: 0)
    }

    @Test("Max size")
    func maxSize() throws {
      var items: [HistoryItemDecorator] = []
      for index in 0...10 {
        items.append(history.add(historyItem(String(index))))
      }

      #expect(history.items.count == 10)
      #expect(history.items.contains(items[10]))
      #expect(!history.items.contains(items[0]))
      try assertStorageCounts(items: 10, contents: 10)
    }

    @Test("Max size ignores pinned")
    func maxSizeIgnoresPinned() {
      var items: [HistoryItemDecorator] = []

      let item = history.add(historyItem("0"))
      items.append(item)
      history.togglePin(item)

      for index in 1...11 {
        items.append(history.add(historyItem(String(index))))
      }

      #expect(history.items.count == 11)
      #expect(history.items.contains(items[10]))
      #expect(history.items.contains(items[0]))
      #expect(!history.items.contains(items[1]))
    }

    @Test("Pinning updates pin order")
    func pinningUpdatesPinOrder() {
      let item = history.add(historyItem("foo"))
      history.togglePin(item)

      #expect(history.pinnedItems == [item])
      #expect(Defaults[.pinOrder].pins == [item.item.pin].compactMap { $0 })
    }

    @Test("Pins without a free key get no shortcuts")
    func noShortcutsForPinWithoutKey() {
      #expect(KeyShortcut.create(character: "").isEmpty)
      #expect(KeyShortcut.create(character: "b").count == 3)
    }

    @Test("Pinning after all shortcuts are assigned")
    func pinningAfterAllShortcutsAreAssigned() async throws {
      let supportedPins = HistoryItem.supportedPins
      for index in 0..<supportedPins.count {
        let item = history.add(historyItem("keyed \(index)"))
        history.togglePin(item)
      }

      #expect(history.availablePins.isEmpty)
      #expect(Set(history.pinnedItems.compactMap(\.item.pin)) == supportedPins)

      let first = history.add(historyItem("first without shortcut"))
      history.togglePin(first)
      let second = history.add(historyItem("second without shortcut"))
      history.togglePin(second)

      #expect(first.item.pin == "")
      #expect(second.item.pin == "")
      #expect(history.pinnedItems.suffix(2) == [first, second])
      #expect(history.unpinnedItems.isEmpty)

      for index in 0...Defaults[.size] {
        history.add(historyItem("unpinned \(index)"))
      }

      let expectedCount = supportedPins.count + 2
      #expect(history.pinnedItems.count == expectedCount)
      try assertStorageCounts(
        items: expectedCount + Defaults[.size],
        contents: expectedCount + Defaults[.size]
      )

      try await history.load()
      #expect(history.pinnedItems.count == expectedCount)
      #expect(
        Set(history.pinnedItems.filter { $0.item.pin == "" }.map(\.title)) ==
        ["first without shortcut", "second without shortcut"]
      )
    }

    @Test("Unpinning updates pin order")
    func unpinningUpdatesPinOrder() {
      let item = history.add(historyItem("foo"))
      history.togglePin(item)
      history.togglePin(item)

      #expect(history.pinnedItems == [])
      #expect(Defaults[.pinOrder].pins == [])
    }

    @Test("Moving pins updates pin order")
    func movingPinsUpdatesPinOrder() {
      let first = history.add(historyItem("foo"))
      let second = history.add(historyItem("bar"))
      history.togglePin(first)
      history.togglePin(second)

      history.movePin(from: IndexSet(integer: 0), to: 2)

      #expect(history.pinnedItems == [second, first])
      #expect(Defaults[.pinOrder].pins == [second.item.pin, first.item.pin].compactMap { $0 })
    }

    @Test("Max size is changed")
    func maxSizeIsChanged() {
      var items: [HistoryItemDecorator] = []
      for index in 0...10 {
        items.append(history.add(historyItem(String(index))))
      }
      Defaults[.size] = 5
      history.add(historyItem("11"))

      #expect(history.items.count == 5)
      #expect(history.items.contains(items[10]))
      #expect(!history.items.contains(items[5]))
    }

    @Test("Re-adding bottom-most pinned item at full capacity")
    func readdingBottomMostPinnedItemAtFullCapacity() {
      // Regression test for a crash when re-copying (invoking) the bottom-most
      // pinned item while history is at full capacity and pins are sorted to the
      // bottom. The stale insert index used to trap with an out-of-bounds insert.
      // Issue link: https://github.com/p0deje/Maccy/issues/1466
      // `pinTo` is restored to its default value(.top) in `deinit`.
      Defaults[.pinTo] = .bottom

      // Pin an item; `history.togglePin` re-sorts `all`, so with `.bottom` the
      // pinned item ends up as the last element.
      let pinned = history.add(historyItem("pinned"))
      history.togglePin(pinned)

      // Fill unpinned history to full capacity.
      for index in 0..<Defaults[.size] {
        history.add(historyItem(String(index)))
      }

      #expect(history.items.last == pinned)

      // Re-copy the pinned item. It is detected as a duplicate, removed and
      // re-inserted while `limitHistorySize` trims an exceeding unpinned item.
      // Before the fix this inserted at a stale, out-of-bounds index and crashed.
      let readded = history.add(historyItem("pinned"))

      #expect(history.items.contains(readded))
      #expect(history.items.filter(\.isPinned).count == 1)
    }

    @Test("Removing")
    func removing() throws {
      let foo = history.add(historyItem("foo"))
      let bar = history.add(historyItem("bar"))
      history.delete(foo)
      #expect(history.items.toArray() == [bar])
      try assertStorageCounts(items: 1, contents: 1)
    }

    @Test("Cleaning up orphaned contents")
    func cleaningUpOrphanedContents() throws {
      let live = history.add(historyItem("live"))
      let liveContent = live.item.contents[0]
      for value in ["orphan-1", "orphan-2"] {
        Storage.shared.context.insert(HistoryItemContent(
          type: NSPasteboard.PasteboardType.string.rawValue,
          value: value.data(using: .utf8)
        ))
      }
      try Storage.shared.context.save()

      #expect(try Storage.shared.cleanupOrphanedContents() == 2)
      #expect(try Storage.shared.cleanupOrphanedContents() == 0)
      #expect(live.item.contents == [liveContent])
      try assertStorageCounts(items: 1, contents: 1)
    }

    @Test("Removing unpersistable contents")
    func removingUnpersistableContents() throws {
      let live = history.add(historyItem("live"))
      live.item.contents.append(HistoryItemContent(
        type: NSPasteboard.PasteboardType.safariWebArchve.rawValue,
        value: Data(repeating: 0x61, count: 1024)
      ))
      try Storage.shared.context.save()

      #expect(try Storage.shared.removeUnpersistableContents() == 1)
      #expect(try Storage.shared.removeUnpersistableContents() == 0)
      #expect(live.item.contents.map(\.type) == [NSPasteboard.PasteboardType.string.rawValue])
      try assertStorageCounts(items: 1, contents: 1)
    }

    private func assertStorageCounts(
      items: Int,
      contents: Int,
      orphaned: Int = 0,
      fileID: String = #fileID,
      filePath: String = #filePath,
      line: Int = #line,
      column: Int = #column
    ) throws {
      let sourceLocation = SourceLocation(fileID: fileID, filePath: filePath, line: line, column: column)
      let context = Storage.shared.context
      context.processPendingChanges()
      try context.save()
      #expect(
        try context.fetchCount(FetchDescriptor<HistoryItem>()) == items,
        sourceLocation: sourceLocation
      )
      #expect(
        try context.fetchCount(FetchDescriptor<HistoryItemContent>()) == contents,
        sourceLocation: sourceLocation
      )
      #expect(
        try context.fetchCount(FetchDescriptor<HistoryItemContent>(
          predicate: #Predicate { $0.item == nil }
        )) == orphaned,
        sourceLocation: sourceLocation
      )
    }

    private func historyItem(_ value: String, persisted: Bool = true) -> HistoryItem {
      let contents = [
        HistoryItemContent(
          type: NSPasteboard.PasteboardType.string.rawValue,
          value: value.data(using: .utf8)
        )
      ]
      let item = HistoryItem()
      if persisted {
        Storage.shared.context.insert(item)
      }
      item.contents = contents
      item.numberOfCopies = 1
      item.title = item.generateTitle()

      return item
    }
  }
}
