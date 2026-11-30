#!/usr/bin/env python3
"""Check that every module of a configs file sets every const of its spec.

`quint typecheck` accepts a configs module that leaves out a const, and
`quint verify` then fails with "Name ... not found" when it flattens the
module. Usage: check-config-consts.py Spec.qnt SpecConfigs.qnt
"""
import re
import sys

spec = open(sys.argv[1]).read()
configs = open(sys.argv[2]).read()
consts = set(re.findall(r"^\s*const (\w+):", spec, re.M))
bad = 0
for m in re.finditer(r"\nmodule (\w+) \{\n(.*?)\n\}", configs, re.S):
    missing = consts - set(re.findall(r"^\s*(\w+) =", m.group(2), re.M))
    if missing:
        bad += 1
        print(f"{sys.argv[2]}: module {m.group(1)} does not set {', '.join(sorted(missing))}")
sys.exit(1 if bad else 0)
