#!/usr/bin/python3
"""Read the exact version's user-facing changes for a Release."""

import argparse
from pathlib import Path
import re


def version_changes(changelog, version):
    lines = changelog.splitlines()
    headings = [index for index, line in enumerate(lines) if line == f"## {version}"]
    if len(headings) != 1:
        raise ValueError(f"CHANGELOG.md must contain exactly one '## {version}' section.")
    start = headings[0] + 1
    end = next((index for index in range(start, len(lines)) if lines[index].startswith("## ")), len(lines))
    changes = "\n".join(lines[start:end]).strip()
    if not re.search(r"^- \S", changes, flags=re.MULTILINE):
        raise ValueError(f"CHANGELOG.md section {version} must include at least one change ('- ...').")
    return changes + "\n"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("version", help="Version.plist CFBundleShortVersionString")
    arguments = parser.parse_args()
    changelog = Path(__file__).resolve().parent.parent / "CHANGELOG.md"
    try:
        changes = version_changes(changelog.read_text(encoding="utf-8"), arguments.version)
    except (OSError, ValueError) as error:
        parser.exit(1, f"{error}\n")
    print("## 本次更新\n\n" + changes)


if __name__ == "__main__":
    main()
