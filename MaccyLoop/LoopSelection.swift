// Keyboard gesture only. The caller owns the clipboard and supplies newest-first IDs.
struct LoopSelection<ID> {
  enum Action {
    case none
    case pasteCurrent
    case pasteHistory(ID)
  }

  private var entries: [ID] = []
  private var index: Int?

  // The first hold has no snapshot yet. Once cycling, preserve the selected row even on wrap.
  var selectedEntry: ID? {
    guard let index, entries.indices.contains(index) else { return nil }
    return entries[index]
  }

  // Read history lazily on the second tap. A single tap needs no history access.
  mutating func tap(_ history: @autoclosure () -> [ID]) {
    guard let current = index else {
      index = 0
      return
    }
    if entries.isEmpty { entries = history() }
    guard entries.count > 1 else { return }
    index = (current + 1) % entries.count
  }

  mutating func release() -> Action {
    defer { cancel() }
    guard let index else { return .none }
    return index == 0 ? .pasteCurrent : .pasteHistory(entries[index])
  }

  mutating func cancel() {
    entries = []
    index = nil
  }
}

extension LoopSelection.Action: Equatable where ID: Equatable {}
