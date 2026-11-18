#!/usr/bin/env python3
"""Convert legacy two-tab stock tables to display-width-aligned text."""
import os
import re
from pathlib import Path
import sys
import tempfile
import unicodedata


def width(text):
    return sum(0 if unicodedata.combining(c) else 2 if unicodedata.east_asian_width(c) in ('W', 'F') else 1 for c in text)


def align(text):
    lines = text.splitlines()
    # Accept both legacy Tab tables and previously padded six-column tables.
    in_table = False
    for n, line in enumerate(lines):
        if line.startswith('正股'):
            in_table = True
        elif not line.strip():
            in_table = False
        if in_table and '\t\t' not in line:
            match = re.fullmatch(r'(.*\S)' + r'[ \u3000]+(\S+)' * 5, line.strip())
            cells = list(match.groups()) if match else []
            if len(cells) != 6:
                raise ValueError(f'第 {n + 1} 行不是六列表格')
            lines[n] = '\t\t'.join(cells)
    output = []
    i = 0
    while i < len(lines):
        if '\t\t' not in lines[i]:
            output.append(lines[i].replace('字段以两个 Tab 分隔', '字段按显示宽度以空格对齐'))
            i += 1
            continue
        rows = []
        while i < len(lines) and '\t\t' in lines[i]:
            row = lines[i].split('\t\t')
            if len(row) != 6 or any('\t' in cell for cell in row):
                raise ValueError(f'第 {i + 1} 行不是六列表格')
            rows.append(row)
            i += 1
        # Balance wide glyphs and Latin glyphs separately. An ideographic space
        # follows the CJK font's width even when it is not twice the Latin width.
        def counts(value):
            wide = sum(unicodedata.east_asian_width(c) in ('W', 'F') for c in value)
            narrow = sum(not unicodedata.combining(c) and unicodedata.east_asian_width(c) not in ('W', 'F') for c in value)
            return wide, narrow
        targets = [(max(counts(row[j])[0] for row in rows),
                    max(counts(row[j])[1] for row in rows)) for j in range(6)]
        for row in rows:
            cells = []
            for j, value in enumerate(row):
                wide, narrow = counts(value)
                pad = '\u3000' * (targets[j][0] - wide) + ' ' * (targets[j][1] - narrow)
                cells.append(value + pad)
            line = ' '.join(cells)
            assert counts(line) == (sum(t[0] for t in targets), sum(t[1] for t in targets) + 5)
            output.append(line.rstrip())
    return '\n'.join(output) + ('\n' if text.endswith('\n') else '')


def main():
    path = Path(sys.argv[1])
    original = path.read_text(encoding='utf-8')
    formatted = align(original)
    if original == formatted:
        return
    fd, temporary = tempfile.mkstemp(prefix='.stock-aligned-', dir=path.parent)
    try:
        with os.fdopen(fd, 'w', encoding='utf-8') as output:
            output.write(formatted)
        os.chmod(temporary, path.stat().st_mode & 0o777)
        os.replace(temporary, path)
    finally:
        if os.path.exists(temporary):
            os.unlink(temporary)


if __name__ == '__main__':
    main()
