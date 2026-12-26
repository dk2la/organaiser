#!/usr/bin/env bash
# Build, test and lint Organaiser. CI calls exactly these subcommands, so a
# green local run means the same steps pass in GitHub Actions.
#
# Usage: ./run.sh <subcommand> [...]   (several subcommands run in order)
# Run ./run.sh help for the list.
#
# Builds are Debug and unsigned. Never build Release or signed builds locally;
# releases are built only in GitHub Actions.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"

PROJECT="Organaiser.xcodeproj"
PACKAGE_DIR="Packages/OrganaiserKit"
DERIVED_DATA="$ROOT/build/DerivedData"
UNSIGNED=(CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="")

usage() {
    cat <<'EOF'
Usage: ./run.sh <subcommand> [<subcommand> ...]

Checks (run before every pull request; CI runs them on ubuntu-latest):
  lint         The design guard rail (checked against Tools/lint-fixtures first), the tests of
               the release signing checks, then SwiftLint in strict mode
  actionlint   Lint the GitHub Actions workflows
  secrets      Scan the repository and its history for secrets (gitleaks)
  prechecks    lint + actionlint + secrets

Build and test (CI runs them on macos-latest):
  generate     Generate Organaiser.xcodeproj from project.yml (XcodeGen)
  test         Run the shared package tests on macOS (swift test)
  bench        Measure time, processor, memory and disk on a year of made-up data (Debug, macOS)
  test-ios     Run the shared package tests on an iOS Simulator
  build-mac    Build the macOS app (Debug, unsigned)
  build-ios    Build the iOS app for the iOS Simulator (Debug, unsigned)
  build        build-mac + build-ios

Release (the Release workflow uses it; it builds nothing):
  version      Print MARKETING_VERSION from project.yml (fails unless it is X.Y.Z)

Run locally:
  run-mac      Build and launch the macOS app (signed Debug when Config/Signing.local.xcconfig
               sets DEVELOPMENT_TEAM, otherwise unsigned)
  run-ios      Build and launch the iOS app in a simulator

  help         Show this help
EOF
}

require() {
    command -v "$1" >/dev/null 2>&1 || {
        echo "error: '$1' is not installed ($2)" >&2
        exit 1
    }
}

# xcodebuild output is long; xcbeautify shortens it when available.
xcb() {
    if command -v xcbeautify >/dev/null 2>&1; then
        xcodebuild "$@" | xcbeautify --quiet
    else
        xcodebuild -quiet "$@"
    fi
}

# The iOS Simulator to test and run on: $IOS_SIMULATOR (a name or UDID) if set,
# otherwise the first available iPhone simulator.
ios_simulator_id() {
    local wanted="${IOS_SIMULATOR:-}"
    xcrun simctl list devices available --json | python3 -c '
import json, sys
wanted = sys.argv[1]
devices = [d for runtime, ds in json.load(sys.stdin)["devices"].items()
           if "iOS" in runtime for d in ds]
for d in devices:
    if wanted and wanted in (d["name"], d["udid"]):
        print(d["udid"]); sys.exit(0)
    if not wanted and d["name"].startswith("iPhone"):
        print(d["udid"]); sys.exit(0)
sys.exit("error: no matching iOS simulator (set IOS_SIMULATOR to a name or UDID)")
' "$wanted"
}

# The design guard rail: no raw Color(...), UIColor(...) or NSColor(...) initializer
# (no_raw_color) and no .system(size:) font (no_fixed_size_font) in code outside
# Sources/OrganaiserDesign/.
# Tools/design_lint.py checks it, not a SwiftLint custom rule: CI's Linux SwiftLint has no
# SourceKit and skips custom rules. It first checks itself against Tools/lint-fixtures
# (a line that must be flagged ends with "// lint-expect: <rule>"), then lints the paths
# that .swiftlint.yml includes.
cmd_design_lint() {
    python3 Tools/design_lint.py fixtures Tools/lint-fixtures
    python3 Tools/design_lint.py lint .swiftlint.yml
}

# Tests of the checks the Release workflow runs on the signed Mac app, on made-up profiles and
# apps. They run here because nothing else tests them before a release.
cmd_signing_tests() {
    python3 Tools/mac_signing_test.py
}

cmd_lint() {
    cmd_design_lint
    cmd_signing_tests
    require swiftlint "brew install swiftlint"
    swiftlint lint --strict --quiet
}

cmd_actionlint() {
    require actionlint "brew install actionlint"
    actionlint
}

cmd_secrets() {
    require gitleaks "brew install gitleaks"
    gitleaks detect --no-banner --redact --source .
}

cmd_prechecks() {
    cmd_lint
    cmd_actionlint
    cmd_secrets
}

cmd_generate() {
    require xcodegen "brew install xcodegen"
    xcodegen generate --quiet
}

cmd_test() {
    # Package.resolved is shared with xcodebuild, which also pins the app-only packages (e.g.
    # KeyboardShortcuts). Using the pinned versions keeps swift test from rewriting the file.
    swift test --package-path "$PACKAGE_DIR" --force-resolved-versions
}

# Prints one line per measurement. Each group runs in a process of its own, one after the other: they
# would disturb each other's numbers.
cmd_bench() {
    swift build --build-tests --package-path "$PACKAGE_DIR" --force-resolved-versions --quiet
    local group
    for group in file syncFile memory screens followers; do
        ORGANAISER_BENCH=1 swift test --skip-build --package-path "$PACKAGE_DIR" --force-resolved-versions \
            --filter "OrganaiserBenchmarks.Benchmarks/$group\\(" 2>&1 | grep -E '^bench|error:|✘' || true
    done
}

cmd_test_ios() {
    cmd_generate
    local sim
    sim="$(ios_simulator_id)"
    xcb test -project "$PROJECT" -scheme OrganaiserIOS \
        -destination "platform=iOS Simulator,id=$sim" \
        -derivedDataPath "$DERIVED_DATA" "${UNSIGNED[@]}"
}

cmd_build_mac() {
    cmd_generate
    xcb build -project "$PROJECT" -scheme OrganaiserMac -configuration Debug \
        -destination "generic/platform=macOS" \
        -derivedDataPath "$DERIVED_DATA" "${UNSIGNED[@]}"
}

cmd_build_ios() {
    cmd_generate
    xcb build -project "$PROJECT" -scheme OrganaiserIOS -configuration Debug \
        -destination "generic/platform=iOS Simulator" \
        -derivedDataPath "$DERIVED_DATA" "${UNSIGNED[@]}"
}

cmd_build() {
    cmd_build_mac
    cmd_build_ios
}

cmd_version() {
    local versions
    versions="$(sed -n 's/^[[:space:]]*MARKETING_VERSION:[[:space:]]*"\{0,1\}\([^"[:space:]]*\)"\{0,1\}[[:space:]]*$/\1/p' project.yml)"
    if [[ "$(printf '%s\n' "$versions" | grep -c .)" -ne 1 ]]; then
        echo "error: expected exactly one MARKETING_VERSION in project.yml, found: ${versions:-none}" >&2
        exit 1
    fi
    if [[ ! "$versions" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
        echo "error: MARKETING_VERSION '$versions' is not X.Y.Z" >&2
        exit 1
    fi
    echo "$versions"
}

# The team that Config/Signing.local.xcconfig (gitignored) names, or nothing.
signing_team() {
    sed -n 's/^[[:space:]]*DEVELOPMENT_TEAM[[:space:]]*=[[:space:]]*\([A-Z0-9]*\).*/\1/p' \
        "$ROOT/Config/Signing.local.xcconfig" 2>/dev/null | head -n 1
}

# The SHA-1 of the keychain's Apple Development identity that belongs to team $1.
development_identity() {
    local hash name
    while read -r hash name; do
        name="${name#\"}"
        name="${name%\"}"
        if security find-certificate -c "$name" -p 2>/dev/null |
            openssl x509 -noout -subject 2>/dev/null | grep -q "OU *= *$1"; then
            echo "$hash"
            return
        fi
    done < <(security find-identity -v -p codesigning | sed -n 's/^ *[0-9]*) \([0-9A-F]\{40\}\) \("Apple Development: .*"\)$/\1 \2/p')
    echo "error: no Apple Development certificate for team $1 in the keychain" >&2
    exit 1
}

# run-mac signs the Debug build with the Apple Development certificate when a team is set:
# macOS keeps calendar and microphone permissions only for a signed app. It builds unsigned,
# as CI does, then signs the app with Config/OrganaiserMac.entitlements and no provisioning
# profile, so it has no iCloud entitlement and Tracker data stays in a local file.
cmd_run_mac() {
    cmd_build_mac
    local app="$DERIVED_DATA/Build/Products/Debug/Organaiser.app"
    local team
    team="$(signing_team)"
    if [[ -n "$team" ]]; then
        local identity nested
        identity="$(development_identity "$team")"
        while IFS= read -r nested; do
            codesign --force --timestamp=none --sign "$identity" "$nested"
        done < <(find "$app/Contents" -depth \( -name '*.dylib' -o -name '*.bundle' -o -name '*.framework' \) -print)
        codesign --force --timestamp=none --options runtime --sign "$identity" \
            --entitlements "$ROOT/Config/OrganaiserMac.entitlements" "$app"
    else
        echo "warning: no DEVELOPMENT_TEAM in Config/Signing.local.xcconfig; the app is unsigned." >&2
        echo "warning: macOS will not keep calendar or microphone permissions." >&2
    fi
    open "$app"
}

cmd_run_ios() {
    cmd_build_ios
    local sim
    sim="$(ios_simulator_id)"
    xcrun simctl boot "$sim" 2>/dev/null || true
    open -a Simulator 2>/dev/null || true # show the window when Simulator.app is installed
    xcrun simctl install "$sim" "$DERIVED_DATA/Build/Products/Debug-iphonesimulator/Organaiser.app"
    xcrun simctl launch "$sim" com.dk2la.organaiser
}

if [[ $# -eq 0 ]]; then
    usage
    exit 1
fi

for subcommand in "$@"; do
    case "$subcommand" in
        lint) cmd_lint ;;
        actionlint) cmd_actionlint ;;
        secrets) cmd_secrets ;;
        prechecks) cmd_prechecks ;;
        generate) cmd_generate ;;
        test) cmd_test ;;
        bench) cmd_bench ;;
        test-ios) cmd_test_ios ;;
        build-mac) cmd_build_mac ;;
        build-ios) cmd_build_ios ;;
        build) cmd_build ;;
        version) cmd_version ;;
        run-mac) cmd_run_mac ;;
        run-ios) cmd_run_ios ;;
        help | -h | --help) usage ;;
        *)
            echo "error: unknown subcommand '$subcommand'" >&2
            usage >&2
            exit 1
            ;;
    esac
done
