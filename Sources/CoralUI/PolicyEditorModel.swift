import CoralCore
import CoralMac
import Foundation

/// What changed between two parsed policies, in plain lines for the confirm dialog.
/// An empty result means the parses agree on every field the policy carries, which is
/// also the post-save verification: nothing the parser saw was lost on the way to disk.
public enum PolicyEditorModel {
    public static func diffLines(from current: Policy, to draft: Policy) -> [String] {
        var lines: [String] = []
        if current.judge.omp != draft.judge.omp {
            lines.append(
                "Judge program: \(DisplayText.clean(current.judge.omp)) -> \(DisplayText.clean(draft.judge.omp))"
            )
        }
        if current.judge.model != draft.judge.model {
            lines.append(
                "Judge model: \(DisplayText.clean(current.judge.model)) -> \(DisplayText.clean(draft.judge.model))"
            )
        }
        if current.judge.fallbackModel != draft.judge.fallbackModel {
            lines.append(
                "Fallback model: \(current.judge.fallbackModel ?? "None") -> \(draft.judge.fallbackModel ?? "None")"
            )
        }
        if current.judge.timeoutSeconds != draft.judge.timeoutSeconds {
            lines.append(
                "Judge timeout: \(current.judge.timeoutSeconds) -> \(draft.judge.timeoutSeconds) seconds")
        }
        if current.onUndecided != draft.onUndecided {
            lines.append(
                "When nothing decides: \(current.onUndecided.rawValue) -> \(draft.onUndecided.rawValue)")
        }
        if current.statement != draft.statement {
            lines.append(
                "Statement: \(DisplayText.quotable(current.statement, limit: 80)) -> "
                    + "\(DisplayText.quotable(draft.statement, limit: 80))")
        }
        if current.sharedHosts != draft.sharedHosts {
            lines.append("Shared hosts changed.")
        }
        if current.cutoffs != draft.cutoffs {
            lines.append("Cutoffs changed.")
        }
        if current.block.count != draft.block.count {
            lines.append("Block entries: \(current.block.count) -> \(draft.block.count)")
        } else if current.block != draft.block {
            lines.append("Block entries changed.")
        }
        if current.allow.count != draft.allow.count {
            lines.append("Allow entries: \(current.allow.count) -> \(draft.allow.count)")
        } else if current.allow != draft.allow {
            lines.append("Allow entries changed.")
        }
        if current.about.count != draft.about.count {
            lines.append("About texts: \(current.about.count) -> \(draft.about.count)")
        } else if current.about != draft.about {
            lines.append("About texts changed.")
        }
        if current.oldKeys != draft.oldKeys {
            lines.append("Old keys changed.")
        }
        return lines
    }
}
