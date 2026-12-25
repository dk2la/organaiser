import OrganaiserCore

extension LabelColor {
    /// How the color looks in light and dark.
    public var role: ColorRole {
        switch self {
        case .gray: .trackerLabelGray
        case .red: .trackerLabelRed
        case .orange: .trackerLabelOrange
        case .yellow: .trackerLabelYellow
        case .green: .trackerLabelGreen
        case .teal: .trackerLabelTeal
        case .blue: .trackerLabelBlue
        case .purple: .trackerLabelPurple
        case .pink: .trackerLabelPink
        }
    }
}
