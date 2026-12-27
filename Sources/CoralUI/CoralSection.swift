/// The six window sections, in sidebar order.
public enum CoralSection: String, CaseIterable, Identifiable, Sendable {
    case overview, activity, rules, judge, health, help

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .overview: "Overview"
        case .activity: "Activity"
        case .rules: "Rules"
        case .judge: "Judge"
        case .health: "Permissions & Health"
        case .help: "Updates & Help"
        }
    }

    public var symbol: String {
        switch self {
        case .overview: "gauge.medium"
        case .activity: "clock"
        case .rules: "list.bullet.rectangle"
        case .judge: "slider.horizontal.3"
        case .health: "checkmark.shield"
        case .help: "questionmark.circle"
        }
    }
}
