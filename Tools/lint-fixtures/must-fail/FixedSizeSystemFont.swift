// A view outside the design layer that picks a fixed font size.
import SwiftUI

struct FixedSizeSystemFont: View {
    var body: some View {
        VStack {
            Text("Today").font(.system(size: 12)) // lint-expect: no_fixed_size_font
            Image(systemName: "calendar").font(.system(size: 48, weight: .bold)) // lint-expect: no_fixed_size_font
            Text("Later").font(Font.system( size: 9)) // lint-expect: no_fixed_size_font
        }
    }
}
