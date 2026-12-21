"""The design guard rail (ADR 0004): colors and fonts come from the design layer.

Flags a raw Color(...), UIColor(...) or NSColor(...) initializer (no_raw_color) and a .system(size:) font
(no_fixed_size_font) in Swift code outside Sources/OrganaiserDesign/. Comments and
string literals are ignored. It is a plain scanner rather than a SwiftLint custom
rule because CI's Linux SwiftLint has no SourceKit and skips custom rules.

  design_lint.py fixtures <dir>     check the rules against the fixtures in <dir>:
                                    a line that must be flagged ends with
                                    "// lint-expect: <rule>", no other line may be
  design_lint.py lint <swiftlint.yml>
                                    lint the paths the SwiftLint config includes,
                                    minus the ones it excludes
"""

import os
import re
import sys

RULES = {
    "no_raw_color": (
        re.compile(r"\b(UI|NS)?Color\s*(\.init\s*)?\("),
        "Build colors in OrganaiserDesign and use its tokens, not a raw Color(...), UIColor(...) or "
        "NSColor(...) initializer.",
    ),
    "no_fixed_size_font": (
        re.compile(r"\.system\s*\(\s*size\s*:"),
        "Use an OrganaiserDesign type style (Dynamic Type), not .system(size:).",
    ),
}

# The design layer, and the fixture that stands in for it.
EXEMPT = re.compile(r"/Sources/OrganaiserDesign/")


def code_only(source):
    """The source with comments and string literals blanked out; lines and columns stay put."""
    out = list(source)
    i, n = 0, len(source)

    def blank(start, end):
        for k in range(start, min(end, n)):
            if out[k] != "\n":
                out[k] = " "

    while i < n:
        if source.startswith("//", i):
            end = source.find("\n", i)
            end = n if end < 0 else end
            blank(i, end)
            i = end
        elif source.startswith("/*", i):
            depth, j = 1, i + 2
            while j < n and depth:
                if source.startswith("/*", j):
                    depth, j = depth + 1, j + 2
                elif source.startswith("*/", j):
                    depth, j = depth - 1, j + 2
                else:
                    j += 1
            blank(i, j)
            i = j
        elif source[i] in '#"':
            hashes = len(source[i:]) - len(source[i:].lstrip("#"))
            quote = i + hashes
            if quote >= n or source[quote] != '"':
                i += max(hashes, 1)
                continue
            opening = '"""' if source.startswith('"""', quote) else '"'
            closing = opening + "#" * hashes
            j = quote + len(opening)
            while j < n and not source.startswith(closing, j):
                if source[j] == "\\" and source.startswith("#" * hashes, j + 1):
                    j += 1 + hashes  # an escape; in a raw string only \# escapes
                j += 1
            end = min(j + len(closing), n)
            blank(i, end)
            i = end
        else:
            i += 1
    return "".join(out)


def violations(path):
    """(path, line, column, rule) for every flagged spot in one Swift file."""
    if EXEMPT.search(os.path.abspath(path)):
        return []
    with open(path, encoding="utf-8") as f:
        code = code_only(f.read())
    found = []
    for rule, (pattern, _) in RULES.items():
        for match in pattern.finditer(code):
            line = code.count("\n", 0, match.start()) + 1
            column = match.start() - (code.rfind("\n", 0, match.start()) + 1) + 1
            found.append((path, line, column, rule))
    return found


def swift_files(root):
    for folder, _, names in os.walk(root):
        for name in names:
            if name.endswith(".swift"):
                yield os.path.join(folder, name)


def check_fixtures(fixtures):
    files = sorted(swift_files(fixtures))
    expected = set()
    for path in files:
        with open(path, encoding="utf-8") as f:
            for number, line in enumerate(f, 1):
                for rule in re.findall(r"lint-expect: (\w+)", line):
                    if rule not in RULES:
                        sys.exit(f"error: {path}:{number}: unknown rule {rule}")
                    expected.add((path, number, rule))
    if not expected:
        sys.exit(f"error: no lint expectations found in {fixtures}")
    actual = {(p, line, rule) for path in files for p, line, _, rule in violations(path)}
    errors = [f"error: {p}:{line}: expected {rule}, the rule did not fire"
              for p, line, rule in sorted(expected - actual)]
    errors += [f"error: {p}:{line}: {rule} fired where it must not"
               for p, line, rule in sorted(actual - expected)]
    if errors:
        print("\n".join(errors), file=sys.stderr)
        sys.exit(f"error: the design lint rules do not match the fixtures in {fixtures}")
    print(f"Design lint rules: {len(expected)} expected violations in {len(files)} fixtures, all as expected.")


def config_list(config, key):
    """A top-level list such as included: from a SwiftLint config."""
    items, inside = [], False
    with open(config, encoding="utf-8") as f:
        for line in f:
            if re.match(r"\S", line):
                inside = line.startswith(key + ":")
            elif inside and (item := re.match(r"\s+-\s+(.+?)\s*$", line)):
                items.append(item.group(1))
    return items


def lint(config):
    included = config_list(config, "included")
    if not included:
        sys.exit(f"error: no included paths in {config}")
    excluded = [os.path.normpath(p) for p in config_list(config, "excluded")]
    found = []
    for root in included:
        for path in sorted(swift_files(root)):
            if any(os.path.normpath(path).startswith(e + os.sep) for e in excluded):
                continue
            found += violations(path)
    for path, line, column, rule in found:
        print(f"{path}:{line}:{column}: error: {RULES[rule][1]} ({rule})", file=sys.stderr)
    if found:
        sys.exit(f"error: {len(found)} design lint violations")


if __name__ == "__main__":
    if len(sys.argv) == 3 and sys.argv[1] == "fixtures":
        check_fixtures(sys.argv[2])
    elif len(sys.argv) == 3 and sys.argv[1] == "lint":
        lint(sys.argv[2])
    else:
        sys.exit(__doc__)
