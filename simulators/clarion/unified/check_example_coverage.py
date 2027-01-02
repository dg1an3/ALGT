"""Check that the example Clarion projects use what the simulator supports.

    python3 check_example_coverage.py              # table, exit 1 on a gap
    python3 check_example_coverage.py --markdown   # the same as a Markdown table

ALGT's simulator is evidence about legacy medical-device code only where that
code uses a feature the simulator runs. So every simulator feature should be
used by two kinds of example project in samples/clarion/:

  medical  the dH ports (dh-*) and the other medical examples
  RADAR    the radar terminal, modem and picture database

FEATURES below is the catalogue. A feature counts as used by a group when its
pattern matches the code (comments and string contents removed) of any
.clw or .inc file in one of the group's projects. A group may be waived for a
feature, with the reason, when no idiomatic use exists there.

The check also fails when the simulator has a builtin that no catalogue entry
names, so a new builtin cannot be added without deciding where the examples
use it. A new language feature (statement, declaration, attribute) has no such
tripwire: add its entry here by hand, with its use in both groups and a check
in test_examples.pl (see AGENTS.md, "Examples follow the simulator").
"""
import glob
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
PROJECTS = os.path.normpath(os.path.join(HERE, '..', '..', '..', 'samples', 'clarion'))

GROUPS = {
    'medical': ['dh-volume', 'dh-rtmodel', 'dh-mtl', 'dh-graph',
                'brimstone-dose', 'brimstone-kernel', 'brimstone-optim',
                'penbeam-edit', 'penbeam-edit-simple', 'penbeam-indens',
                'treatment-offset', 'diagnosis-store', 'bisim-template'],
    'RADAR': ['radar-term', 'radar-modem', 'radar-picdb'],
}

DOS_ONLY = ('the dH, medical and RADAR DLLs use the DOS driver, and their '
            'builds link no TopSpeed or SQL driver')


SETS_PC_CLOCK = ('it sets the date or time of the PC itself, so the ctypes test would '
                 'change the clock of the machine it runs on')


def calls(*names):
    """Pattern for a call of any of the builtins."""
    return r'\b(' + '|'.join(names) + r')\s*\('


# (feature, pattern, builtins it covers, {group: waiver reason})
FEATURES = [
    # --- Declarations ---
    ('EQUATE constant', r'\bEQUATE\s*\(\s*[-0-9]', (), {}),
    ('String EQUATE', r"\bEQUATE\s*\(\s*'", (), {}),
    ('DIM of a named constant', r'\bDIM\s*\(\s*[A-Za-z_]', (), {}),
    ('ITEMIZE', r'\bITEMIZE\b', (), {}),
    ('INCLUDE', r'\bINCLUDE\s*\(', (), {}),
    ('COMPILE / OMIT', r'\b(COMPILE|OMIT)\s*\(', (), {}),
    ('GROUP,PRE', r'\bGROUP\b[^\n]*\bPRE\s*\(', (), {}),
    ('LIKE', r'\bLIKE\s*\(', (), {}),
    ('STRING initial value', r"\bSTRING\s*\(\s*'", (), {}),
    ('QUEUE with SORT', r'\bQUEUE\b', ('SORT', 'FREE', 'RECORDS'), {}),
    ('QUEUE,TYPE', r'\bQUEUE\s*,\s*TYPE\b', (), {}),
    ('ADD(Queue, Key)', r'\bADD\s*\([^,)\n]+,', (), {}),
    ('DIM(a, b) with MAXIMUM', r'\bDIM\s*\([^)\n]+,', ('MAXIMUM',), {}),
    ('Array OVER a STRING', r'\bDIM\s*\([^\n]*\bOVER\s*\(', (), {}),
    ('FILE with KEY', r'\bKEY\s*\(', (),
     {'medical': DOS_ONLY, 'RADAR': DOS_ONLY}),
    ('CLASS', r'\bCLASS\b', (), {}),
    ('Reference (&type, &=) with NEW / DISPOSE', r'&=|\bNEW\s*\(', ('DISPOSE',), {}),
    ('ROUTINE / DO', r'\bROUTINE\b', (), {}),
    ('ROUTINE with DATA', r'\bROUTINE\s*\n\s*DATA\b', (), {}),
    ('Implicit variable (Name#)', r'\b[A-Za-z_][\w:]*#', (), {}),
    ('WINDOW and events', r'\bACCEPT\b',
     ('ACCEPTED', 'EVENT', 'FIELD', 'CHOICE', 'SELECT', 'ENABLE', 'DISABLE',
      'DISPLAY', 'MESSAGE', 'BEEP', 'PROPGET__', 'PROPSET__'), {}),
    # --- Statements and expressions ---
    ('ELSIF', r'\bELSIF\b', (), {}),
    ('CASE ... OF a TO b', r'\bOF\s+[^\n;]+\bTO\b', (), {}),
    ('OROF', r'\bOROF\b', (), {}),
    ('LOOP WHILE / UNTIL', r'\bLOOP\s+(WHILE|UNTIL)\b|\bUNTIL\b', (), {}),
    ('LOOP ... BY', r'\bLOOP\b[^\n]*\bBY\b', (), {}),
    ('LOOP n TIMES', r'\bLOOP\b[^\n]*\bTIMES\b', (), {}),
    ('CYCLE', r'\bCYCLE\b', (), {}),
    ('*= and /=', r'[*/]=', (), {}),
    ('Deep assignment :=:', r':=:', (), {}),
    ('String slice S[a : b]', r'\[[^\]\n]*:[^\]\n]*\]', (), {}),
    ('Modulo %', r'%', (), {}),
    ('Scientific literal', r'\b\d+\.?\d*[eE][-+]?\d+\b', (), {}),
    ('Hex literal', r'\b0[0-9A-Fa-f]+[hH]\b', (), {}),
    ('Binary literal', r'\b[01]+[bB]\b', (), {}),
    ('NOT / ~', r'\bNOT\b|~', (), {}),
    ('Line continuation |', r'\|\s*$', (), {}),
    # --- Parameters ---
    ('By-reference *type parameter', r'[(,]\s*\*\s*(LONG|REAL|STRING|SHORT|BYTE|CSTRING|GROUP|QUEUE|\?)', (), {}),
    ('*FILE parameter', r'\*\s*FILE\b', (), {}),
    ('Optional <parameter> with OMITTED', r'\bOMITTED\s*\(', ('OMITTED',), {}),
    ('Indexed control property', r'\{\s*PROP(LIST|STYLE)?\s*:[^}\n]*,', (), {}),
    ('QUEUE() with empty parentheses', r'\bQUEUE\s*\(\s*\)', (), {}),
    ('LIKE with no label', r'(?m)^\s+LIKE\s*\(', (), {}),
    ('GROUP(Type) with no label', r'(?m)^\s+GROUP\s*\(\s*[\w:]+\s*\)', (), {}),
    ('Reference field in a structure', r'(?ms)\bQUEUE\b(?:(?!^\s*END\b).)*?^\s*\w+\s+&\w', (), {}),
    ('Decimal with no leading zero', r'[(=,*+]\s*\.\d', (), {}),
    ('Joined string EQUATE', r"\bEQUATE\s*\(\s*''\s*&", (), {}),
    ('ITEMIZE entry naming another', r'(?ms)\bITEMIZE\b(?:(?!^\s*END\b).)*?\bEQUATE\s*\(\s*[A-Za-z]', (), {}),
    ('Type EQUATE of a type EQUATE', r'\bEQUATE\s*\(\s*[\w:]+_T\s*\)', (), {}),
    ('USHORT', r'\bUSHORT\b', (), {}),
    ('DISABLE a range of controls', r'\bDISABLE\s*\([^()\n]*,', ('DISABLE',), {}),
    ('ENABLE a range of controls', r'\bENABLE\s*\([^()\n]*,', ('ENABLE',), {}),
    ('HIDE', r'(?<![\w:{])HIDE\s*\(', ('HIDE',), {}),
    ('UNHIDE', r'\bUNHIDE\s*\(', ('UNHIDE',), {}),
    ('GET a QUEUE by several fields', r'\bGET\s*\(\s*\w+\s*,\s*[\w:]+\s*,', (), {}),
    ('WINDOW parameter', r'[(,]\s*WINDOW\s+\w', (), {}),
    # --- Types ---
    ('REAL', r'\bREAL\b', (), {}),
    ('BYTE / SHORT', r'\b(BYTE|SHORT)\b', (), {}),
    ('ULONG', r'\bULONG\b', (), {}),
    ('CSTRING', r'\bCSTRING\b', (), {}),
    ('DECIMAL', r'\bP?DECIMAL\s*\(', (), {}),
    # --- Builtins ---
    ('CHOOSE', calls('CHOOSE'), ('CHOOSE',), {}),
    ('ASSERT', calls('ASSERT'), ('ASSERT',), {}),
    ('Trigonometry', calls('SIN', 'COS', 'TAN', 'ASIN', 'ACOS', 'ATAN'),
     ('SIN', 'COS', 'TAN', 'ASIN', 'ACOS', 'ATAN'), {}),
    ('LOGE / LOG10', calls('LOGE', 'LOG10'), ('LOGE', 'LOG10'), {}),
    ('BSHIFT', calls('BSHIFT'), ('BSHIFT',), {}),
    ('BAND / BOR / BXOR', calls('BAND', 'BOR', 'BXOR'), ('BAND', 'BOR', 'BXOR'), {}),
    ('ABS / INT / ROUND / SQRT', calls('ABS', 'INT', 'ROUND', 'SQRT'),
     ('ABS', 'INT', 'ROUND', 'SQRT'), {}),
    ('LEFT / RIGHT / CENTER / ALL', calls('LEFT', 'RIGHT', 'CENTER', 'ALL'),
     ('LEFT', 'RIGHT', 'CENTER', 'ALL'), {}),
    ('NUMERIC / DEFORMAT / FORMAT', calls('NUMERIC', 'DEFORMAT', 'FORMAT'),
     ('NUMERIC', 'DEFORMAT', 'FORMAT'), {}),
    ('DATE / TODAY / CLOCK', calls('DATE', 'TODAY', 'CLOCK'), ('DATE', 'TODAY', 'CLOCK'), {}),
    ('YEAR / MONTH / DAY', calls('YEAR', 'MONTH', 'DAY'), ('YEAR', 'MONTH', 'DAY'), {}),
    ('SETTODAY / SETCLOCK', calls('SETTODAY', 'SETCLOCK'), ('SETTODAY', 'SETCLOCK'),
     {'medical': SETS_PC_CLOCK, 'RADAR': SETS_PC_CLOCK}),
    ('INRANGE', calls('INRANGE'), ('INRANGE',), {}),
    ('STRPOS', calls('STRPOS'), ('STRPOS',), {}),
    ('SETCURSOR', calls('SETCURSOR'), ('SETCURSOR',), {}),
    ('String functions', calls('SUB', 'INSTRING', 'CHR', 'VAL', 'CLIP', 'UPPER', 'LOWER', 'LEN', 'TRIM'),
     ('SUB', 'INSTRING', 'CHR', 'VAL', 'CLIP', 'UPPER', 'LOWER', 'LEN', 'TRIM'), {}),
    ('ADDRESS / SIZE / CLEAR', calls('ADDRESS', 'SIZE', 'CLEAR'), ('ADDRESS', 'SIZE', 'CLEAR'), {}),
    ('File I/O', calls('OPEN', 'CREATE', 'SET', 'NEXT', 'ADD', 'GET', 'PUT', 'CLOSE', 'ERRORCODE'),
     ('OPEN', 'CLOSE', 'CREATE', 'SET', 'NEXT', 'PREVIOUS', 'ADD', 'PUT', 'GET',
      'DELETE', 'ERRORCODE', 'ERROR', 'POINTER', 'EMPTY', 'REMOVE', 'RENAME', 'NAME'), {}),
    ('NULL / SETNULL / SETNONULL', calls('NULL', 'SETNULL', 'SETNONULL'),
     ('NULL', 'SETNULL', 'SETNONULL'),
     {'medical': 'NULL fields need an SQL driver; ' + DOS_ONLY,
      'RADAR': 'NULL fields need an SQL driver; ' + DOS_ONLY}),
]

# Builtins the simulator defines that need no example use. Each says why.
NOT_FOR_EXAMPLES = {
    'POWER': 'not a Clarion builtin (Clarion writes a ^ b); an example using it would not compile',
}


def strip(src):
    """Drop comments and the contents of string literals, keep the quotes."""
    out = []
    for line in src.splitlines():
        res, inq = [], False
        for ch in line:
            if ch == "'":
                inq = not inq
                res.append(ch)
            elif inq:
                continue
            elif ch == '!':
                break
            else:
                res.append(ch)
        out.append(''.join(res))
    return '\n'.join(out)


def project_sources():
    srcs = {}
    for d in sorted(os.listdir(PROJECTS)):
        files = sorted(glob.glob(os.path.join(PROJECTS, d, '*.clw')) +
                       glob.glob(os.path.join(PROJECTS, d, '*.inc')))
        if files:
            srcs[d] = '\n'.join(strip(open(f, encoding='latin-1').read()) for f in files)
    return srcs


def simulator_builtins():
    names = set()
    for f in glob.glob(os.path.join(HERE, 'simulator*.pl')):
        names.update(re.findall(r"builtin_call\('([A-Za-z0-9_:]+)'", open(f, encoding='utf-8').read()))
    return names


def main():
    markdown = '--markdown' in sys.argv[1:]
    srcs = project_sources()
    flags = re.I | re.M
    rows, problems, notes = [], [], []
    for feature, pattern, _, waive in FEATURES:
        cells = []
        for group, projects in GROUPS.items():
            users = [p for p in projects if p in srcs and re.search(pattern, srcs[p], flags)]
            if users:
                cells.append(', '.join(users))
                if group in waive:
                    notes.append(f'{feature}: {group} is waived but now uses it; remove the waiver')
            elif group in waive:
                cells.append('waived: ' + waive[group])
            else:
                cells.append('MISSING')
                problems.append(f'{feature}: no {group} example uses it')
        rows.append([feature] + cells)

    named = {b for _, _, builtins, _ in FEATURES for b in builtins} | set(NOT_FOR_EXAMPLES)
    for b in sorted(simulator_builtins() - named):
        problems.append(f"simulator builtin {b} is in no FEATURES entry; add it to one "
                        "(and use it in the examples) or to NOT_FOR_EXAMPLES with a reason")

    headers = ['Feature'] + list(GROUPS)
    if markdown:
        print('| ' + ' | '.join(headers) + ' |')
        print('|' + '---|' * len(headers))
        for r in rows:
            print('| ' + ' | '.join(r) + ' |')
    else:
        widths = [max(len(r[i]) for r in rows + [headers]) for i in range(len(headers))]
        widths = [min(w, 60) for w in widths]
        for r in [headers] + rows:
            print('  '.join(c[:60].ljust(w) for c, w in zip(r, widths)).rstrip())
    for n in notes:
        print('note: ' + n)
    if problems:
        print(f'\n{len(problems)} coverage gap(s):')
        for p in problems:
            print('  ' + p)
        return 1
    print(f'\nAll {len(FEATURES)} features are used by the medical and RADAR examples or waived.')
    return 0


if __name__ == '__main__':
    sys.exit(main())
