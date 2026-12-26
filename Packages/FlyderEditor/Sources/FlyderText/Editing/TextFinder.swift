import Foundation

/// What to look for in the text (F21), with VS Code's options.
public struct FindQuery: Equatable, Sendable {
    public var text: String
    public var caseSensitive: Bool
    public var wholeWord: Bool
    public var regex: Bool

    public init(text: String, caseSensitive: Bool = false, wholeWord: Bool = false, regex: Bool = false) {
        self.text = text
        self.caseSensitive = caseSensitive
        self.wholeWord = wholeWord
        self.regex = regex
    }
}

/// A `FindQuery` ready to run.
public struct TextFinder {
    /// Matches found, in order. `isLimited`: the search stopped early, so there may be more.
    public struct Result: Equatable, Sendable {
        public var ranges: [NSRange] = []
        public var isLimited = false

        public init(ranges: [NSRange] = [], isLimited: Bool = false) {
            self.ranges = ranges
            self.isLimited = isLimited
        }
    }

    private let expression: NSRegularExpression
    private let isRegex: Bool

    /// Nil when the query's text isn't a valid regular expression.
    public init?(_ query: FindQuery) {
        var pattern = query.regex ? query.text : NSRegularExpression.escapedPattern(for: query.text)
        // Not `\b`: it needs a letter next to it, so whole-word "-x" would never match. Same as rg's `-w`.
        if query.wholeWord { pattern = "(?<!\\w)(?:\(pattern))(?!\\w)" }
        var options: NSRegularExpression.Options = [.anchorsMatchLines]
        if !query.caseSensitive { options.insert(.caseInsensitive) }
        guard let expression = try? NSRegularExpression(pattern: pattern, options: options) else { return nil }
        self.expression = expression
        isRegex = query.regex
    }

    /// - Parameters:
    ///   - limit: stops after this many matches.
    ///   - timeout: stops a regular expression after this many seconds: some, like "(a+)+b", can
    ///     take practically forever.
    public func matches(in text: String, limit: Int = .max, timeout: TimeInterval) -> Result {
        var result = Result()
        eachMatch(in: text, limit: limit, timeout: timeout, isLimited: &result.isLimited) { result.ranges.append($0.range) }
        return result
    }

    /// The edit that replaces every match, as one change. Nil when there are none, or when it
    /// would take longer than `timeout` (then nothing should be replaced, not just a part).
    /// - Parameter caret: where the cursor is; it stays at the same place in the text.
    public func replaceAll(in text: String, with replacement: String, caret: Int, timeout: TimeInterval) -> (edit: TextEdit, count: Int)? {
        let string = text as NSString
        let template = template(for: replacement)
        let output = NSMutableString()
        var count = 0, start = 0, end = 0, newCaret = caret, isLimited = false
        eachMatch(in: text, limit: .max, timeout: timeout, isLimited: &isLimited) { match in
            let range = match.range
            if count == 0 { start = range.location } else { output.append(string.substring(with: NSRange(location: end, length: range.location - end))) }
            let new = expression.replacementString(for: match, in: text, offset: 0, template: template)
            output.append(new)
            if NSMaxRange(range) <= caret {
                newCaret += (new as NSString).length - range.length
            } else if range.location < caret {
                newCaret -= caret - range.location
            }
            end = NSMaxRange(range)
            count += 1
        }
        guard count > 0, !isLimited else { return nil }
        let edit = TextEdit(range: NSRange(location: start, length: end - start), text: output as String, selection: NSRange(location: newCaret, length: 0))
        return (edit, count)
    }

    /// What replaces the match at `range`, or nil if there's no match exactly there.
    public func replacement(at range: NSRange, in text: String, with replacement: String) -> String? {
        // From the match on, but seeing the text around it (for "^", whole words...).
        let rest = NSRange(location: range.location, length: (text as NSString).length - range.location)
        guard let match = expression.firstMatch(in: text, options: [.withTransparentBounds, .withoutAnchoringBounds, .anchored], range: rest),
              match.range == range else { return nil }
        return expression.replacementString(for: match, in: text, offset: 0, template: template(for: replacement))
    }

    private func eachMatch(in text: String, limit: Int, timeout: TimeInterval, isLimited: inout Bool, _ body: (NSTextCheckingResult) -> Void) {
        let deadline = Date(timeIntervalSinceNow: timeout)
        var count = 0, steps = 0, stoppedEarly = false
        let whole = NSRange(location: 0, length: (text as NSString).length)
        // Plain text can't run away, and without the progress reports (one per character) it's far faster.
        expression.enumerateMatches(in: text, options: isRegex ? [.reportProgress] : [], range: whole) { match, flags, stop in
            if let match {
                if count == limit {
                    stoppedEarly = true
                    stop.pointee = true
                    return
                }
                body(match)
                count += 1
            }
            // ICU gave up on this expression, or it's taking too long. (Reading the clock at every
            // report would take longer than the search.)
            steps += 1
            if flags.contains(.internalError) || (steps.isMultiple(of: 256) && Date() > deadline) {
                stoppedEarly = true
                stop.pointee = true
            }
        }
        isLimited = stoppedEarly
    }

    /// With a regular expression, "$1" is what its first group matched and "\n" a line break, like
    /// VS Code. Otherwise the replacement is used as it is.
    private func template(for replacement: String) -> String {
        guard isRegex else { return NSRegularExpression.escapedTemplate(for: replacement) }
        var template = "", isEscaped = false
        for character in replacement {
            if isEscaped {
                isEscaped = false
                switch character {
                case "n": template += "\n"
                case "t": template += "\t"
                case "\\", "$": template += "\\" + String(character)
                // Any other backslash stands for itself.
                default: template += "\\\\" + String(character)
                }
            } else if character == "\\" {
                isEscaped = true
            } else {
                template.append(character)
            }
        }
        return isEscaped ? template + "\\\\" : template
    }
}
