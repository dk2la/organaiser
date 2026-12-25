import Foundation

extension StringProtocol {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

extension String {
    /// The trimmed text; nil when nothing is left.
    var nonEmpty: String? { trimmed.isEmpty ? nil : trimmed }

    /// Whether both are the same name, whatever the case and the spaces around them.
    func isSameName(as other: String) -> Bool { trimmed.lowercased() == other.trimmed.lowercased() }
}

extension [String] {
    /// What an error adds to help find the right name, e.g. " The epics are “Launch”, “Growth”."; empty without names.
    func listed(as what: String) -> String {
        isEmpty ? "" : " The \(what) are " + map { "“\($0)”" }.joined(separator: ", ") + "."
    }
}
