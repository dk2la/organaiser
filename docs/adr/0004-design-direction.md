# Design direction: the prototype is the design, built on a native base with one shared design layer

The HTML prototype in `prototype/` is the design the Mac and iPhone apps must match, not only a check of the flows. Up to 0.1.0 the apps were built feature by feature in stock SwiftUI, and no issue asked for the prototype's look, so none of it reached the apps. From now on the look is tracked work with its own acceptance criteria.

The look stays native to macOS and iOS: the system font, the system accent and platform navigation (a sidebar on Mac, a tab bar on iPhone). Organaiser gets its identity from its own pieces on top of that base: the red Capture button, Events colored by their calendar, Tracker cards with monospace Task keys and colored pills, and the Proposal cards. The apps follow the system appearance, light or dark. Motion uses the standard SwiftUI system animations. The one custom moment is the Capture sheet: the live transcript and the Proposal cards appearing.

## Process

1. **Prototype iteration 4** (issue #45). The owner has reviewed iteration 3 and keeps its look. Iteration 4 adds iPhone screens (tab bar, Calendar, Tracker, Notes, and a floating red Capture button above the tab bar), a dark theme with a toggle in the prototype, and an app icon for Mac and iPhone. The owner checks it by hand and signs off on #45. No SwiftUI design work starts before that.
2. **Design system.** A SwiftUI target `OrganaiserDesign` in `Packages/OrganaiserKit` holds the colors (light and dark), type, spacing and shared components (card, pill, Task key, Capture button, Proposal card). Both apps use it, and the app icon goes into the asset catalog. A SwiftLint rule flags raw `Color(...)` and `.font(.system(size:))` outside that target, so views take every color and font from the design layer.
   *Note (0.2.0):* the guard rail is not a SwiftLint custom rule. CI lints on `ubuntu-latest` with the static Linux SwiftLint, which has no SourceKit and skips custom rules ("requires SourceKit"), so such a rule would never fail the build. Instead `Tools/design_lint.py` flags raw `Color(...)`, `UIColor(...)`, `NSColor(...)` and `.system(size:)` fonts outside `Sources/OrganaiserDesign/`; `./run.sh lint` runs it before SwiftLint, after checking it against the fixtures in `Tools/lint-fixtures`.
3. **One issue per area.** Calendar; Tracker; Notes; Capture; Settings, Trash and the Activity log. Each restyles that area on Mac and iPhone from `OrganaiserDesign`.

## Checking against the design

Every area pull request attaches side-by-side screenshots of the running app next to the prototype screen: Mac and iPhone, light and dark. The owner checks them before the issue is closed. Automated snapshot tests are deferred.

## Considered Options

- **Design something new instead of the prototype.** Rejected: the prototype already shows every area with the MVP model, and the owner is happy with its look.
- **A stronger brand (own palette, type and surfaces).** Rejected for now: a native base fits a Mac and iPhone organizer and is cheaper to keep consistent across two platforms.
- **Restyle the apps area by area while designing.** Rejected: designing and building at the same time is how the apps ended up with no consistent look. The design is signed off first.
- **Mac first, iPhone later.** Rejected: iOS would again be built without a design to match.

## Consequences

- The redesign ships as 0.2.0 (minor bump), not as a patch release.
- New views must not set raw colors or fonts. Lint fails the build when they do.
- The prototype stays the reference: a design change starts in the prototype, and then the apps follow.
