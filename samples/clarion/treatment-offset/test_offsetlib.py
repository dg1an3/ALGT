"""ctypes checks for the entry-form exports of OffsetLib.dll.

Run with 32-bit Python, after building OffsetLib.cwproj:
    python test_offsetlib.py
"""
import ctypes
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))


def main():
    lib = ctypes.CDLL(os.path.join(HERE, "bin", "OffsetLib.dll"))
    checks = [
        ("OLFieldOfControl", 2, 1),   # Ant/Post entry
        ("OLFieldOfControl", 4, 3),   # Sup/Inf entry
        ("OLFieldOfControl", 6, 5),   # Left/Right entry
        ("OLFieldOfControl", 1, 0),   # a prompt
        ("OLTitleForm", 12, 11),      # 'Shift 12 mm'
    ]
    checks += [
        ("OLLockShift", (1, 2), 111044),
        ("OLLockShift", (0, 3), 99),
        ("OLShiftRecord", 3, 33421),
        ("OLShiftColumns", (1, 55), 1055020),   # column 1 set, column 2 as before
        ("OLShiftColumns", (2, 35), 1020035),
    ]
    failed = 0
    for name, arg, want in checks:
        args = arg if isinstance(arg, tuple) else (arg,)
        got = getattr(lib, name)(*args)
        ok = got == want
        failed += not ok
        print(f"  [{'PASS' if ok else 'FAIL'}] {name}({arg}) = {got}, expected {want}")
    print(f"\nResults: {len(checks) - failed}/{len(checks)} passed")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
