#!/usr/bin/env python3
"""Checks every L("English", "עברית") call in the Swift sources.

Fails if a call does not have exactly two string literals, if one of them is empty,
if the Hebrew text has no Hebrew letter, or if the English text contains Hebrew letters.
Usage: python3 scripts/check_translations.py [folder]   (default: Sources)
Only the Python standard library is used.
"""
import os
import re
import sys

HEBREW = re.compile(r"[א-ת]")
IDENT = re.compile(r"[A-Za-z0-9_.]")


def skip_space(s, i):
    while i < len(s):
        if s[i].isspace():
            i += 1
        elif s.startswith("//", i):
            j = s.find("\n", i)
            i = len(s) if j < 0 else j + 1
        elif s.startswith("/*", i):
            j = s.find("*/", i + 2)
            i = len(s) if j < 0 else j + 2
        else:
            break
    return i


def read_string(s, i):
    """Reads a Swift string literal that starts at s[i] == '"'.
    Returns (text without interpolations, raw text, index after the closing quote)."""
    if s.startswith('"""', i):
        raise ValueError("multi-line strings are not supported in L()")
    assert s[i] == '"'
    i += 1
    text, raw = [], []
    while i < len(s):
        ch = s[i]
        if ch == "\n":
            raise ValueError("unterminated string")
        if ch == '"':
            return "".join(text), "".join(raw), i + 1
        if ch == "\\":
            if s.startswith("\\(", i):
                # Interpolation: skip to the matching parenthesis, including nested strings
                depth, j = 1, i + 2
                while j < len(s) and depth:
                    if s[j] == '"':
                        _, _, j = read_string(s, j)
                        continue
                    if s[j] == "(":
                        depth += 1
                    elif s[j] == ")":
                        depth -= 1
                    j += 1
                raw.append(s[i:j])
                text.append("…")  # stands for the interpolated value
                i = j
                continue
            raw.append(s[i:i + 2])
            text.append(s[i + 1:i + 2])
            i += 2
            continue
        raw.append(ch)
        text.append(ch)
        i += 1
    raise ValueError("unterminated string")


def skip_plain_string(s, i):
    """Moves past a string literal that is not part of an L() call."""
    if s.startswith('"""', i):
        j = s.find('"""', i + 3)
        return len(s) if j < 0 else j + 3
    try:
        return read_string(s, i)[2]
    except ValueError:
        return i + 1


def check_file(path):
    with open(path, encoding="utf-8") as f:
        s = f.read()
    problems, count = [], 0
    i = 0
    while i < len(s):
        if s.startswith("//", i) or s.startswith("/*", i):
            i = skip_space(s, i)
            continue
        if s[i] == '"':
            i = skip_plain_string(s, i)
            continue
        if s.startswith("L(", i) and (i == 0 or not IDENT.match(s[i - 1])):
            line = s.count("\n", 0, i) + 1
            before = s[max(0, i - 5):i]
            if before.endswith("func "):  # the definition of L itself
                i += 2
                continue
            count += 1
            j = skip_space(s, i + 2)
            try:
                if j >= len(s) or s[j] != '"':
                    raise ValueError("the English text is not a string literal")
                en, _, j = read_string(s, j)
                j = skip_space(s, j)
                if j >= len(s) or s[j] != ",":
                    raise ValueError("expected two texts")
                j = skip_space(s, j + 1)
                if j >= len(s) or s[j] != '"':
                    raise ValueError("the Hebrew text is not a string literal")
                he, _, j = read_string(s, j)
                j = skip_space(s, j)
                if j >= len(s) or s[j] != ")":
                    raise ValueError("expected exactly two texts")
                if not en.strip():
                    problems.append((line, "empty English text"))
                if not he.strip():
                    problems.append((line, "empty Hebrew text"))
                elif not HEBREW.search(he):
                    problems.append((line, "the Hebrew text has no Hebrew letter: %r" % he))
                if HEBREW.search(en):
                    problems.append((line, "the English text contains Hebrew: %r" % en))
                i = j + 1
                continue
            except ValueError as e:
                problems.append((line, str(e)))
                i += 2
                continue
        i += 1
    return count, problems


def main():
    root = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Sources")
    total, failed = 0, 0
    for folder, _, names in os.walk(root):
        for name in sorted(names):
            if not name.endswith(".swift"):
                continue
            path = os.path.join(folder, name)
            count, problems = check_file(path)
            total += count
            for line, message in problems:
                failed += 1
                print("%s:%d: %s" % (os.path.relpath(path), line, message))
    if total == 0:
        print("No L() calls were found in %s" % root)
        return 1
    if failed:
        print("%d problem(s) in %d L() calls" % (failed, total))
        return 1
    print("All %d L() calls have English and Hebrew text" % total)
    return 0


if __name__ == "__main__":
    sys.exit(main())
