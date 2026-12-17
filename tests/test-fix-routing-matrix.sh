#!/usr/bin/env bash
# test-fix-routing-matrix.sh — the routing matrix may not drift from the findings schema.
#
# For every (producer, category) pair declared under "Per-Skill Category Vocabulary" in
# finding-shape.md and findings-schema.md, fix-routing.md must name an owner, and every owner it names must be a skill
# that exists on disk (or one of the sanctioned pseudo-owners).
#
# The expectations are DERIVED from those two files, so adding a category there without a
# routing row fails the suite instead of silently becoming unroutable at runtime. A category that only a
# checklist names is the same gap one step earlier, so every "category: `x`" of a checklist must be declared.
set -uo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

command -v python3 >/dev/null 2>&1 || { echo "skip: python3 not on PATH"; exit 77; }

python3 <<'PY'
import os
import re
import subprocess
import sys

SCHEMAS = ("skills/context/references/finding-shape.md", "skills/context/references/findings-schema.md")
MATRIX = "skills/context/references/fix-routing.md"

# Owners that are deliberately not a skill directory:
#   inline   — remediate edits these itself (marketplace metadata/packaging)
#   none     — informational only, no remediation owner (breeze-compat/magento-init)
#   unrouted — the explicit "no row matched" bucket
PSEUDO = {"inline", "none", "unrouted"}

blocks = []
for path in SCHEMAS:
    vocab = re.search(r"## Per-Skill Category Vocabulary(.*?)(?:\n## |\Z)", open(path, encoding="utf-8").read(), re.S)
    if not vocab:
        sys.exit("FAIL: could not find the Per-Skill Category Vocabulary section in " + path)
    blocks += re.split(r"\n### ", vocab.group(1))[1:]

# Each "### <producer>" heading is followed by `category` tokens separated by "|".
# Harvest only the FIRST backticked token of each pipe-separated term: the parenthetical
# prose after a category may itself contain backticks (the lint section cites
# `subcategory` and `lint/references/surface-invariants.md`), and those are not categories.
TERM = re.compile(r"^`([a-z][a-z0-9_-]*)`")
pairs = []
for block in blocks:
    lines = block.splitlines()
    producer = lines[0].strip()
    body = "\n".join(lines[1:])
    for term in body.split("|"):
        m = TERM.match(term.strip())
        if m:
            pairs.append((producer, m.group(1)))

if not pairs:
    sys.exit("FAIL: parsed zero (producer, category) pairs from " + " and ".join(SCHEMAS))

# "(category: `x`)" in a heading and the "`x`" column of a table, in the references of a producer.
declared = {}
for producer, category in pairs:
    declared.setdefault(producer, set()).add(category)
checked = 0
checklists = []
for producer in declared:
    folder = os.path.join("skills", producer, "references")
    for name in sorted(os.listdir(folder)) if os.path.isdir(folder) else []:
        if name.endswith(".md"):
            checklists.append((producer, os.path.join(folder, name)))
problems = []
for producer, path in checklists:
    text = open(path, encoding="utf-8").read()
    named = set(re.findall(r"\(category: `([a-z0-9_-]+)`\)", text))
    column = None
    for line in text.splitlines():
        cells = [c.strip() for c in line.strip().strip("|").split("|")] if line.startswith("|") else None
        if cells is None:
            column = None
        elif column is None:
            column = next((i for i, c in enumerate(cells) if c.lower() == "category"), -1)
        elif 0 <= column < len(cells) and re.fullmatch(r"`[a-z0-9_-]+`", cells[column]):
            named.add(cells[column].strip("`"))
    checked += len(named)
    for category in sorted(named - declared[producer]):
        problems.append(f"{path}: category '{category}' is not in the vocabulary of {producer}")
if not checked:
    sys.exit("FAIL: no checklist names a category any more; adjust this test to their new form")

skills = {d for d in os.listdir("skills") if os.path.isdir(os.path.join("skills", d))}

for producer, category in sorted(set(pairs)):
    out = subprocess.run(
        ["bash", "skills/context/scripts/route-finding.sh",
         f"--skill={producer}", f"--category={category}"],
        capture_output=True, text=True,
    )
    if out.returncode != 0:
        problems.append(f"{producer}/{category}: resolver exited {out.returncode}")
        continue
    owner = out.stdout.split("\t")[0].strip()
    if owner == "unrouted":
        problems.append(
            f"{producer}/{category}: declared in the schema files but has no row in fix-routing.md"
        )
    elif owner not in skills and owner not in PSEUDO:
        problems.append(f"{producer}/{category}: owner '{owner}' is not a skill on disk")

# Every owner named anywhere in the matrix must also be real, and every gate must be known.
matrix = open(MATRIX, encoding="utf-8").read()
block = re.search(r"<!-- BEGIN ROUTING TABLE.*?-->(.*?)<!-- END ROUTING TABLE -->", matrix, re.S)
if not block:
    sys.exit("FAIL: ROUTING TABLE markers not found in " + MATRIX)

rows = 0
for line in block.group(1).splitlines():
    parts = line.rstrip("\n").split("\t")
    if len(parts) != 6:
        continue
    rows += 1
    owner, gate = parts[4], parts[5]
    if owner not in skills and owner not in PSEUDO:
        problems.append(f"matrix row names unknown owner '{owner}'")
    if gate not in {"auto", "batch", "manual"}:
        problems.append(f"matrix row for {parts[0]}/{parts[1]} has unknown gate '{gate}'")

if rows == 0:
    sys.exit("FAIL: the ROUTING TABLE block contains no 6-column rows — is it tab-separated?")

if problems:
    print("FAIL: routing matrix drifted from the findings schema")
    for p in sorted(set(problems)):
        print("  " + p)
    sys.exit(1)

print(f"PASS: all {len(set(pairs))} schema categories route to a real owner ({rows} matrix rows)")
PY
