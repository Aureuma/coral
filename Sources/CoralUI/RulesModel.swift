import CoralCore
import CoralMac
import Darwin
import Foundation

/// The three Rules timelines, in picker order.
public enum RulesSegment: String, CaseIterable, Sendable {
    case policy, owner, lulu

    public var title: String {
        switch self {
        case .policy: "Policy"
        case .owner: "Owner decisions"
        case .lulu: "LuLu"
        }
    }
}

/// One connection the owner decided, as the word shared by ledger choices and LuLu rules.
public struct OwnerConnection: Hashable, Sendable {
    public var key, path, host, port: String
    public var action: RuleAction

    public init(_ choice: OwnerChoice) {
        key = choice.key
        path = choice.path
        host = choice.host
        port = choice.port
        action = choice.action
    }

    public init(_ rule: LuLuRule) {
        key = rule.key
        path = rule.path
        host = rule.host
        port = rule.port
        action = rule.action
    }
}

/// Where a LuLu rule's recorded event lives in Activity, linked by exact rule UUID only.
public struct ActivityJump: Equatable, Sendable {
    public var segment: ActivitySegment
    public var rowID: String

    public init(segment: ActivitySegment, rowID: String) {
        self.segment = segment
        self.rowID = rowID
    }
}

/// The tint a row symbol takes. Meaning always pairs with icon and label, never color alone.
public enum RuleTint: String, Equatable, Sendable {
    case red, green, gray, amber
}

/// One row in a Rules list, whichever segment it came from.
public struct RuleListRow: Identifiable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var subtitle: String
    public var detail: String
    public var symbol: String
    public var tint: RuleTint
    public var badgeSymbol: String?
    public var tags: [String]
    /// Lowercased text the segment search matches against.
    public var searchText: String

    public init(
        id: String, title: String, subtitle: String, detail: String, symbol: String,
        tint: RuleTint, badgeSymbol: String? = nil, tags: [String] = [], searchText: String
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.detail = detail
        self.symbol = symbol
        self.tint = tint
        self.badgeSymbol = badgeSymbol
        self.tags = tags
        self.searchText = searchText
    }
}

/// One disclosure group: a program (by key and path, never merged by name alone), every
/// program, or one signer.
public struct RuleListGroup: Identifiable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var caption: String
    public var rows: [RuleListRow]

    public init(id: String, title: String, caption: String, rows: [RuleListRow]) {
        self.id = id
        self.title = title
        self.caption = caption
        self.rows = rows
    }
}

/// Everything the inspector shows for one policy entry repeated under one program.
public struct PolicyRuleDetail: Equatable, Sendable {
    public var tierWord: String
    public var index: Int
    public var reason: String
    public var hostsLine: String
    public var anyHost: Bool
    public var portsLine: String
    public var programs: [String]
    public var signer: String?
    public var requireSigner: Bool
    public var bundleIDs: [String]
    public var expiresHours: Int?
    public var priority: Bool

    public init(
        tierWord: String, index: Int, reason: String, hostsLine: String, anyHost: Bool,
        portsLine: String, programs: [String], signer: String?, requireSigner: Bool,
        bundleIDs: [String], expiresHours: Int?, priority: Bool
    ) {
        self.tierWord = tierWord
        self.index = index
        self.reason = reason
        self.hostsLine = hostsLine
        self.anyHost = anyHost
        self.portsLine = portsLine
        self.programs = programs
        self.signer = signer
        self.requireSigner = requireSigner
        self.bundleIDs = bundleIDs
        self.expiresHours = expiresHours
        self.priority = priority
    }
}

/// Everything the inspector shows for one recorded owner decision.
public struct OwnerRuleDetail: Equatable, Sendable {
    public var choice: OwnerChoice
    public var expired: Bool
    /// Whether a matching rule stands in LuLu now; nil when the rules could not be read.
    public var inLuLuNow: Bool?

    public init(choice: OwnerChoice, expired: Bool, inLuLuNow: Bool?) {
        self.choice = choice
        self.expired = expired
        self.inLuLuNow = inLuLuNow
    }

    public var actionWord: String { choice.action == .block ? "Owner Block" : "Owner Allow" }
}

/// What a LuLu rule's recorded evidence says about who saved it.
public enum LuLuAttribution: Equatable, Sendable {
    case createdActive
    case createdInactive(String)
    case ownerBlock
    case ownerAllow
    case plain
    case unknown

    public var word: String {
        switch self {
        case .createdActive: "Created by Coral"
        case .createdInactive: "Created by Coral (not active)"
        case .ownerBlock: "Owner Block"
        case .ownerAllow: "Owner Allow"
        case .plain: "No evidence of a rule"
        case .unknown: "Unknown"
        }
    }

    public var symbol: String {
        switch self {
        case .createdActive, .createdInactive: "doc.badge.plus"
        case .ownerBlock, .ownerAllow: "person.fill"
        case .plain: "minus"
        case .unknown: "questionmark.circle"
        }
    }

    /// True only for an enabled, unexpired Coral rule with no unresolved lifetime.
    public var isCreatedActive: Bool { self == .createdActive }
}

/// Everything the inspector shows for one LuLu rule.
public struct LuLuRuleDetail: Equatable, Sendable {
    public var rule: LuLuRule
    public var kindWord: String
    public var scopeWord: String
    public var matchWord: String
    public var attribution: LuLuAttribution

    public init(
        rule: LuLuRule, kindWord: String, scopeWord: String, matchWord: String,
        attribution: LuLuAttribution
    ) {
        self.rule = rule
        self.kindWord = kindWord
        self.scopeWord = scopeWord
        self.matchWord = matchWord
        self.attribution = attribution
    }
}

/// One labeled fact in the Policy details card.
public struct RuleFact: Equatable, Sendable, Identifiable {
    public var label: String
    public var value: String

    public var id: String { label }

    public init(label: String, value: String) {
        self.label = label
        self.value = value
    }
}

/// Pure grouping, search and attribution for the Rules screen.
public enum RulesModel {
    // MARK: Policy

    /// Policy entries grouped for display: general entries under All programs, signer-only
    /// entries under their signer, named entries under each program path they name (repeated
    /// with the same tier index), never-matching paths together. Within a group, priority
    /// allows come first, then blocks, then allows, each in file order.
    public static func policyGroups(policy: Policy, home: String) -> [RuleListGroup] {
        var pending: [(rank: Int, row: RuleListRow, bucket: Bucket)] = []
        var signerOrder: [String] = []
        var programOrder: [String] = []
        for (tierWord, entries) in [("Block", policy.block), ("Allow", policy.allow)] {
            for (index, entry) in entries.enumerated() {
                let rank =
                    entry.overGeneralBlocks && tierWord == "Allow" ? 0 : (tierWord == "Block" ? 1 : 2)
                for target in targets(of: entry) {
                    let row = policyRow(
                        entry, tierWord: tierWord, index: index, targetKey: target.key)
                    pending.append((rank, row, target.bucket))
                    switch target.bucket {
                    case .general, .never:
                        break
                    case .signer(let signer):
                        if !signerOrder.contains(signer) { signerOrder.append(signer) }
                    case .program(let path):
                        if !programOrder.contains(path) { programOrder.append(path) }
                    }
                }
            }
        }
        var general: [RuleListRow] = []
        var neverRows: [RuleListRow] = []
        var signerRows: [String: [RuleListRow]] = [:]
        var programRows: [String: [RuleListRow]] = [:]
        for item in pending.sorted(by: { $0.rank < $1.rank }) {
            switch item.bucket {
            case .general: general.append(item.row)
            case .never: neverRows.append(item.row)
            case .signer(let signer): signerRows[signer, default: []].append(item.row)
            case .program(let path): programRows[path, default: []].append(item.row)
            }
        }

        var groups: [RuleListGroup] = []
        if !general.isEmpty {
            groups.append(
                RuleListGroup(
                    id: "policy-general", title: "All programs",
                    caption: "Applies to every program", rows: general))
        }
        for signer in signerOrder.sorted() {
            groups.append(
                RuleListGroup(
                    id: "policy-signer-\(signer)", title: "Signer: \(DisplayText.clean(signer))",
                    caption: "Matches only this signer", rows: signerRows[signer] ?? []))
        }
        if !neverRows.isEmpty {
            groups.append(
                RuleListGroup(
                    id: "policy-never", title: "Programs that never match",
                    caption: "Paths that can never match a real program", rows: neverRows))
        }
        for path in programOrder {
            groups.append(
                RuleListGroup(
                    id: "policy-program-\(path)", title: programName(path: path),
                    caption: shownUnderHome(path, home: home), rows: programRows[path] ?? []))
        }
        return groups
    }

    private enum Bucket: Equatable {
        case general
        case never
        case signer(String)
        case program(String)

        var key: String {
            switch self {
            case .general: "all"
            case .never: "never"
            case .signer(let signer): "signer-\(signer)"
            case .program(let path): "program-\(path)"
            }
        }
    }

    private static func targets(
        of entry: PolicyEntry
    ) -> [(bucket: Bucket, key: String)] {
        if entry.programs.isEmpty, entry.signer == nil {
            return [(.general, "all")]
        }
        if entry.programs.isEmpty, let signer = entry.signer {
            return [(.signer(signer), "signer-\(signer)")]
        }
        return entry.programs.map { pattern in
            if let path = pattern.shownPath {
                return (.program(path), "program-\(path)")
            }
            return (.never, "never")
        }
    }

    private static func policyRow(
        _ entry: PolicyEntry, tierWord: String, index: Int, targetKey: String
    ) -> RuleListRow {
        var tags: [String] = []
        if entry.overGeneralBlocks {
            tags.append(tierWord == "Allow" ? "Priority allow" : "Priority")
        }
        if entry.anyHost { tags.append("Any host") }
        if let hours = entry.expiresHours {
            tags.append(hours == 1 ? "Expires in 1 hour" : "Expires in \(hours) hours")
        }
        let reason = DisplayText.clean(entry.reason)
        let title = reason.isEmpty ? "\(tierWord) entry" : reason
        var subtitle = hostsLine(entry)
        if !entry.ports.isEmpty, subtitle != "Every host" {
            subtitle += " · ports \(portsLine(entry))"
        }
        let haystack = [
            tierWord, reason, subtitle, portsLine(entry),
            entry.signer ?? "", entry.bundleIDs.joined(separator: " "),
            entry.programs.compactMap(\.shownPath).joined(separator: " "),
        ]
        .joined(separator: " ")
        .lowercased()
        return RuleListRow(
            id: "policy-\(tierWord.lowercased())-\(index)-\(targetKey)",
            title: title,
            subtitle: subtitle,
            detail:
                "\(tierWord) \(index): \(reason), \(subtitle), "
                + (tags.isEmpty ? "no flags" : tags.joined(separator: ", ")),
            symbol: tierWord == "Allow" ? "checkmark.circle" : "xmark.octagon",
            tint: tierWord == "Allow" ? .green : .red,
            tags: tags,
            searchText: haystack)
    }

    /// The detail for one policy row id, as built by `policyGroups`.
    public static func policyDetail(forRowID id: String, in policy: Policy) -> PolicyRuleDetail? {
        for (tierWord, entries) in [("Block", policy.block), ("Allow", policy.allow)] {
            for (index, entry) in entries.enumerated() {
                let detail = policyDetail(entry, tierWord: tierWord, index: index)
                for target in targets(of: entry) {
                    if policyRow(entry, tierWord: tierWord, index: index, targetKey: target.key).id == id {
                        return detail
                    }
                }
            }
        }
        return nil
    }

    public static func policyDetail(
        _ entry: PolicyEntry, tierWord: String, index: Int
    ) -> PolicyRuleDetail {
        PolicyRuleDetail(
            tierWord: tierWord,
            index: index,
            reason: DisplayText.clean(entry.reason),
            hostsLine: hostsLine(entry),
            anyHost: entry.anyHost,
            portsLine: portsLine(entry),
            programs: entry.programs.map { $0.shownPath ?? "(never matches)" },
            signer: entry.signer.map { DisplayText.clean($0) },
            requireSigner: entry.requireSigner,
            bundleIDs: entry.bundleIDs.map { DisplayText.clean($0) },
            expiresHours: entry.expiresHours,
            priority: entry.overGeneralBlocks)
    }

    /// The Policy details facts: statement, undecided rule, shared hosts, about texts,
    /// cutoffs, old keys and entry warnings (the last two only when present).
    public static func policyFacts(_ policy: Policy) -> [RuleFact] {
        var facts = [
            RuleFact(
                label: "Statement",
                value: policy.statement.isEmpty
                    ? "Not recorded." : DisplayText.clean(policy.statement)),
            RuleFact(
                label: "When nothing decides",
                value: policy.onUndecided == .leave ? "leave" : "allow_all"),
            RuleFact(
                label: "Shared hosts",
                value: policy.sharedHosts.isEmpty
                    ? "Not recorded."
                    : policy.sharedHosts.map { DisplayText.clean($0) }.joined(separator: ", ")),
        ]
        if !policy.about.isEmpty {
            let lines = policy.about.map { about in
                let paths = about.programs.map { $0.shownPath ?? "(never matches)" }
                let who = paths.joined(separator: ", ")
                let signer = about.signer.map { " (signer \($0))" } ?? ""
                return "\(who)\(signer): \(DisplayText.clean(about.text))"
            }
            facts.append(RuleFact(label: "About texts", value: lines.joined(separator: "\n")))
        }
        let cutoffs = policy.cutoffs
        facts.append(
            RuleFact(
                label: "Cutoffs",
                value: [
                    "block_telemetry \(ActivityModel.scoreWord(cutoffs.blockTelemetry))",
                    "block_forbidden \(ActivityModel.scoreWord(cutoffs.blockForbidden))",
                    "allow_telemetry_max \(ActivityModel.scoreWord(cutoffs.allowTelemetryMax))",
                    "allow_forbidden_max \(ActivityModel.scoreWord(cutoffs.allowForbiddenMax))",
                    "allow_expected_min \(ActivityModel.scoreWord(cutoffs.allowExpectedMin))",
                    "allow_known_min \(ActivityModel.scoreWord(cutoffs.allowKnownMin))",
                ].joined(separator: "\n")))
        if !policy.oldKeys.isEmpty {
            facts.append(
                RuleFact(
                    label: "Old keys without effect",
                    value: policy.oldKeys.joined(separator: ", ")))
        }
        if !policy.entryWarnings.isEmpty {
            facts.append(
                RuleFact(
                    label: "Warnings",
                    value: policy.entryWarnings.map { DisplayText.clean($0) }.joined(separator: "\n")))
        }
        return facts
    }

    /// Host patterns as one line, as `coral policy check` describes them.
    public static func hostsLine(_ entry: PolicyEntry) -> String {
        if entry.hosts.isEmpty {
            return entry.anyHost ? "Every host and address" : "Every host"
        }
        return entry.hosts.map(hostWord).joined(separator: ", ")
    }

    public static func hostWord(_ pattern: HostPattern) -> String {
        switch pattern {
        case .any: "every host"
        case .name(let name): DisplayText.clean(name)
        case .address(let address): address.description
        case .range(let bytes, let prefix): "\(ipText(bytes))/\(prefix)"
        }
    }

    private static func ipText(_ bytes: [UInt8]) -> String {
        var buffer = [UInt8](repeating: 0, count: 64)
        let family: Int32 = bytes.count == 16 ? AF_INET6 : AF_INET
        let ok = bytes.withUnsafeBytes { source in
            buffer.withUnsafeMutableBytes { target in
                inet_ntop(family, source.baseAddress, target.baseAddress, socklen_t(target.count)) != nil
            }
        }
        guard ok else { return bytes.map { String($0, radix: 16) }.joined(separator: ":") }
        return String(decoding: buffer.prefix { $0 != 0 }, as: UTF8.self)
    }

    /// Port ranges as one line, or all ports when none are named.
    public static func portsLine(_ entry: PolicyEntry) -> String {
        if entry.ports.isEmpty { return "All ports" }
        return entry.ports.map { $0.count == 1 ? "\($0.lowerBound)" : "\($0.lowerBound)-\($0.upperBound)" }
            .joined(separator: ", ")
    }

    // MARK: Owner decisions

    /// Recorded owner choices grouped by program key and path, in recorded order.
    public static func ownerGroups(
        choices: [OwnerChoice], now: Date, home: String
    ) -> [RuleListGroup] {
        var order: [String] = []
        var titles: [String: String] = [:]
        var captions: [String: String] = [:]
        var grouped: [String: [RuleListRow]] = [:]
        var seen: [String: Int] = [:]
        for choice in choices {
            let groupID = "owner-group-\(choice.key)-\(choice.path)"
            if grouped[groupID] == nil {
                grouped[groupID] = []
                order.append(groupID)
                titles[groupID] = programName(path: choice.path, fallback: choice.key)
                captions[groupID] = shownUnderHome(choice.path, home: home)
            }
            let base =
                "owner-\(choice.key)-\(choice.path)-\(choice.host)-\(choice.port)-\(choice.action.rawValue)"
            let occurrence = (seen[base] ?? 0) + 1
            seen[base] = occurrence
            let expired = isExpired(unix: choice.expiration, now: now)
            let word = choice.action == .block ? "Owner Block" : "Owner Allow"
            let destination = "\(choice.host):\(choice.port)"
            var subtitle = destination
            if let expiration = choice.expiration, expiration > 0 {
                subtitle +=
                    expired
                    ? " · expired \(DisplayText.time(epochDate(expiration)))"
                    : " · expires \(DisplayText.time(epochDate(expiration)))"
            }
            grouped[groupID]?.append(
                RuleListRow(
                    id: occurrence > 1 ? "\(base)#\(occurrence)" : base,
                    title: word,
                    subtitle: subtitle,
                    detail:
                        "\(word), \(programName(path: choice.path, fallback: choice.key)), "
                        + "\(destination)\(expired ? ", expired" : "")",
                    symbol: "person.fill",
                    tint: choice.action == .block ? .red : .green,
                    tags: expired ? ["Expired"] : [],
                    searchText:
                        "\(choice.key) \(choice.path) \(choice.host) \(choice.port) \(word)"
                        .lowercased()))
        }
        return order.map {
            RuleListGroup(
                id: $0, title: titles[$0] ?? "", caption: captions[$0] ?? "", rows: grouped[$0] ?? [])
        }
    }

    /// The detail for one owner row id, as built by `ownerGroups`.
    public static func ownerDetail(
        forRowID id: String, in choices: [OwnerChoice], luluRules: [LuLuRule]?, now: Date
    ) -> OwnerRuleDetail? {
        var seen: [String: Int] = [:]
        for choice in choices {
            let base =
                "owner-\(choice.key)-\(choice.path)-\(choice.host)-\(choice.port)-\(choice.action.rawValue)"
            let occurrence = (seen[base] ?? 0) + 1
            seen[base] = occurrence
            if (occurrence > 1 ? "\(base)#\(occurrence)" : base) == id {
                return ownerDetail(choice, luluRules: luluRules, now: now)
            }
        }
        return nil
    }

    public static func ownerDetail(
        _ choice: OwnerChoice, luluRules: [LuLuRule]?, now: Date
    ) -> OwnerRuleDetail {
        let inLuLuNow = luluRules.map { rules in
            rules.contains { OwnerConnection($0) == OwnerConnection(choice) }
        }
        return OwnerRuleDetail(
            choice: choice, expired: isExpired(unix: choice.expiration, now: now),
            inLuLuNow: inLuLuNow)
    }

    // MARK: LuLu rules

    /// LuLu rules grouped by program key and path (keys sorted, archive order inside),
    /// labeled with the attribution their recorded evidence supports.
    public static func luluGroups(
        rules: [LuLuRule], coralRuleIDs: Set<String>?, ownerConnections: Set<OwnerConnection>?,
        now: Date, home: String
    ) -> [RuleListGroup] {
        var grouped: [String: [RuleListRow]] = [:]
        var titles: [String: String] = [:]
        var captions: [String: String] = [:]
        var seen: [String: Int] = [:]
        for rule in rules {
            let groupID = "lulu-group-\(rule.key)-\(rule.path)"
            if grouped[groupID] == nil {
                grouped[groupID] = []
                titles[groupID] =
                    rule.name.isEmpty
                    ? programName(path: rule.path, fallback: rule.key) : DisplayText.clean(rule.name)
                captions[groupID] = shownUnderHome(rule.path, home: home)
            }
            let attribution = attribution(
                rule, coralRuleIDs: coralRuleIDs, ownerConnections: ownerConnections, now: now)
            let base =
                rule.uuid.isEmpty
                ? "lulu-\(rule.key)-\(rule.path)-\(rule.host)-\(rule.port)-\(rule.action.rawValue)"
                : "lulu-\(rule.uuid)"
            let occurrence = (seen[base] ?? 0) + 1
            seen[base] = occurrence
            grouped[groupID]?.append(
                luluRow(
                    rule, attribution: attribution, now: now,
                    id: occurrence > 1 ? "\(base)#\(occurrence)" : base))
        }
        return grouped.keys.sorted().map {
            RuleListGroup(
                id: $0, title: titles[$0] ?? "", caption: captions[$0] ?? "", rows: grouped[$0] ?? [])
        }
    }

    private static func luluRow(
        _ rule: LuLuRule, attribution: LuLuAttribution, now: Date, id: String
    ) -> RuleListRow {
        var tags: [String] = []
        if attribution.isCreatedActive { tags.append("Created by Coral") }
        if rule.disabled { tags.append("Disabled") }
        if rule.temporary { tags.append("Temporary") }
        if isExpired(unix: rule.expiration, now: now) { tags.append("Expired") }
        if unresolvedLifetime(rule) { tags.append("Unknown lifetime") }
        if attribution == .unknown { tags.append("Attribution unknown") }
        let destination = "\(rule.endpointHost ?? rule.host):\(rule.port)"
        let owner = attribution == .ownerBlock || attribution == .ownerAllow
        let name =
            rule.name.isEmpty
            ? programName(path: rule.path, fallback: rule.key) : DisplayText.clean(rule.name)
        return RuleListRow(
            id: id,
            title: name,
            subtitle: destination,
            detail:
                "\(attribution.word), \(name), \(destination)"
                + (tags.isEmpty ? "" : ", \(tags.joined(separator: ", "))"),
            symbol: owner ? "person.fill" : (rule.action == .allow ? "checkmark.circle" : "xmark.octagon"),
            tint: rule.action == .allow ? .green : .red,
            badgeSymbol: attribution.isCreatedActive ? "doc.badge.plus" : nil,
            tags: tags,
            searchText:
                "\(rule.key) \(rule.path) \(rule.name) \(rule.host) \(rule.endpointHost ?? "") "
                + "\(rule.port) \(rule.uuid) \(DisplayText.signer(rule.signer)) "
                + "\(rule.action.rawValue) \(attribution.word)".lowercased())
    }

    /// The detail for one LuLu row id, as built by `luluGroups`.
    public static func luluDetail(
        forRowID id: String, in rules: [LuLuRule], coralRuleIDs: Set<String>?,
        ownerConnections: Set<OwnerConnection>?, now: Date
    ) -> LuLuRuleDetail? {
        var seen: [String: Int] = [:]
        for rule in rules {
            let base =
                rule.uuid.isEmpty
                ? "lulu-\(rule.key)-\(rule.path)-\(rule.host)-\(rule.port)-\(rule.action.rawValue)"
                : "lulu-\(rule.uuid)"
            let occurrence = (seen[base] ?? 0) + 1
            seen[base] = occurrence
            if (occurrence > 1 ? "\(base)#\(occurrence)" : base) == id {
                return luluDetail(
                    rule, coralRuleIDs: coralRuleIDs, ownerConnections: ownerConnections, now: now)
            }
        }
        return nil
    }

    public static func luluDetail(
        _ rule: LuLuRule, coralRuleIDs: Set<String>?, ownerConnections: Set<OwnerConnection>?,
        now: Date
    ) -> LuLuRuleDetail {
        LuLuRuleDetail(
            rule: rule,
            kindWord: kindWord(rule.kind),
            scopeWord: scopeWord(rule.scope),
            matchWord: matchWord(rule.matchType),
            attribution: attribution(
                rule, coralRuleIDs: coralRuleIDs, ownerConnections: ownerConnections, now: now))
    }

    /// Only an enabled, unexpired Coral rule with no unresolved lifetime reads as created;
    /// missing attribution data reads as unknown.
    public static func attribution(
        _ rule: LuLuRule, coralRuleIDs: Set<String>?, ownerConnections: Set<OwnerConnection>?,
        now: Date
    ) -> LuLuAttribution {
        guard let coralRuleIDs else { return .unknown }
        if !rule.uuid.isEmpty, coralRuleIDs.contains(rule.uuid) {
            if rule.disabled { return .createdInactive("disabled") }
            if isExpired(unix: rule.expiration, now: now) { return .createdInactive("expired") }
            if unresolvedLifetime(rule) { return .createdInactive("lifetime unknown") }
            return .createdActive
        }
        if let ownerConnections, ownerConnections.contains(OwnerConnection(rule)) {
            return rule.action == .block ? .ownerBlock : .ownerAllow
        }
        return .plain
    }

    public static func unresolvedLifetime(_ rule: LuLuRule) -> Bool {
        rule.temporary && rule.expiration == nil && rule.pid == nil
    }

    public static func kindWord(_ kind: Int) -> String {
        switch kind {
        case 0: "default"
        case 1: "apple"
        case 2: "baseline"
        case 3: "user"
        case 4: "passive"
        case 5: "recent"
        default: "unknown(\(kind))"
        }
    }

    public static func scopeWord(_ scope: Int?) -> String {
        switch scope {
        case nil, 0: "process"
        case 1: "endpoint"
        case 2: "also covers child processes"
        case let other?: "unknown(\(other))"
        }
    }

    public static func matchWord(_ match: MatchType) -> String {
        switch match {
        case .exact: "exact"
        case .regex: "regex"
        case .cidr: "cidr"
        case .glob: "glob"
        case .other: "other"
        }
    }

    // MARK: Search and jumps

    /// Groups through one case-insensitive search over each row's searchable text.
    public static func filtered(
        _ groups: [RuleListGroup], search: String
    ) -> [RuleListGroup] {
        let needle = search.trimmingCharacters(in: .whitespaces).lowercased()
        guard !needle.isEmpty else { return groups }
        return groups.compactMap { group in
            let rows = group.rows.filter { $0.searchText.contains(needle) }
            return rows.isEmpty
                ? nil
                : RuleListGroup(id: group.id, title: group.title, caption: group.caption, rows: rows)
        }
    }

    /// Recorded-event jumps by exact rule UUID: recent alerts first, then saved decisions.
    /// An empty UUID never links.
    public static func activityJumps(
        recent: [LogRecord], saved: [LedgerEntry]
    ) -> [String: ActivityJump] {
        var jumps: [String: ActivityJump] = [:]
        let rows = ActivityModel.recentRows(recent)
        for (record, row) in zip(recent, rows) {
            for uuid in [record.ruleUUID, record.savedRuleUUID] {
                guard let uuid, !uuid.isEmpty, jumps[uuid] == nil else { continue }
                jumps[uuid] = ActivityJump(segment: .recent, rowID: row.id)
            }
        }
        for entry in saved where !entry.rule.uuid.isEmpty && jumps[entry.rule.uuid] == nil {
            jumps[entry.rule.uuid] = ActivityJump(segment: .saved, rowID: "saved-\(entry.id)")
        }
        return jumps
    }

    // MARK: Words

    public static func isExpired(unix: Int?, now: Date) -> Bool {
        guard let unix, unix > 0 else { return false }
        return epochDate(unix) < now
    }

    /// A Unix time as local text, or the missing-value word when there is none.
    public static func expiresWord(unix: Int?) -> String {
        guard let unix, unix > 0 else { return "Not recorded." }
        return DisplayText.time(epochDate(unix))
    }

    private static func epochDate(_ unix: Int) -> Date {
        Date(timeIntervalSince1970: TimeInterval(unix))
    }

    /// The last path component, or the fallback when the path has none.
    public static func programName(path: String, fallback: String = "") -> String {
        let cleaned = DisplayText.clean(path)
        let last = URL(filePath: cleaned).lastPathComponent
        if !last.isEmpty, last != "/" { return last }
        return fallback.isEmpty ? "Unknown program" : DisplayText.clean(fallback)
    }

    /// The path with the home folder shortened to `~`, for group captions.
    public static func shownUnderHome(_ path: String, home: String) -> String {
        let cleaned = DisplayText.clean(path)
        guard !home.isEmpty, home != "/",
            cleaned == home || cleaned.hasPrefix(home + "/")
        else { return cleaned }
        return "~" + String(cleaned.dropFirst(home.count))
    }
}
