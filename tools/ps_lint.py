#!/usr/bin/env python3
"""Tiny static sanity check for PowerShell files (used because pwsh could not be installed in the build sandbox).
Checks: balanced () [] {} outside strings/comments, unterminated strings, non-ASCII chars in .ps1/.psm1
(PS 5.1 misreads UTF-8 without BOM), and PS 5.1-incompatible syntax (?. ?? ternary, &&, ||, -Parallel).
This is NOT a parser: it catches structural typos only."""
import sys, re, glob

PAIRS = {')': '(', ']': '[', '}': '{'}
PS7_ONLY = [(r'\?\?', 'null-coalescing ??'), (r'\?\.', 'null-conditional ?.'), (r'(?<![|&])&&(?![&])', 'pipeline chain &&'),
            (r'\s\|\|\s', 'pipeline chain ||'), (r'-Parallel\b', 'ForEach -Parallel')]


def scan(path):
    src = open(path, encoding='utf-8').read()
    errs = []
    for i, line in enumerate(src.splitlines(), 1):
        if any(ord(c) > 127 for c in line):
            errs.append(f'{path}:{i}: non-ASCII character (keep Arabic in JSON)')
    stack = []; i = 0; n = len(src); line = 1; code_chars = []
    while i < n:
        c = src[i]
        if c == '\n':
            line += 1; code_chars.append(c); i += 1; continue
        if src.startswith('<#', i):
            j = src.find('#>', i + 2)
            if j < 0: errs.append(f'{path}:{line}: unterminated block comment'); break
            line += src.count('\n', i, j); i = j + 2; continue
        if c == '#':
            j = src.find('\n', i); i = n if j < 0 else j; continue
        if src.startswith("@'", i) or src.startswith('@"', i):
            q = src[i + 1]; j = src.find('\n' + q + '@', i + 2)
            if j < 0: errs.append(f'{path}:{line}: unterminated here-string'); break
            line += src.count('\n', i, j + 1); i = j + 3; code_chars.append('S'); continue
        if c == '`':
            i += 2; continue
        if c == "'":
            j = i + 1
            while j < n:
                if src[j] == "'" and j + 1 < n and src[j + 1] == "'": j += 2; continue
                if src[j] == "'": break
                j += 1
            if j >= n: errs.append(f'{path}:{line}: unterminated single-quoted string'); break
            line += src.count('\n', i, j); i = j + 1; code_chars.append('S'); continue
        if c == '"':
            j = i + 1; depth = 0
            while j < n:
                if src[j] == '`': j += 2; continue
                if src.startswith('$(', j): depth += 1; j += 2; continue
                if src[j] == ')' and depth: depth -= 1; j += 1; continue
                if src[j] == '"' and depth == 0: break
                j += 1
            if j >= n: errs.append(f'{path}:{line}: unterminated double-quoted string'); break
            line += src.count('\n', i, j); i = j + 1; code_chars.append('S'); continue
        if src.startswith('${', i):
            j = src.find('}', i); i = j + 1; code_chars.append('V'); continue
        if c in '([{':
            stack.append((c, line))
        elif c in ')]}':
            if not stack or stack[-1][0] != PAIRS[c]:
                errs.append(f'{path}:{line}: unmatched {c}' + (f' (open {stack[-1][0]} from line {stack[-1][1]})' if stack else '')); break
            stack.pop()
        code_chars.append(c); i += 1
    for ch, ln in stack[-3:]:
        errs.append(f'{path}:{ln}: unclosed {ch}')
    code = ''.join(code_chars)
    for rx, name in PS7_ONLY:
        for m in re.finditer(rx, code):
            errs.append(f'{path}: PS7-only syntax: {name}')
            break
    return errs


files = sys.argv[1:] or glob.glob('**/*.ps1', recursive=True) + glob.glob('**/*.psm1', recursive=True)
allerr = []
for f in sorted(files):
    allerr += scan(f)
for e in allerr: print(e)
print(f'{len(files)} files checked, {len(allerr)} problem(s)')
sys.exit(1 if allerr else 0)
