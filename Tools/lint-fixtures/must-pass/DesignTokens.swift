// A view outside the design layer that uses only tokens, named system colors and
// text styles. Mentioning Color(red:) or .font(.system(size: 12)) in a comment
// is fine, and so is a string.
import SwiftUI

struct DesignTokens: View {
    let calendarColor = CalendarColor(red: 0.2, green: 0.6, blue: 1)
    let platformColor = UIColor(white: 0.5, alpha: 1)
    let note = "Color(red: 1, green: 0, blue: 0) and .system(size: 12)"

    var body: some View {
        VStack {
            Text("Title").font(.title).foregroundStyle(Color.accentColor)
            Text("Body").font(.system(.body, design: .monospaced)).foregroundStyle(.secondary)
            Text("Key").font(Font.system(.caption)).foregroundStyle(Color.primary)
            Rectangle().fill(Color.clear).background(.red)
            Circle().fill(DesignColor.calendar(calendarColor)).font(DesignType.taskKey)
        }
    }
}
