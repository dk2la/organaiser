import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// Whether the Tasks of a Project have Estimates, and on which scale.
struct ProjectEstimateSection: View {
    let project: Project
    let model: ProjectSettingsModel

    var body: some View {
        Section {
            Toggle(isOn: model.setting(\.usesEstimates, \.usesEstimates)) {
                Text("Estimate Tasks")
                Text("Sums and progress then count points. Switched off, Estimates are hidden and kept.")
            }
            if let settings = project.estimateSettings {
                ChoiceRow(
                    "Scale", explanation: settings.values.map(\.name).joined(separator: ", "),
                    valueName: project.estimateScale.known?.name ?? Self.newerScale, selection: scale
                ) {
                    ForEach(EstimateScale.allCases, id: \.self) { Text($0.name).tag(Choice($0)) }
                    if project.estimateScale.known == nil {
                        Text(Self.newerScale).tag(project.estimateScale)
                    }
                }
                Toggle("Two larger values", isOn: model.setting(\.extendsEstimates, \.extendsEstimates))
                Toggle("Zero as a value", isOn: model.setting(\.allowsZeroEstimates, \.allowsZeroEstimates))
                Toggle(
                    "Count a Task without an Estimate as 1",
                    isOn: model.setting(\.countsUnestimated, \.countsUnestimated))
            }
        } header: {
            Text("Estimates")
        }
    }

    private static let newerScale = "From a newer version"

    private var scale: Binding<Choice<EstimateScale>> {
        Binding {
            project.estimateScale
        } set: { new in
            guard let scale = new.known else { return }
            _Concurrency.Task { await model.change { $0.estimateScale = scale } }
        }
    }
}
