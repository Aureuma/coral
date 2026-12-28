import CoralCore
import CoralMac
import Foundation

/// Which timeline the segmented picker shows. The two keep separate counts and rows.
public enum ActivitySegment: String, CaseIterable, Sendable {
    case recent, saved

    public var title: String {
        switch self {
        case .recent: "Recent alerts"
        case .saved: "Saved decisions"
        }
    }
}

/// Who a decision came from, in the words Activity shows. `ownerRule` is the owner's own
/// saved choice; `programEnded` is a close with no decision behind it.
public enum ActivitySource: String, CaseIterable, Sendable {
    case policy, judge
    case ownerRule = "owner"
    case fallback, listener
    case programEnded = "program_ended"

    public var word: String {
        switch self {
        case .policy: "Policy"
        case .judge: "Judge"
        case .ownerRule: "Owner rule"
        case .fallback: "Fallback"
        case .listener: "Listener"
        case .programEnded: "Program ended"
        }
    }

    public init(_ source: LogRecord.Source) {
        switch source {
        case .policy: self = .policy
        case .owner: self = .ownerRule
        case .judge: self = .judge
        case .fallback: self = .fallback
        case .listener: self = .listener
        case .programEnded: self = .programEnded
        }
    }

    public init(_ source: CoralCore.Source) {
        switch source {
        case .policy: self = .policy
        case .owner: self = .ownerRule
        case .judge: self = .judge
        case .fallback: self = .fallback
        case .programEnded: self = .programEnded
        }
    }
}

/// The outcome groups the verdict filter offers. Closed gathers both closed words, and
/// uncertain gathers the two results Coral could not confirm.
public enum ActivityVerdictGroup: String, CaseIterable, Sendable {
    case allow, block, left, closed, uncertain

    public init(_ verdict: LogRecord.Verdict) {
        switch verdict {
        case .allow: self = .allow
        case .block: self = .block
        case .left: self = .left
        case .closed, .closedBeforeAnswered: self = .closed
        case .unconfirmed, .confirmationMismatch: self = .uncertain
        case .notice: self = .left
        }
    }

    public init(_ verdict: CoralCore.Verdict) {
        switch verdict {
        case .allow: self = .allow
        case .block: self = .block
        case .leave: self = .left
        }
    }
}

/// One menu choice for verdict. `All verdicts` is the default.
public enum ActivityVerdictFilter: String, CaseIterable, Sendable {
    case all, allow, block, left, closed, uncertain

    public var word: String {
        switch self {
        case .all: "All verdicts"
        case .allow: "Allow"
        case .block: "Block"
        case .left: "Left"
        case .closed: "Closed"
        case .uncertain: "Not confirmed"
        }
    }

    public func matches(_ group: ActivityVerdictGroup) -> Bool {
        self == .all || group.rawValue == rawValue
    }

    /// The choices a segment offers: saved decisions never closed uncertainly.
    public static func options(for segment: ActivitySegment) -> [ActivityVerdictFilter] {
        switch segment {
        case .recent: allCases
        case .saved: [.all, .allow, .block, .left]
        }
    }
}

/// One menu choice for source. `All sources` is the default.
public enum ActivitySourceFilter: String, CaseIterable, Sendable {
    case all, policy, judge
    case ownerRule = "owner"
    case fallback, listener
    case programEnded = "program_ended"

    public var word: String {
        switch self {
        case .all: "All sources"
        case .policy: "Policy"
        case .judge: "Judge"
        case .ownerRule: "Owner rule"
        case .fallback: "Fallback"
        case .listener: "Listener"
        case .programEnded: "Program ended"
        }
    }

    public func matches(_ source: ActivitySource) -> Bool {
        self == .all || source.rawValue == rawValue
    }

    /// The choices a segment offers: the ledger never holds listener closes.
    public static func options(for segment: ActivitySegment) -> [ActivitySourceFilter] {
        switch segment {
        case .recent: allCases
        case .saved: [.all, .policy, .judge, .ownerRule, .fallback]
        }
    }
}

/// The four filters, combined with AND over the whole selected segment.
public struct ActivityFilter: Equatable, Sendable {
    public var program = ""
    public var host = ""
    public var verdict: ActivityVerdictFilter = .all
    public var source: ActivitySourceFilter = .all

    public init() {}

    public var isActive: Bool {
        !program.trimmingCharacters(in: .whitespaces).isEmpty
            || !host.trimmingCharacters(in: .whitespaces).isEmpty
            || verdict != .all || source != .all
    }

    public mutating func clear() {
        self = ActivityFilter()
    }
}

/// What a row's rule evidence says, from the ids recorded for it. `unknown` means the
/// current rules could not be read, so presence now cannot be told.
public enum RuleEvidence: String, Equatable, Sendable {
    case created = "Created by Coral"
    case confirmed = "Confirmed rule"
    case absentNow = "Absent now"
    case unknown = "Unknown"
    case none = "No evidence of a rule"

    public var word: String { rawValue }

    public var symbol: String {
        switch self {
        case .created: "doc.badge.plus"
        case .confirmed, .absentNow: "doc"
        case .unknown: "questionmark.circle"
        case .none: "minus"
        }
    }
}

/// One list row, whichever segment it came from. `recordIndex` and `entryIndex` point
/// back at the loaded record or entry for the inspector.
public struct ActivityRow: Identifiable, Equatable, Sendable {
    public var id: String
    public var segment: ActivitySegment
    public var verdictWord: String
    public var verdictSymbol: String
    public var verdictGroup: ActivityVerdictGroup
    public var programName: String
    public var programPath: String
    public var hostOnly: String
    public var destination: String
    public var source: ActivitySource
    public var timeWord: String
    public var fullTimeWord: String
    public var ruleWord: String
    public var ruleSymbol: String
    /// The narrow row's second line: source, time and rule status under the destination.
    /// The longest rule status shortens here so the line fits its column; the full status
    /// stays in `ruleWord`, the announcement and the inspector.
    public var detailLine: String {
        let rule = ruleWord == RuleEvidence.none.word ? "No evidence" : ruleWord
        return "\(source.word) · \(timeWord) · \(rule)"
    }
    public var accessibilityLabel: String
    public var recordIndex: Int?
    public var entryIndex: Int?
    public var ledgerID: Int64?
    /// Saved rows only: whether Coral recorded the rule as applied, apart from the verdict.
    public var applied: Bool?

    public init(
        id: String, segment: ActivitySegment, verdictWord: String, verdictSymbol: String,
        verdictGroup: ActivityVerdictGroup, programName: String, programPath: String,
        hostOnly: String, destination: String, source: ActivitySource, timeWord: String,
        fullTimeWord: String, ruleWord: String, ruleSymbol: String, accessibilityLabel: String,
        recordIndex: Int? = nil, entryIndex: Int? = nil, ledgerID: Int64? = nil,
        applied: Bool? = nil
    ) {
        self.id = id
        self.segment = segment
        self.verdictWord = verdictWord
        self.verdictSymbol = verdictSymbol
        self.verdictGroup = verdictGroup
        self.programName = programName
        self.programPath = programPath
        self.hostOnly = hostOnly
        self.destination = destination
        self.source = source
        self.timeWord = timeWord
        self.fullTimeWord = fullTimeWord
        self.ruleWord = ruleWord
        self.ruleSymbol = ruleSymbol
        self.accessibilityLabel = accessibilityLabel
        self.recordIndex = recordIndex
        self.entryIndex = entryIndex
        self.ledgerID = ledgerID
        self.applied = applied
    }
}

/// How the detail pane lays out at a measured width. The thresholds read the list pane
/// itself, inspector included, never the window: a trailing inspector takes 300 pt and a
/// separator, and the six-column table needs 760 pt beside it.
public struct ActivityLayout: Equatable, Sendable {
    public var wideTable: Bool
    public var inlineInspector: Bool

    public init(wideTable: Bool, inlineInspector: Bool) {
        self.wideTable = wideTable
        self.inlineInspector = inlineInspector
    }

    /// Below a 740 pt detail pane the inspector opens as a sheet instead of trailing;
    /// below 760 pt of list the table reflows to verdict, program and destination.
    public static func make(detailWidth: Double, inspectorShown: Bool) -> ActivityLayout {
        let inline = inspectorShown && detailWidth >= 740
        let listWidth = detailWidth - (inline ? 304 : 0)
        return ActivityLayout(wideTable: listWidth >= 760, inlineInspector: inline)
    }
}

/// Where opening a row puts the inspector: trailing beside the list, as a sheet below
/// the wide threshold, or nowhere when nothing may open.
public enum InspectorOpenAction: Equatable, Sendable {
    case inline, sheet, none
}

/// Pure row building, filtering and paging for Activity.
public enum ActivityModel {
    public static let pageSize = 100

    /// The one decision behind both Return and double-click row opening.
    public static func inspectorOpenAction(
        hasSelection: Bool, filterFocused: Bool, inlineInspector: Bool
    ) -> InspectorOpenAction {
        if filterFocused || !hasSelection { return .none }
        return inlineInspector ? .inline : .sheet
    }

    /// Recent-alert rows in record order (newest first as read). Identical lines keep
    /// their place with an occurrence suffix, so twins stay separately selectable.
    public static func recentRows(_ records: [LogRecord]) -> [ActivityRow] {
        var seen: [String: Int] = [:]
        return records.enumerated().map { index, record in
            let port = record.port.map { "\($0)" } ?? "none"
            let base =
                "recent-\(record.ts)-\(record.ledgerID ?? -1)-\(record.program ?? "")"
                + "-\(record.host ?? record.ip ?? "")-\(port)"
                + "-\(record.verdict.rawValue)-\(record.source.rawValue)"
            let occurrence = (seen[base] ?? 0) + 1
            seen[base] = occurrence
            let evidence = evidence(record)
            return ActivityRow(
                id: occurrence > 1 ? "\(base)#\(occurrence)" : base,
                segment: .recent,
                verdictWord: RecentAlertWording.verdictWord(record.verdict),
                verdictSymbol: RecentAlertWording.symbolName(record.verdict),
                verdictGroup: ActivityVerdictGroup(record.verdict),
                programName: RecentAlertWording.programName(record),
                programPath: record.program ?? "",
                hostOnly: record.host ?? record.ip ?? "",
                destination: RecentAlertWording.destination(record),
                source: ActivitySource(record.source),
                timeWord: RecentAlertWording.timeWord(record),
                fullTimeWord: record.time,
                ruleWord: evidence.word,
                ruleSymbol: evidence.symbol,
                accessibilityLabel: RecentAlertWording.accessibilityLabel(record),
                recordIndex: index,
                ledgerID: record.ledgerID)
        }
    }

    /// Saved-decision rows in entry order (newest first as read). Stored `ask` reads as
    /// Left through the ledger decoder; legacy `failure` reads as Fallback.
    public static func savedRows(
        _ entries: [LedgerEntry], coralRuleIDs: Set<String>?,
        currentRules: [String: LuLuRule]?
    ) -> [ActivityRow] {
        entries.enumerated().map { index, entry in
            let evidence = evidence(entry, coralRuleIDs: coralRuleIDs, currentRules: currentRules)
            let verdict = savedVerdict(entry.decision.verdict)
            let destination = "\(entry.rule.host):\(entry.rule.port)"
            let fullTime = DisplayText.time(entry.decided)
            let time = fullTime.split(separator: " ").last.map(String.init) ?? fullTime
            let label =
                "\(verdict.word), \(savedProgramName(entry.rule)), \(destination), "
                + "\(ActivitySource(entry.decision.source).word), \(fullTime), \(evidence.word), "
                + (entry.applied ? "Applied" : "Not applied")
            return ActivityRow(
                id: "saved-\(entry.id)",
                segment: .saved,
                verdictWord: verdict.word,
                verdictSymbol: verdict.symbol,
                verdictGroup: ActivityVerdictGroup(entry.decision.verdict),
                programName: savedProgramName(entry.rule),
                programPath: entry.rule.path,
                hostOnly: entry.rule.host,
                destination: destination,
                source: ActivitySource(entry.decision.source),
                timeWord: time,
                fullTimeWord: fullTime,
                ruleWord: evidence.word,
                ruleSymbol: evidence.symbol,
                accessibilityLabel: label,
                entryIndex: index,
                ledgerID: entry.id,
                applied: entry.applied)
        }
    }

    /// The recorded evidence for one listener event. An empty id counts as absent, and a
    /// saved id alone can be a preexisting rule, so it reads as confirmed only.
    public static func evidence(_ record: LogRecord) -> RuleEvidence {
        if let ruleUUID = record.ruleUUID, !ruleUUID.isEmpty { return .created }
        if let saved = record.savedRuleUUID, !saved.isEmpty { return .confirmed }
        return .none
    }

    /// The recorded evidence for one saved decision. Only an id recorded as Coral's own
    /// reads as created; a recorded id found in the current rules reads as confirmed, a
    /// recorded id missing there as absent now, and unreadable evidence as unknown.
    public static func evidence(
        _ entry: LedgerEntry, coralRuleIDs: Set<String>?, currentRules: [String: LuLuRule]?
    ) -> RuleEvidence {
        let uuid = entry.rule.uuid
        guard !uuid.isEmpty else { return .none }
        guard let coralRuleIDs else { return .unknown }
        if coralRuleIDs.contains(uuid) { return .created }
        guard let currentRules else { return .unknown }
        return currentRules[uuid] != nil ? .confirmed : .absentNow
    }

    /// The whole segment through every filter at once. Program text matches the name or
    /// the path, host text the host or the destination, both case-insensitive.
    public static func filtered(
        _ rows: [ActivityRow], _ filter: ActivityFilter
    ) -> [ActivityRow] {
        let program = filter.program.trimmingCharacters(in: .whitespaces).lowercased()
        let host = filter.host.trimmingCharacters(in: .whitespaces).lowercased()
        return rows.filter { row in
            if !program.isEmpty,
                !row.programName.lowercased().contains(program),
                !row.programPath.lowercased().contains(program)
            {
                return false
            }
            if !host.isEmpty,
                !row.hostOnly.lowercased().contains(host),
                !row.destination.lowercased().contains(host)
            {
                return false
            }
            return filter.verdict.matches(row.verdictGroup)
                && filter.source.matches(row.source)
        }
    }

    public static func pageCount(total: Int) -> Int {
        max(1, (total + pageSize - 1) / pageSize)
    }

    public static func clampedPage(_ page: Int, total: Int) -> Int {
        min(max(page, 0), pageCount(total: total) - 1)
    }

    public static func pageRows(_ rows: [ActivityRow], page: Int) -> [ActivityRow] {
        let page = clampedPage(page, total: rows.count)
        return Array(rows.dropFirst(page * pageSize).prefix(pageSize))
    }

    /// The page holding one row id in a filtered set, or zero when it is not there.
    public static func pageIndex(containing rowID: String, in rows: [ActivityRow]) -> Int {
        guard let index = rows.firstIndex(where: { $0.id == rowID }) else { return 0 }
        return index / pageSize
    }

    public static func rangeText(total: Int, page: Int) -> String {
        guard total > 0 else { return "No decisions" }
        let page = clampedPage(page, total: total)
        let first = page * pageSize + 1
        let last = min(total, (page + 1) * pageSize)
        return "\(first) to \(last) of \(total)"
    }

    /// Keeps a selection by stable id across a refresh, falling back to the first row.
    public static func restoredSelection(
        _ previous: String?, in rows: [ActivityRow]
    ) -> String? {
        if let previous, rows.contains(where: { $0.id == previous }) { return previous }
        return rows.first?.id
    }

    /// A judge score as two decimals, the way `coral log` prints it.
    public static func scoreWord(_ value: Double) -> String {
        let cents = Int((value * 100).rounded())
        let sign = cents < 0 ? "-" : ""
        let amount = abs(cents)
        let fraction = amount % 100
        return "\(sign)\(amount / 100).\(fraction < 10 ? "0" : "")\(fraction)"
    }

    public static func clampedScore(_ value: Double) -> Double {
        min(1, max(0, value))
    }

    private static func savedProgramName(_ rule: LuLuRule) -> String {
        if !rule.name.isEmpty { return DisplayText.clean(rule.name) }
        let fromPath = URL(filePath: rule.path).lastPathComponent
        return fromPath.isEmpty ? "Unknown program" : fromPath
    }

    private static func savedVerdict(_ verdict: CoralCore.Verdict) -> (word: String, symbol: String) {
        switch verdict {
        case .allow: ("Allow", "checkmark.circle")
        case .block: ("Block", "xmark.octagon")
        case .leave: ("Left", "hand.raised")
        }
    }
}
