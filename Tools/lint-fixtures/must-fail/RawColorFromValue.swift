// A view outside the design layer that converts a value to a color itself.
import SwiftUI

struct RawColorFromValue: View {
    let tint: CGColor
    let platformColor: PlatformColor

    var body: some View {
        VStack {
            Circle().fill(Color(tint)) // lint-expect: no_raw_color
            Circle().fill(SwiftUI.Color(platformColor)) // lint-expect: no_raw_color
            Circle().fill(Color.init(tint)) // lint-expect: no_raw_color
            Circle().fill(Color("Brand")) // lint-expect: no_raw_color
        }
    }
}
