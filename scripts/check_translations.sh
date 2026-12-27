#!/bin/bash
# Compares the texts in the source with every App/*.lproj/Localizable.strings.
# The compiler lists the texts, so nothing has to be kept by hand.
set -euo pipefail
cd "$(dirname "$0")/.."
BUILD=".build/translations"
rm -rf "$BUILD/strings"
mkdir -p "$BUILD/strings"
# Compiles this package anew, since only that writes the lists
rm -rf "$BUILD"/arm64-apple-macosx "$BUILD"/x86_64-apple-macosx "$BUILD"/out
swift build --scratch-path "$BUILD" -Xswiftc -emit-localized-strings \
    -Xswiftc -emit-localized-strings-path -Xswiftc "$PWD/$BUILD/strings" >/dev/null
python3 - "$BUILD/strings" <<'PY'
import glob, json, plistlib, re, subprocess, sys

wanted = set()
for path in glob.glob(sys.argv[1] + "/*.stringsdata"):
    data = json.load(open(path))
    if "/Sources/Switch2" in data["source"]:
        wanted |= {entry["key"] for table in data["tables"].values() for entry in table}
if len(wanted) < 100:
    sys.exit(f"Only {len(wanted)} texts found; the extraction does not work.")

failed = False
for path in sorted(glob.glob("App/*.lproj/Localizable.strings")):
    if "/en.lproj/" in path:
        continue
    xml = subprocess.run(["plutil", "-convert", "xml1", "-o", "-", path], check=True, capture_output=True).stdout
    strings = plistlib.loads(xml)
    placeholders = lambda text: sorted(re.findall(r"%(?:\d+\$)?(?:@|lld|%)", text))
    problems = [f"missing: {key}" for key in sorted(wanted - strings.keys())]
    problems += [f"unused: {key}" for key in sorted(strings.keys() - wanted)]
    problems += [f"placeholders differ: {key}" for key, text in strings.items() if placeholders(key) != placeholders(text)]
    print(f"{path}: {len(strings)} texts, {len(problems)} problems", *problems, sep="\n  ")
    failed |= bool(problems)
sys.exit(failed)
PY
