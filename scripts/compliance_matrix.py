#!/usr/bin/env python3
"""Generate docs/compliance-matrix.md from docs/compliance.yaml, and check it.

docs/compliance.yaml is the single source for the citation -> blocks matrix.
This script renders its tables into docs/compliance-matrix.md (between the
BEGIN/END markers; the prose around them is hand-written) and checks that the
matrix and the per-module README mapping tables tell the same story:

  * every block named in the YAML is a directory under modules/;
  * every module appears in at least one matrix row;
  * a citation in a module README's HIPAA control mapping table has a matrix
    row that lists the module, and a matrix row that lists a module has a
    matching row in that module's README;
  * mismatches are allowed only when docs/compliance.yaml lists them under
    readme_exceptions, with a reason.

Usage:
    python scripts/compliance_matrix.py          # regenerate, then check
    python scripts/compliance_matrix.py --check  # CI: fail if stale or inconsistent

Needs PyYAML.
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT / "docs" / "compliance.yaml"
MATRIX = ROOT / "docs" / "compliance-matrix.md"
MODULES = ROOT / "modules"

BEGIN = "<!-- BEGIN_COMPLIANCE_MATRIX: generated from docs/compliance.yaml by scripts/compliance_matrix.py; do not edit by hand -->"
END = "<!-- END_COMPLIANCE_MATRIX -->"

README_ROW = re.compile(r"^\|\s*(164\.[^|]+?)\s*\|")


def load() -> dict:
    with SOURCE.open(encoding="utf-8") as f:
        data = yaml.safe_load(f)
    for section in data["sections"]:
        for row in section["rows"]:
            row.setdefault("blocks", [])
    data.setdefault("readme_exceptions", [])
    return data


def render(data: dict) -> str:
    out = [BEGIN, ""]
    for section in data["sections"]:
        out += [f"## {section['heading']}", ""]
        out += ["| Citation | Safeguard | R/A | Blocks | Coverage |", "|---|---|---|---|---|"]
        for row in section["rows"]:
            blocks = ", ".join(f"`{b}`" for b in row["blocks"])
            note = row.get("blocks_note")
            cell = " ".join(x for x in (blocks, note) if x) or "—"
            out.append(
                f"| {row['citation']} | {row['safeguard']} | {row['ra']} | {cell} | {row['coverage']} |"
            )
        out.append("")
    out.append(END)
    return "\n".join(out)


def splice(text: str, generated: str) -> str:
    start, end = text.find(BEGIN), text.find(END)
    if start == -1 or end == -1 or end < start:
        sys.exit(f"{MATRIX.relative_to(ROOT)}: generation markers missing or out of order")
    return text[:start] + generated + text[end + len(END):]


def expand(citation: str) -> list[str]:
    """'164.312(e)(1), (e)(2)(ii)' -> ['164.312(e)(1)', '164.312(e)(2)(ii)']."""
    head, *rest = [p.strip() for p in citation.split(",")]
    head = head.split(" ")[0]  # '164.310 (all standards)' -> '164.310'
    section = head.split("(")[0]
    return [head] + [section + p for p in rest]


def covers(a: str, b: str) -> bool:
    """True when one citation is the other or a sub-paragraph of it."""
    return a.startswith(b) or b.startswith(a)


def readme_citations(block: str) -> list[str]:
    readme = MODULES / block / "README.md"
    text = readme.read_text(encoding="utf-8")
    if "## HIPAA control mapping" not in text:
        return []
    table = text.split("## HIPAA control mapping", 1)[1]
    return [m.group(1) for line in table.splitlines() if (m := README_ROW.match(line))]


def check(data: dict) -> list[str]:
    errors: list[str] = []
    modules = sorted(p.name for p in MODULES.iterdir() if (p / "main.tf").is_file())
    rows = [row for s in data["sections"] for row in s["rows"]]
    exceptions = {(e["block"], e["citation"]) for e in data["readme_exceptions"]}
    for e in data["readme_exceptions"]:
        if not str(e.get("reason", "")).strip():
            errors.append(f"readme_exceptions: {e['block']} {e['citation']} needs a reason")

    named = {b for row in rows for b in row["blocks"]}
    for b in sorted(named - set(modules)):
        errors.append(f"compliance.yaml names block '{b}', but modules/{b}/ does not exist")
    for m in sorted(set(modules) - named):
        errors.append(f"modules/{m} appears in no compliance.yaml row")

    for block in modules:
        cited = readme_citations(block)
        if not cited:
            errors.append(f"modules/{block}/README.md has no HIPAA control mapping rows")
            continue
        # README -> matrix: the module's claim is credited to it in the matrix.
        for c in cited:
            credited = any(
                block in row["blocks"] and any(covers(c, x) for x in expand(row["citation"]))
                for row in rows
            )
            if not credited and (block, c) not in exceptions:
                errors.append(
                    f"modules/{block}/README.md cites {c}, but no compliance.yaml row for it lists '{block}'"
                )
        # matrix -> README: the matrix credit is backed by the module's own table.
        for row in rows:
            if block not in row["blocks"]:
                continue
            parts = expand(row["citation"])
            backed = any(covers(c, x) for c in cited for x in parts)
            if not backed and (block, row["citation"]) not in exceptions:
                errors.append(
                    f"compliance.yaml credits '{block}' for {row['citation']}, but modules/{block}/README.md has no row for it"
                )
    return errors


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n", 1)[0])
    parser.add_argument("--check", action="store_true", help="fail if the matrix is stale or inconsistent; write nothing")
    args = parser.parse_args()

    data = load()
    current = MATRIX.read_text(encoding="utf-8")
    wanted = splice(current, render(data))

    errors = check(data)
    if args.check:
        if wanted != current:
            errors.insert(
                0,
                "docs/compliance-matrix.md is out of date with docs/compliance.yaml; "
                "run: python scripts/compliance_matrix.py",
            )
    elif wanted != current:
        MATRIX.write_text(wanted, encoding="utf-8", newline="\n")
        print("updated docs/compliance-matrix.md")

    for e in errors:
        print(f"error: {e}", file=sys.stderr)
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
