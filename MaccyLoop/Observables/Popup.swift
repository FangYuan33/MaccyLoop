import AppKit.NSRunningApplication
import Carbon.HIToolbox
import Defaults
import Observation

@Observable
class Popup {
  static let verticalSeparatorPadding = 6.0
  static let horizontalSeparatorPadding = 6.0
  static let verticalPadding: CGFloat = 5
  static let horizontalPadding: CGFloat = 5
  static let minimumPreviewHeight: CGFloat = 150

  // Radius used for items inset by the padding. Ensures they visually have the same curvature
  // as the menu.
  static let cornerRadius: CGFloat = if #available(macOS 26.0, *) {
    7
  } else {
    4
  }

  static let itemHeight: CGFloat = if #available(macOS 26.0, *) {
    24
  } else {
    22
  }

  var needsResize = false
  var height: CGFloat = 0
  var headerHeight: CGFloat = 0
  var extraTopHeight: CGFloat = 0
  var extraBottomHeight: CGFloat = 0
  var footerHeight: CGFloat = 0

  var minimumHeight: CGFloat {
    // Reserve space for 3 items
    return suitableHeight(for: 3 * Popup.itemHeight)
  }

  private var eventsMonitor: Any?

  private var heldTarget: LoopHotKey.Target?
  private var releaseToken: UUID?
  private(set) var openedFromHold = false
  private(set) var historyFocusRequest = 0

  init() {
    eventsMonitor = NSEvent.addLocalMonitorForEvents(
      matching: [.flagsChanged, .keyDown, .leftMouseDown]
    ) { [weak self] event in
      guard let self else { return event }
      return self.handleEvent(event)
    }
  }

  isolated deinit {
    if let eventsMonitor { NSEvent.removeMonitor(eventsMonitor) }
  }

  func open(height: CGFloat, at popupPosition: PopupPosition = Defaults[.popupPosition]) {
    AppState.shared.appDelegate?.panel.open(height: height, at: popupPosition)
  }

  func openFromHold(target: LoopHotKey.Target? = nil, selectedID: UUID? = nil) {
    let app = AppState.shared
    let selected = selectedID.flatMap { id in app.history.firstVisibleItem { $0.id == id } }
    // Never substitute a different row if the snapshotted entry has disappeared.
    guard selectedID == nil || selected != nil else { return }
    openedFromHold = true
    heldTarget = target
    releaseToken = UUID()
    if let selected {
      app.navigator.isKeyboardNavigating = true
      app.navigator.isManualMultiSelect = false
      app.navigator.select(item: selected)
    } else {
      app.navigator.highlightFirst()
    }
    open(height: height)
  }

  func cancelRelease() {
    releaseToken = nil
  }

  // A nonactivating panel may miss the modifier-up event. Let queued local key events run first.
  func scheduleReleaseFallback() {
    guard let token = releaseToken else { return }
    DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(40)) { [weak self] in
      guard let self, self.releaseToken == token else { return }
      self.finishHeldSelection()
    }
  }

  private func finishHeldSelection() {
    guard openedFromHold, releaseToken != nil else { return }
    cancelRelease()
    guard let panel = AppState.shared.appDelegate?.panel, !(panel.firstResponder is NSTextView),
          let item = AppState.shared.navigator.leadHistoryItem else { return }
    pasteHeldItem(item)
  }

  // Click and Return commit immediately, even while the search field has focus.
  func pasteHeldItem(_ item: HistoryItemDecorator) {
    guard openedFromHold else { return }
    cancelRelease()
    let app = AppState.shared
    guard let target = heldTarget, let panel = app.appDelegate?.panel,
          panel.isKeyWindow, panel.isVisible, !app.isEditingItem, panel.attachedSheet == nil,
          !app.navigator.isDragAndDropInProgress,
          !app.navigator.isMultiSelectInProgress, app.history.pasteStack == nil,
          app.history.firstVisibleItem(where: { $0.id == item.id }) != nil else { return }

    let id = item.id
    close()
    DispatchQueue.main.async {
      let loop = LoopHotKey.shared
      guard loop.target() == target else { return }
      loop.paste(id)
    }
  }

  func reset() {
    heldTarget = nil
    cancelRelease()
    openedFromHold = false
  }

  func close() {
    AppState.shared.appDelegate?.panel.close()  // close() calls reset
  }

  func isClosed() -> Bool {
    AppState.shared.appDelegate?.panel.isPresented != true
  }

  func preferredHeight(for newHeight: CGFloat) -> CGFloat {
    var height = newHeight

    var minHeight = self.minimumHeight
    // If the preview is non-empty make sure the window accommodates for it to be visible.
    if AppState.shared.preview.state.isOpen && AppState.shared.navigator.leadSelection != nil {
      minHeight = max(minHeight, Self.minimumPreviewHeight)
    }
    minHeight = max(headerHeight + Self.verticalPadding, minHeight)

    height = max(height, minHeight)
    height = min(height, Defaults[.windowSize].height)
    return height
  }

  private func suitableHeight(for historyListHeight: CGFloat) -> CGFloat {
    return historyListHeight + headerHeight + extraTopHeight + extraBottomHeight + footerHeight
  }

  func resize(height: CGFloat) {
    self.height = suitableHeight(for: height)
    AppState.shared.appDelegate?.panel.verticallyResize(to: preferredHeight(for: self.height))
    needsResize = false
  }

  private func leaveSearch(in panel: NSPanel) {
    guard panel.makeFirstResponder(nil) else { return }
    historyFocusRequest += 1
  }

  func handleEvent(_ event: NSEvent) -> NSEvent? {
    guard !AppState.shared.isEditingItem else {
      cancelRelease()
      return event
    }

    switch event.type {
    case .leftMouseDown:
      cancelRelease()
      if openedFromHold, let panel = AppState.shared.appDelegate?.panel, event.window === panel,
         let field = panel.searchField, field.currentEditor() != nil,
         !field.bounds.contains(field.convert(event.locationInWindow, from: nil)) {
        leaveSearch(in: panel)
      }
      return event
    case .keyDown:
      return handleKeyDown(event)
    case .flagsChanged:
      return handleFlagsChanged(event)
    default:
      return event
    }
  }

  private func handleKeyDown(_ event: NSEvent) -> NSEvent? {
    let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift, .function])
    let isPaste = event.keyCode == kVK_ANSI_V && modifiers == .command
    if let panel = AppState.shared.appDelegate?.panel, panel.isKeyWindow,
       event.window == nil || event.window === panel {
      if openedFromHold && !isPaste {
        let navigation = modifiers.subtracting([.command, .function]).isEmpty
        let isReturn = event.keyCode == kVK_Return || event.keyCode == kVK_ANSI_KeypadEnter
        let isArrow = event.keyCode == kVK_DownArrow || event.keyCode == kVK_UpArrow
        // Candidate navigation and confirmation belong to the input method.
        if navigation && (isReturn || isArrow),
           (panel.firstResponder as? NSTextInputClient)?.hasMarkedText() == true {
          cancelRelease()
          return event
        }
        if isReturn, navigation,
           let item = AppState.shared.navigator.leadHistoryItem {
          if !event.isARepeat { pasteHeldItem(item) }
          return nil
        }
        if isArrow, navigation, NSApp.characterPickerWindow == nil {
          let command = modifiers.contains(.command)
          if command && panel.firstResponder is NSTextView { return event }
          let navigator = AppState.shared.navigator
          if event.keyCode == kVK_UpArrow {
            navigator.highlightPrevious()
          } else if command {
            navigator.cycleHistoryForward()
          } else {
            navigator.highlightNext()
          }
          releaseToken = command ? UUID() : nil
          return nil
        }
        cancelRelease()
        if event.keyCode == kVK_ANSI_F && modifiers == .command, let field = panel.searchField {
          panel.makeFirstResponder(field)
          return nil
        }
        if event.keyCode == kVK_Escape && modifiers == .command {
          close()
          return nil
        }
      }
      if let editor = panel.firstResponder as? NSTextView, panel.searchField?.currentEditor() === editor {
        cancelRelease()
        // Nonactivating panels cannot rely on the foreground app's Edit > Paste action.
        if isPaste {
          if !event.isARepeat, let text = Clipboard.shared.pasteboard.string(forType: .string) {
            editor.insertText(text, replacementRange: editor.selectedRange())
          }
          return nil
        }
        if openedFromHold, event.keyCode == kVK_Escape, modifiers.isEmpty, !editor.hasMarkedText() {
          leaveSearch(in: panel)
          return nil
        }
      } else if openedFromHold, !(panel.firstResponder is NSTextView) {
        if isPaste {
          if !event.isARepeat {
            AppState.shared.navigator.cycleHistoryForward()
            releaseToken = UUID()
          }
          return nil
        }
        // Let the native editor interpret the first keystroke, including input methods.
        if modifiers.isSubset(of: [.shift]), let text = event.characters, !text.isEmpty,
           text.rangeOfCharacter(from: .controlCharacters) == nil, case .unknown = KeyChord(event),
           let field = panel.searchField, panel.makeFirstResponder(field),
           let editor = panel.firstResponder as? NSTextView {
          editor.interpretKeyEvents([event])
          return nil
        }
      }
    }

    return event
  }

  private func handleFlagsChanged(_ event: NSEvent) -> NSEvent? {
    guard openedFromHold else { return event }
    let flags = event.modifierFlags.intersection([.command, .control, .option, .shift, .function])
    if !flags.subtracting(.command).isEmpty {
      cancelRelease()
    } else if flags.isEmpty && (event.keyCode == kVK_Command || event.keyCode == kVK_RightCommand) {
      finishHeldSelection()
    }
    return event
  }
}
