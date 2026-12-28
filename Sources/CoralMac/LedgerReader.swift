import CoralCore
import Foundation
import SQLite3

/// Read-only access to `coral.db` for screens that only look. Opens the existing file
/// read-only: no creation, migration, permission change or write of any kind. A missing
/// file reads as empty; a damaged, busy or newer-schema file throws. Row decoding is the
/// ledger's own, shared with `Ledger`, so the saved words mean the same in both places.
public enum LedgerReader {
    /// Every entry, newest first: `decided` descending, then `id` descending, as `coral log`.
    public static func entries(at database: URL) throws -> [LedgerEntry] {
        try withDatabase(at: database) { db in
            try db.rows(
                "SELECT \(Ledger.entryColumns) FROM entries ORDER BY decided DESC, id DESC",
                [], Ledger.entry)
        } ?? []
    }

    /// One entry's history in insertion order, as `coral log ID` lists it. A missing ledger
    /// or entry reads as no history.
    public static func history(entryID: Int64, at database: URL) throws -> [LedgerHistory] {
        try withDatabase(at: database) { db in
            let sql = """
                SELECT decided, verdict, source, reason, scores_json, applied
                FROM history WHERE entry_id = ? ORDER BY id
                """
            return try db.rows(sql, [.integer(entryID)]) { row in
                let stored = StoredDecision(
                    verdict: row.text(1), source: row.text(2), reason: row.text(3),
                    scores: try Ledger.value(StoredScores.self, row.text(4)), basis: nil)
                return LedgerHistory(
                    decided: row.date(0), decision: try stored.decision(), applied: row.integer(5) != 0)
            }
        } ?? []
    }

    /// The rule ids recorded as saved by Coral, as `Ledger.coralRuleIDs` reads them. A ledger
    /// from before the `coral_rules` table keeps the applied-history evidence only.
    public static func coralRuleIDs(at database: URL) throws -> Set<String> {
        try withDatabase(at: database) { db in
            let tables = try db.rows(
                "SELECT name FROM sqlite_master WHERE name = 'coral_rules'"
            ) { $0.text(0) }
            var sql = """
                SELECT json_extract(rule_json, '$.uuid') FROM entries
                WHERE source <> 'owner'
                  AND (applied = 1 OR id IN (SELECT entry_id FROM history WHERE applied = 1))
                """
            if !tables.isEmpty { sql += "\nUNION SELECT rule_id FROM coral_rules" }
            return Set(try db.rows(sql) { $0.text(0) })
        } ?? []
    }

    /// The owner's recorded choices, in entry order, as `Ledger.ownerChoices` reads them.
    /// A missing ledger reads as no choices.
    public static func ownerChoices(at database: URL) throws -> [OwnerChoice] {
        try withDatabase(at: database) { db in
            let sql = """
                SELECT identity_key, identity_path, identity_host, identity_port, verdict, rule_json FROM entries
                WHERE source = 'owner' AND verdict IN ('allow', 'block') ORDER BY id
                """
            return try db.rows(sql) { row in
                OwnerChoice(
                    key: row.text(0), path: row.text(1), host: row.text(2), port: row.text(3),
                    action: row.text(4) == "allow" ? .allow : .block,
                    expiration: try Ledger.value(StoredRule.self, row.text(5)).rule.expiration)
            }
        } ?? []
    }

    /// Runs `work` on a read-only connection, or returns nil when there is no ledger file.
    private static func withDatabase<Result>(
        at database: URL, _ work: (Database) throws -> Result
    ) throws -> Result? {
        let path = database.path(percentEncoded: false)
        guard FileManager.default.fileExists(atPath: path) else { return nil }
        let db = try Database(path, readOnly: true)
        sqlite3_busy_timeout(db.handle, 5000)
        let version = try db.rows("PRAGMA user_version") { $0.integer(0) }.first ?? 0
        if version > Ledger.schemaVersion {
            throw LedgerError(
                description: "ledger schema version \(version) is newer than supported "
                    + "\(Ledger.schemaVersion); refusing to open")
        }
        guard version == Ledger.schemaVersion else {
            throw LedgerError(description: "the ledger is damaged")
        }
        let report = try db.rows("PRAGMA quick_check") { $0.text(0) }
        guard report == ["ok"] else { throw LedgerError(description: "the ledger is damaged") }
        return try work(db)
    }
}
