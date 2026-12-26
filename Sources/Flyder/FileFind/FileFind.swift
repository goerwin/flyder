import FlyderEditor
import FlyderText

/// Find and replace in the active file (F21). The window has one bar: it stays open across tabs,
/// searching whichever file is active, and its text is kept while it's closed.
@MainActor
final class FileFind {
    let bar = FindBarView()
    private(set) var isOpen = false
    /// Shows or hides the bar, or changes its height, by running the closure it's given. The
    /// window keeps the text in place around it.
    var changeLayout: ((_ change: () -> Void) -> Void)?
    private var engine: EditorEngine?

    init() {
        bar.onQueryChange = { [weak self] in self?.search(jump: true) }
        bar.onMove = { [weak self] in self?.engine?.selectMatch($0) }
        bar.onReplace = { [weak self] in self?.engine?.replaceMatch(with: $0) }
        bar.onReplaceAll = { [weak self] replacement in
            guard let self, let count = engine?.replaceAllMatches(with: replacement), count > 0 else { return }
            bar.showReplaced(count)
        }
        bar.onToggleReplace = { [weak self] in
            guard let self else { return }
            setReplacing(!bar.isReplacing)
            if bar.isReplacing { bar.focusReplacement() } else { bar.search.focus() }
        }
        bar.onClose = { [weak self] in self?.close() }
    }

    private var query: FindQuery {
        let query = bar.search.query
        return FindQuery(text: query.text, caseSensitive: query.caseSensitive, wholeWord: query.wholeWord, regex: query.regex)
    }

    /// The editor of the active tab, or nil when it isn't text (the bar closes).
    func attach(to engine: EditorEngine?) {
        guard engine !== self.engine else { return }
        stopSearching()
        self.engine = engine
        guard isOpen else { return }
        if engine == nil { close() } else { search(jump: false) }
    }

    /// Cmd+F and Cmd+Option+F: looks for the selected text, or what was searched last.
    func open(replacing: Bool = false) {
        guard let engine else { return }
        // Not while typing in the bar: the selection there is the last match, not a new search.
        if !bar.hasKeyboard { bar.search.fill(with: engine.selectedText) }
        if replacing { setReplacing(true) }
        if !isOpen {
            isOpen = true
            changeLayout?({})
        }
        search(jump: !engine.selectedText.isEmpty)
        if replacing, !bar.search.query.text.isEmpty { bar.focusReplacement() } else { bar.search.focus() }
    }

    func close() {
        guard isOpen else { return }
        let hadKeyboard = bar.hasKeyboard
        stopSearching()
        isOpen = false
        changeLayout?({})
        if hadKeyboard { engine?.focus() }
    }

    /// Cmd+G and Cmd+Shift+G. Works while the bar is closed too; with nothing to look for, it opens it.
    func move(_ direction: FindDirection) {
        guard !query.text.isEmpty else { return open() }
        guard isOpen else {
            engine?.find(query, jump: false)
            engine?.selectMatch(direction)
            engine?.find(nil, jump: false)
            return
        }
        engine?.selectMatch(direction)
    }

    /// Looks for the selected text without opening the bar (for Cmd+G).
    func useSelection() {
        bar.search.fill(with: engine?.selectedText ?? "")
        if isOpen { search(jump: false) }
    }

    private func setReplacing(_ isReplacing: Bool) {
        guard isOpen else { return bar.isReplacing = isReplacing }
        changeLayout?({ bar.isReplacing = isReplacing })
    }

    private func search(jump: Bool) {
        guard let engine else { return }
        engine.onFindChange = { [weak self, weak engine] in engine.map { self?.bar.show($0.findStatus) } }
        engine.find(query, jump: jump)
        bar.show(engine.findStatus)
    }

    private func stopSearching() {
        engine?.onFindChange = nil
        engine?.find(nil, jump: false)
    }
}
