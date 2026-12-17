"""Collects licences of every Rust crate linked into mm6_engine (Windows
and Android, normal dependencies only) into assets/licenses/rust_crates.json.

Fails when a crate offers no permissive option (GPL/AGPL/LGPL/unknown), so
a copyleft dependency can never slip into the app unnoticed.

Usage: python tool/collect_rust_licenses.py
"""

import json
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CRATE = os.path.join(ROOT, "native", "mm6_engine")
OUT = os.path.join(ROOT, "assets", "licenses", "rust_crates.json")
TARGETS = ("x86_64-pc-windows-msvc", "aarch64-linux-android")

# Permissive licences acceptable inside the app (see CLAUDE.md).
ALLOWED = {
    "MIT", "MIT-0", "Apache-2.0", "Apache-2.0 WITH LLVM-exception", "BSD-2-Clause", "BSD-3-Clause",
    "ISC", "Zlib", "MPL-2.0", "Unicode-3.0", "Unicode-DFS-2016", "BSL-1.0", "0BSD", "CC0-1.0",
    "Unlicense", "CDLA-Permissive-2.0",
}
LICENSE_FILE = re.compile(r"^(LICEN[CS]E|COPYING|UNLICENSE|NOTICE)([-_.].*)?$", re.I)


def acceptable(expr: str) -> bool:
    """True if at least one OR-alternative consists only of allowed ids."""
    expr = expr.replace("/", " OR ").replace("(", " ").replace(")", " ")
    for alt in re.split(r"\s+OR\s+", expr):
        parts = [p.strip() for p in re.split(r"\s+AND\s+", alt) if p.strip()]
        if parts and all(p in ALLOWED for p in parts):
            return True
    return False


def classify(text: str) -> str:
    """SPDX id for a crate that only ships a licence file."""
    t = " ".join(text.split()).lower()
    if "apache license version 2.0" in t:
        return "Apache-2.0"
    if "permission is hereby granted, free of charge" in t:
        return "MIT"
    if "redistribution and use in source and binary forms" in t:
        return "BSD-3-Clause" if "neither the name" in t else "BSD-2-Clause"
    return ""


def linked(target: str) -> dict:
    """The crates that end up in the engine for [target], by package id."""
    meta = json.loads(
        subprocess.check_output(
            ["cargo", "metadata", "--format-version", "1", "--filter-platform", target],
            cwd=CRATE,
        )
    )
    pkgs = {p["id"]: p for p in meta["packages"]}
    nodes = {n["id"]: n for n in meta["resolve"]["nodes"]}
    root = meta["resolve"]["root"]

    # Walk normal (non-dev, non-build) dependencies from the root crate.
    seen, stack = set(), [root]
    while stack:
        nid = stack.pop()
        if nid in seen:
            continue
        seen.add(nid)
        for dep in nodes[nid]["deps"]:
            if any(k["kind"] is None for k in dep["dep_kinds"]):
                stack.append(dep["pkg"])
    seen.discard(root)
    return {i: pkgs[i] for i in seen}


def main() -> int:
    pkgs = {}
    for target in TARGETS:
        pkgs.update(linked(target))

    problems, groups = [], {}
    for pid in sorted(pkgs, key=lambda i: (pkgs[i]["name"], pkgs[i]["version"])):
        p = pkgs[pid]
        expr = p.get("license") or ""
        if not expr and p.get("license_file"):
            path = os.path.join(os.path.dirname(p["manifest_path"]), p["license_file"])
            if os.path.isfile(path):
                with open(path, encoding="utf-8", errors="replace") as fh:
                    expr = classify(fh.read())
        if not acceptable(expr):
            problems.append(f"{p['name']} {p['version']}: {expr or 'no licence field'}")
            continue
        folder = os.path.dirname(p["manifest_path"])
        texts = []
        for f in sorted(os.listdir(folder)):
            path = os.path.join(folder, f)
            if LICENSE_FILE.match(f) and os.path.isfile(path):
                with open(path, encoding="utf-8", errors="replace") as fh:
                    texts.append(fh.read().strip())
        if p.get("license_file"):
            path = os.path.join(folder, p["license_file"])
            if os.path.isfile(path):
                with open(path, encoding="utf-8", errors="replace") as fh:
                    texts.append(fh.read().strip())
        text = "\n\n".join(dict.fromkeys(texts)) or (
            f"Licensed under {expr}. Full text: https://spdx.org/licenses/ (crate ships no licence file)."
        )
        key = (expr, text)
        groups.setdefault(key, []).append(f"{p['name']} {p['version']}")

    if problems:
        print("Crates without a permissive licence option:", file=sys.stderr)
        for line in problems:
            print("  " + line, file=sys.stderr)
        return 1

    entries = [
        {"crates": crates, "license": expr, "text": text}
        for (expr, text), crates in sorted(groups.items(), key=lambda kv: kv[1][0])
    ]
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    with open(OUT, "w", encoding="utf-8") as fh:
        json.dump(entries, fh, ensure_ascii=False, indent=1)
        fh.write("\n")
    total = sum(len(e["crates"]) for e in entries)
    print(f"{total} crates, {len(entries)} distinct licence texts -> {os.path.relpath(OUT, ROOT)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
