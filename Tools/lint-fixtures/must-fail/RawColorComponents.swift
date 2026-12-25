// A view outside the design layer that builds a color from components.
import SwiftUI

struct RawColorComponents: View {
    var body: some View {
        Rectangle()
            .fill(Color(red: 0.2, green: 0.6, blue: 1)) // lint-expect: no_raw_color
    }
}
