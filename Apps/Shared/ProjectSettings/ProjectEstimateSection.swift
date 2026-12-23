import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// Whether the Tasks of a Project have Estimates, and on which scale.
struct ProjectEstimateSection: View {
    let project: Project
    let model: ProjectSettingsModel

    var body: some View {
        Section {
            Toggle(isOn: setting(\.usesEstimates, \.usesEstimates)) {
                Text("Estimate Tasks")
                Text("Sums and progress then count points. Switched off, Estimates are hidden and kept.")
            }
            if let settings = project.estimateSettings {
                Picker(selection: scale) {
                    ForEach(EstimateScale.allCases, id: \.self) { Text($0.name).tag(Choice($0)) }
                    if project.estimateScale.known == nil {
                        Text("From a newer version").tag(project.estimateScale)
                    }
                } label: {
                    Text("Scale")
                    Text(settings.values.map(\.name).joined(separator: ", "))
                }
                Toggle("Two larger values", isOn: setting(\.extendsEstimates, \.extendsEstimates))
                Toggle("Zero as a value", isOn: setting(\.allowsZeroEstimates, \.allowsZeroEstimates))
                Toggle("Count a Task without an Estimate as 1", isOn: setting(\.countsUnestimated, \.countsUnestimated))
            }
        } header: {
            Text("Estimates")
        }
    }

    private var scale: Binding<Choice<EstimateScale>> {
        Binding {
            project.estimateScale
        } set: { new in
            guard let scale = new.known else { return }
            _Concurrency.Task { await model.change { $0.estimateScale = scale } }
        }
    }

    private func setting(
        _ current: KeyPath<Project, Bool>, _ change: WritableKeyPath<SetProjectSettings, Bool?>
    ) -> Binding<Bool> {
        Binding {
            project[keyPath: current]
        } set: { new in
            _Concurrency.Task { await model.change { $0[keyPath: change] = new } }
        }
    }
}
