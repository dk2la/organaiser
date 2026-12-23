import Foundation

extension TrackerState {
    /// The names of the Agents that have connected, made a change or have a Task, each once, A to Z.
    var agentNames: [String] {
        var bySpelling: [String: String] = [:]
        var seen: Set<String> = []
        // The first spelling counts, so what the Agent calls itself wins over what was typed.
        for name in agentNameSources() where seen.insert(name).inserted {
            let folded = name.lowercased()
            if bySpelling[folded] == nil { bySpelling[folded] = name }
        }
        return bySpelling.sorted { $0.key < $1.key }.map(\.value)
    }

    /// How the Agent that `name` means is spelled: as it is known already, in any case. `task` is the one that gets
    /// the name; its own old spelling does not count.
    func agentName(_ name: String, for task: Task.ID) -> String {
        agentNameSources(besides: task).first { $0.caseInsensitiveCompare(name) == .orderedSame } ?? name
    }

    private func agentNameSources(besides task: Task.ID? = nil) -> some Sequence<String> {
        let connected = connectedAgents.values.sorted { ($0.connectedAt, $0.name) < ($1.connectedAt, $1.name) }
        let logged = activityLog.lazy.compactMap { entry in
            if case .agent(let name?) = entry.actor { Self.validAgentName(name) } else { nil }
        }
        let given = tasks.values.lazy.filter { $0.id != task }.compactMap(\.agent)
        return [AnySequence(connected.lazy.map(\.name)), AnySequence(logged), AnySequence(given)].lazy.joined()
    }

    /// The name without the space around it; nil when nothing is left.
    static func validAgentName(_ name: String) -> String? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? nil : name
    }
}
