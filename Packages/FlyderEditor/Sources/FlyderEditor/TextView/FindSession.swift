import AppKit
import FlyderText

/// Searching one editor's text (F21): finds the matches, keeps them in step with edits, and moves
/// between them. The current match is simply the one that is selected, so moving the cursor by
/// hand and moving between matches never disagree. The text view draws the matches.
@MainActor
final class FindSession {
    /// Like VS Code: past this many matches the count says "20000+".
    static let limit = 20_000
    /// Regular expressions that take longer are stopped, so they never freeze the app.
    static let timeout: TimeInterval = 1
    /// Edits search again after this pause, so typing in a big file stays fast. Until then the
    /// matches move with the text.
    private static let editPause: TimeInterval = 0.1

    var onChange: (() -> Void)?
    private(set) var status = FindStatus() {
        didSet { if status != oldValue { onChange?() } }
    }

    private unowned let textView: EditorTextView
    private var query: FindQuery?
    private var finder: TextFinder?
    private var result = TextFinder.Result()
    /// Where typing in the find field searches from: where the cursor was before the search moved
    /// it, so deleting a letter goes back to the earlier match.
    private var origin = 0
    private var isJumping = false
    private var pendingSearch: Timer?

    init(textView: EditorTextView) {
        self.textView = textView
        NotificationCenter.default.addObserver(
            self, selector: #selector(textDidEdit(_:)), name: NSTextStorage.didProcessEditingNotification, object: textView.textStorage
        )
    }

    /// - Parameter jump: selects the first match from where the cursor was when the search began.
    func find(_ query: FindQuery?, jump: Bool) {
        if self.query == nil { origin = textView.selectedRange().location }
        self.query = query
        finder = query.flatMap { $0.text.isEmpty ? nil : TextFinder($0) }
        search()
        guard jump, !result.ranges.isEmpty else { return }
        isJumping = true
        defer { isJumping = false }
        select(firstMatch(from: origin) ?? 0)
    }

    func selectMatch(_ direction: FindDirection) {
        searchNowIfPending()
        guard !result.ranges.isEmpty else { return }
        let count = result.ranges.count
        let selection = textView.selectedRange()
        let next = firstMatch(from: selection.location)
        switch (currentIndex, direction) {
        case (let current?, .next): select((current + 1) % count)
        case (let current?, .previous): select((current + count - 1) % count)
        case (nil, .next): select(next ?? 0)
        case (nil, .previous): select(((next ?? count) + count - 1) % count)
        }
    }

    /// Replaces the selected match and goes to the next one. With no match selected it only goes
    /// to the next one, like VS Code, so you see what will be replaced.
    func replaceMatch(with replacement: String) {
        searchNowIfPending()
        guard let index = currentIndex, let finder else { return selectMatch(.next) }
        let range = result.ranges[index]
        guard let text = finder.replacement(at: range, in: textView.string, with: replacement) else { return }
        let end = range.location + (text as NSString).length
        textView.apply(TextEdit(range: range, text: text, selection: NSRange(location: end, length: 0)))
        search()
        guard !result.ranges.isEmpty else { return }
        // An empty match (like "^") would be found again where it was just replaced.
        var next = firstMatch(from: end) ?? 0
        if range.length == 0, result.ranges[next] == NSRange(location: end, length: 0) { next = (next + 1) % result.ranges.count }
        select(next)
    }

    /// Replaces every match (also those past `limit`) as one undo step, and returns how many.
    func replaceAll(with replacement: String) -> Int {
        guard let replaced = finder?.replaceAll(
            in: textView.string, with: replacement, caret: textView.selectedRange().location, timeout: Self.timeout
        ) else { return 0 }
        textView.apply(replaced.edit)
        search()
        return replaced.count
    }

    func selectionDidChange() {
        if !isJumping { origin = textView.selectedRange().location }
        updateStatus()
    }

    // MARK: Searching

    private func search() {
        pendingSearch?.invalidate()
        pendingSearch = nil
        result = finder?.matches(in: textView.string, limit: Self.limit, timeout: Self.timeout) ?? TextFinder.Result()
        textView.matches = result.ranges
        updateStatus()
    }

    private func searchNowIfPending() {
        if pendingSearch != nil { search() }
    }

    private func updateStatus() {
        let current = currentIndex
        textView.currentMatch = current.map { result.ranges[$0] }
        status = FindStatus(
            count: result.ranges.count, current: current.map { $0 + 1 }, isLimited: result.isLimited,
            isInvalid: finder == nil && query?.text.isEmpty == false
        )
    }

    @objc private func textDidEdit(_ notification: Notification) {
        guard finder != nil, let storage = notification.object as? NSTextStorage, storage.editedMask.contains(.editedCharacters) else { return }
        let edited = storage.editedRange, delta = storage.changeInLength
        let oldEnd = NSMaxRange(edited) - delta
        result.ranges = result.ranges.compactMap { range in
            if NSMaxRange(range) <= edited.location { return range }
            if range.location >= oldEnd { return NSRange(location: range.location + delta, length: range.length) }
            return nil
        }
        textView.matches = result.ranges
        pendingSearch?.invalidate()
        let timer = Timer(timeInterval: Self.editPause, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.search() }
        }
        RunLoop.main.add(timer, forMode: .common)
        pendingSearch = timer
    }

    // MARK: Matches

    private var currentIndex: Int? {
        let selection = textView.selectedRange()
        guard let index = firstMatch(from: selection.location), result.ranges[index] == selection else { return nil }
        return index
    }

    /// The first match that starts at `offset` or after it.
    private func firstMatch(from offset: Int) -> Int? {
        let index = result.ranges.firstIndex(startingAtOrAfter: offset)
        return index < result.ranges.count ? index : nil
    }

    private func select(_ index: Int) { textView.reveal(result.ranges[index]) }
}

extension [NSRange] {
    /// In ranges sorted by location, the index of the first that starts at `offset` or after it
    /// (`count` when there's none).
    func firstIndex(startingAtOrAfter offset: Int) -> Int {
        var low = 0, high = count
        while low < high {
            let middle = (low + high) / 2
            if self[middle].location < offset { low = middle + 1 } else { high = middle }
        }
        return low
    }
}
