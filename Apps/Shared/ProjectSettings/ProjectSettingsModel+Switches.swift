import OrganaiserCore
import SwiftUI

extension ProjectSettingsModel {
    /// A switch for one setting of the Project: `current` reads it, and `change` is what sets it.
    func setting(
        _ current: KeyPath<Project, Bool>, _ change: WritableKeyPath<SetProjectSettings, Bool?>
    ) -> Binding<Bool> {
        Binding {
            self.project?[keyPath: current] ?? false
        } set: { new in
            _Concurrency.Task { await self.change { $0[keyPath: change] = new } }
        }
    }
}
