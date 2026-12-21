import SwiftUI

/// A Task or Project key such as ORG-12 or T-41, in the monospace Task key style (prototype `.key`).
public struct TaskKeyLabel: View {
    private let key: String

    public init(_ key: String) {
        self.key = key
    }

    public var body: some View {
        Text(key)
            .font(TextRole.taskKey.font)
            .foregroundStyle(ColorRole.taskKey.color)
            .lineLimit(1)
            .fixedSize()
    }
}
