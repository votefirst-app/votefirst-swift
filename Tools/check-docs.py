"""Checks every Swift block in the documentation.

A block that quotes a declaration is matched against the declaration in Sources, so a
signature on a page cannot drift from the one in the code. Every other block is compiled
against the real modules, for iOS 15, in both language modes.

    python3 Tools/check-docs.py

Needs Xcode's command line tools and an iOS SDK. It writes nothing outside a temporary
directory.
"""

import html
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
WORK = Path(tempfile.mkdtemp(prefix="votefirst-docs-"))
MODULES = WORK / "modules"
SDK = subprocess.run(["xcrun", "--sdk", "iphoneos", "--show-sdk-path"],
                     capture_output=True, text=True, check=True).stdout.strip()

NL = chr(10)


def build_modules():
    """The documentation is compiled against the package as it is now, not as it was."""
    MODULES.mkdir(parents=True, exist_ok=True)
    for name in ("VoteFirstKit", "VoteFirstUI", "VoteFirst"):
        sources = sorted((ROOT / "Sources" / name).glob("*.swift"))
        result = subprocess.run(
            ["swiftc", "-emit-module", "-module-name", name,
             "-target", "arm64-apple-ios15.0", "-sdk", SDK,
             "-I", str(MODULES), "-emit-module-path", str(MODULES / f"{name}.swiftmodule")]
            + [str(path) for path in sources],
            capture_output=True, text=True,
        )
        if result.returncode != 0:
            print(result.stderr.strip()[:2000])
            sys.exit(f"could not build {name} for iOS")


PAGES = [ROOT / "README.md"] + sorted((ROOT / "Docs").glob("*.md")) + [
    Path(argument) for argument in sys.argv[1:]
]

SOURCES = NL.join(p.read_text() for p in sorted((ROOT / "Sources").rglob("*.swift")))
PACKED = re.sub(r"\s+", "", SOURCES)

PREAMBLE = """import Foundation
import SwiftUI
import UIKit
import VoteFirst

@MainActor func show(_ message: String) {}
@MainActor func note(_ message: String) {}
@MainActor func confirm(_ feature: Feature) {}
@MainActor func highlight(field: String?, message: String?) {}

struct Home: View { var body: some View { Text("Your app") } }
struct RootView: View { var body: some View { Text("Your app") } }

@MainActor let tabs = UITabBarController()
@MainActor let home = UIViewController()

final class DocsTransport: Transport, @unchecked Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        throw URLError(.notConnectedToInternet)
    }
}
@MainActor let myTransport = DocsTransport()
"""

FIXTURES = {
    "board": "let board = try await VoteFirst.board()",
    "feature": "var feature = try await VoteFirst.feature(id: 1)",
    "comment": "var comment = try await VoteFirst.comments(featureID: 1).items[0]",
    "release": "let release = try await VoteFirst.release(id: 1)",
    "error": "let error = VoteFirstError.notStarted",
    "heading": "let heading = \"a heading\"",
    "details": "let details = \"some details\"",
    "tokenYourServerSigned": "let tokenYourServerSigned = \"a token\"",
    "query": "let query = FeatureQuery()",
}

TOP_LEVEL = ("import ", "@main", "struct ", "final class", "func ", "@MainActor",
             "public ", "extension ", "enum ", "class ", "actor ")


def blocks(text):
    for match in re.finditer(r"```(\w*)\n(.*?)```", text, re.S):
        yield match.group(1), match.group(2), text[:match.start()].count(NL) + 1


def html_blocks(text):
    """The same blocks on the website, where a page is a template rather than markdown."""
    for match in re.finditer(r'<pre data-code="(\w+)">(.*?)</pre>', text, re.S):
        yield match.group(1), html.unescape(match.group(2)) + NL, text[:match.start()].count(NL) + 1


def blocks_in(page):
    return html_blocks if page.suffix == ".html" else blocks


def is_manifest(source):
    head = source.strip().splitlines()[0].strip()
    return head.startswith(".package(") or head.startswith("dependencies:")


def is_signature(source):
    return any(line.strip().startswith("public ") for line in source.splitlines())


def declaration_lines(source):
    for line in source.splitlines():
        code = line.split("//")[0].strip().rstrip("{").strip()
        if code and code not in ("}", "{", ")"):
            yield line.strip(), code


def check_signature(source):
    missing = []
    for original, code in declaration_lines(source):
        packed = re.sub(r"\s+", "", code)
        if packed in PACKED:
            continue
        # A member of a public extension carries no modifier of its own.
        if packed.startswith("public") and packed[len("public"):] in PACKED:
            continue
        # A type header quoted without its conformances.
        header = re.match(r"public (struct|enum|protocol|actor|final class) (\w+)", code)
        if header and re.sub(r"\s+", "", header.group(0)) in PACKED:
            continue
        missing.append(original)
    return missing


def indent(source, spaces=4):
    pad = " " * spaces
    return NL.join(pad + line if line.strip() else "" for line in source.strip().splitlines())


def as_statements(source, spaces=4):
    """A bare property read reads well on a page and warns in a compiler. Bind it."""
    pad = " " * spaces
    out = []
    depth = 0
    for line in source.strip().splitlines():
        stripped = line.strip()
        code = stripped.split("//")[0].strip()
        if depth == 0 and code and "=" not in code and not code.startswith(
            ("let", "var", "try", "await", "if", "}", "{", ")", "case", "switch",
             "default", "for", "while", "do", "catch", "return", "_", ".")
        ):
            stripped = "_ = " + stripped
        out.append(pad + stripped if stripped else "")
        depth += sum(code.count(c) for c in "({[") - sum(code.count(c) for c in ")}]")
    return NL.join(out)


def declared_names(source):
    names, depth = [], 0
    for line in source.strip().splitlines():
        code = line.split("//")[0].strip()
        found = re.match(r"(?:let|var) (\w+)\s*[:=]", code)
        if depth == 0 and found:
            names.append(found.group(1))
        depth += sum(code.count(c) for c in "({[") - sum(code.count(c) for c in ")}]")
    return names


def consume(names, spaces=4):
    if not names:
        return ""
    return " " * spaces + "_ = (" + ", ".join(names) + ")"


def assigns(body, name):
    return re.search(r"^\s*" + re.escape(name) + r"\s*=[^=]", body, re.M) is not None


def bind(line, body):
    name = re.match(r"(?:let|var) (\w+)", line).group(1)
    if line.startswith("let ") and assigns(body, name):
        return "var " + line[len("let "):]
    if line.startswith("var ") and not assigns(body, name):
        return "let " + line[len("var "):]
    return line


def references(body):
    return set(re.findall(r"[A-Za-z_][A-Za-z0-9_]*", body))


def scope_lines(body, scope):
    """The declarations this block needs, in the order they were first written."""
    needed, wanted = [], references(body) - set(declared_names(body))
    for _ in range(4):
        added = False
        for name, line in scope.items():
            if name in wanted and line not in needed:
                needed.append(line)
                wanted |= references(line) - {name}
                added = True
        if not added:
            break
    return [line for line in scope.values() if line in needed]


def wrap(source, index, carried, scope):
    body = re.sub(r"^import .*$", "", source.strip(), flags=re.M).strip()
    if not body:
        return None
    first = body.splitlines()[0].strip()
    head = NL.join(carried)

    if first.startswith("."):
        return f"""{PREAMBLE}{head}
struct DocsView{index}: View {{
    @State private var showingFeedback = false
    var body: some View {{
        Text("x")
{indent(body, 8)}
    }}
}}
"""
    if first.startswith("catch"):
        return f"""{PREAMBLE}{head}
@MainActor func docsRun{index}() async {{
    do {{
        _ = try await VoteFirst.me()
    }} {body} catch {{}}
}}
"""
    if first.startswith(TOP_LEVEL) or (first.startswith("let ") and chr(34) * 3 in body):
        return PREAMBLE + head + NL + body + NL

    if "self." in body:
        return f"""{PREAMBLE}{head}
@MainActor final class DocsHost{index} {{
    var features: [Feature] = []
    func load() async throws {{
{indent(body, 8)}
    }}
}}
"""
    if first.startswith(("List", "TabView", "NavigationLink", "VStack", "Text", "Section")):
        return f"""{PREAMBLE}{head}
struct DocsView{index}: View {{
    var body: some View {{
{indent(body, 8)}
    }}
}}
"""
    if "present(" in body or "navigationController" in body:
        return f"""{PREAMBLE}{head}
final class DocsController{index}: UIViewController {{
    func open() {{
{indent(body, 8)}
    }}
}}
"""
    injected = [bind(line, body) for line in scope_lines(body, scope)]
    bindings = NL.join("    " + line for line in injected)
    names = [re.match(r"(?:let|var) (\w+)", line).group(1) for line in injected]
    names += declared_names(body)
    return f"""{PREAMBLE}{head}
@MainActor func docsSnippet{index}() async throws {{
{bindings}
{as_statements(body)}
{consume(names)}
}}
"""


def typecheck(path, body_starts_at):
    problems = []
    for version in ("5", "6"):
        result = subprocess.run(
            ["swiftc", "-typecheck", "-parse-as-library", "-swift-version", version,
             "-target", "arm64-apple-ios15.0", "-sdk", SDK, "-I", str(MODULES), str(path)],
            capture_output=True, text=True,
        )
        for line in result.stderr.splitlines():
            if "error:" not in line and "warning:" not in line:
                continue
            place = re.search(r"\.swift:(\d+):", line)
            if place and "warning:" in line and int(place.group(1)) < body_starts_at:
                continue
            if "Void-returning function is redundant" in line:
                continue
            problems.append(f"swift{version}: {line.strip()}")
        if result.returncode != 0 and not problems:
            problems.append(f"swift{version}: failed with no diagnostic")
    return problems[:8]


build_modules()
WORK.mkdir(exist_ok=True)

failed = 0
counts = {"signature": 0, "compiled": 0, "skipped": 0}

for page in PAGES:
    carried = []
    scope = dict(FIXTURES)
    index = 0
    for language, source, line in blocks_in(page)(page.read_text()):
        index += 1
        where = f"{page.name}:{line}"
        if language != "swift" or is_manifest(source):
            counts["skipped"] += 1
            continue
        if is_signature(source):
            missing = check_signature(source)
            counts["signature"] += 1
            if missing:
                failed += 1
                print(f"DRIFTED {where}")
                for item in missing:
                    print("        ", item)
            continue

        generated = wrap(source, index, carried, scope)
        if generated is None:
            counts["skipped"] += 1
            continue
        path = WORK / f"{page.stem}-{index}.swift"
        text = generated.strip() + NL
        path.write_text(text)
        marker = source.strip().splitlines()[0].strip()
        body_line = next((n for n, l in enumerate(text.splitlines(), 1)
                          if l.strip() == marker or l.strip() == "_ = " + marker), 1)
        problems = typecheck(path, body_line)
        counts["compiled"] += 1
        if problems:
            failed += 1
            print(f"FAILED  {where}  ({path.name})")
            for item in problems:
                print("        ", item)

        for line in source.strip().splitlines():
            code = line.split("//")[0].strip()
            found = re.match(r"(?:let|var) (\w+)\s*[:=]", code)
            if found and "\"\"\"" not in code:
                scope[found.group(1)] = code.rstrip()

        head = source.strip().splitlines()[0].strip()
        if head.startswith(("struct ", "final class", "func ", "enum ", "class ", "actor ")) or (
            head.startswith("let ") and chr(34) * 3 in source
        ):
            carried.append(NL + re.sub(r"^import .*$", "", source.strip(), flags=re.M).strip() + NL)

print()
print(f"{counts['signature']} signature blocks checked against the sources, "
      f"{counts['compiled']} compiled, {counts['skipped']} skipped, {failed} failed")
shutil.rmtree(WORK, ignore_errors=True)
sys.exit(1 if failed else 0)
