"""Tests for RtModelLib - RT treatment planning model library."""
import ctypes
import os
import math
import sys

def main():
    dll_path = os.path.join(os.path.dirname(__file__), "bin", "RtModelLib.dll")
    if not os.path.exists(dll_path):
        print(f"DLL not found: {dll_path}")
        return 1

    lib = ctypes.CDLL(dll_path)

    # Configure return types
    for fn in ['PlanInit', 'PlanClose', 'PlanGetGridW', 'PlanGetGridH', 'PlanGetGridD',
               'PlanSetDensity', 'PlanAddBeam', 'PlanGetBeamCount', 'PlanSetBeamWeight',
               'PlanSetBeamDose', 'PlanAccumulateDose', 'PlanNormalizeDose',
               'PlanAddStructure', 'PlanGetStructureCount', 'PlanSetRegionVoxel',
               'HistCompute', 'HistGetBinCount',
               'PlanAddArc', 'PlanSortBeams', 'PlanGetSortedBeam',
               'PlanCheckStructure']:
        getattr(lib, fn).restype = ctypes.c_long

    for fn in ['PlanGetDensity', 'PlanGetDose', 'PlanGetMaxDose', 'PlanGetBeamDose',
               'PlanGetBeamWeight', 'PlanGetRegionVoxel',
               'HistGetBinValue', 'HistGetCumBinValue',
               'PlanBeamDirection', 'PlanEffectiveMu', 'PlanGetMeanDose',
               'PlanGetStructDoseStat', 'PlanFractionDose']:
        getattr(lib, fn).restype = ctypes.c_double

    passed = 0
    failed = 0

    def check(name, actual, expected, tol=1e-9):
        nonlocal passed, failed
        if isinstance(expected, float):
            ok = abs(actual - expected) < tol
        else:
            ok = actual == expected
        status = "PASS" if ok else "FAIL"
        if not ok:
            print(f"  {status}: {name} — got {actual}, expected {expected}")
            failed += 1
        else:
            print(f"  {status}: {name}")
            passed += 1

    # --- Plan initialization ---
    print("=== Plan Init ===")
    rc = lib.PlanInit(ctypes.c_long(8), ctypes.c_long(8), ctypes.c_long(1))
    check("PlanInit", rc, 0)
    check("GridW", lib.PlanGetGridW(), 8)
    check("GridH", lib.PlanGetGridH(), 8)
    check("GridD", lib.PlanGetGridD(), 1)

    # --- Density ---
    print("\n=== Density ===")
    lib.PlanSetDensity(ctypes.c_long(3), ctypes.c_long(4), ctypes.c_long(0), ctypes.c_double(500.0))
    check("SetDensity/GetDensity", lib.PlanGetDensity(3, 4, 0), 500.0)
    check("Density default", lib.PlanGetDensity(0, 0, 0), 0.0)

    # --- Beams ---
    print("\n=== Beams ===")
    b1 = lib.PlanAddBeam(ctypes.c_double(0.5), ctypes.c_double(0.0),
                         ctypes.c_double(0.0), ctypes.c_double(0.0))
    check("AddBeam", b1, 1)
    check("BeamCount", lib.PlanGetBeamCount(), 1)
    check("BeamWeight", lib.PlanGetBeamWeight(1), 0.5)

    b2 = lib.PlanAddBeam(ctypes.c_double(0.3), ctypes.c_double(90.0),
                         ctypes.c_double(0.0), ctypes.c_double(0.0))
    check("AddBeam 2", b2, 2)
    check("BeamCount", lib.PlanGetBeamCount(), 2)

    # Set beam doses
    lib.PlanSetBeamDose(ctypes.c_long(1), ctypes.c_long(3), ctypes.c_long(4), ctypes.c_long(0),
                        ctypes.c_double(100.0))
    lib.PlanSetBeamDose(ctypes.c_long(2), ctypes.c_long(3), ctypes.c_long(4), ctypes.c_long(0),
                        ctypes.c_double(200.0))
    check("BeamDose 1", lib.PlanGetBeamDose(1, 3, 4, 0), 100.0)
    check("BeamDose 2", lib.PlanGetBeamDose(2, 3, 4, 0), 200.0)

    # --- Dose accumulation ---
    print("\n=== Dose Accumulation ===")
    lib.PlanAccumulateDose()
    # Expected: 0.5*100 + 0.3*200 = 50 + 60 = 110
    check("AccumulatedDose", lib.PlanGetDose(3, 4, 0), 110.0)
    check("MaxDose", lib.PlanGetMaxDose(), 110.0)

    lib.PlanNormalizeDose()
    check("NormalizedDose", lib.PlanGetDose(3, 4, 0), 1.0)

    # --- Structures ---
    print("\n=== Structures ===")
    s1 = lib.PlanAddStructure(ctypes.c_long(1), ctypes.c_long(255),
                              ctypes.c_long(0), ctypes.c_long(0))
    check("AddStructure", s1, 1)
    check("StructureCount", lib.PlanGetStructureCount(), 1)

    lib.PlanSetRegionVoxel(ctypes.c_long(1), ctypes.c_long(3), ctypes.c_long(4),
                           ctypes.c_long(0), ctypes.c_double(1.0))
    check("RegionVoxel", lib.PlanGetRegionVoxel(1, 3, 4, 0), 1.0)

    # --- Histogram ---
    print("\n=== Histogram (DVH) ===")
    lib.HistCompute(ctypes.c_long(1))
    check("BinCount", lib.HistGetBinCount(), 256)
    # With only one voxel at dose=1.0 (max), should be in last bin
    # Cumulative bin 1 should be 1.0 (100% volume receives >= minimum dose)
    cum1 = lib.HistGetCumBinValue(ctypes.c_long(1))
    check("CumBin[1] (all volume)", cum1, 1.0)

    lib.PlanClose()

    # --- Plan review: arcs, delivery order, direction, dose stats, checks ---
    # Same scenario as test_example_rtmodel in simulators/clarion/unified/test_examples.pl
    print("\n=== Plan Review ===")
    L, D = ctypes.c_long, ctypes.c_double
    check("Review PlanInit", lib.PlanInit(L(4), L(4), L(1)), 0)
    check("PlanAddArc", lib.PlanAddArc(L(3), L(350), L(20), D(0.5)), 1)
    check("PlanAddBeam after arc", lib.PlanAddBeam(D(0.8), D(10), D(0), D(0)), 4)
    check("PlanAddArc bad args", lib.PlanAddArc(L(0), L(0), L(10), D(1.0)), -3)
    check("PlanSortBeams", lib.PlanSortBeams(), 4)
    order = [lib.PlanGetSortedBeam(L(p)) for p in range(1, 6)]
    check("Delivery order", order, [4, 2, 3, 1, 0])
    check("BeamDirection x", lib.PlanBeamDirection(L(3), L(1)), 0.5, 1e-6)
    check("BeamDirection y", lib.PlanBeamDirection(L(3), L(2)), math.sqrt(3) / 2, 1e-6)
    check("EffectiveMu", lib.PlanEffectiveMu(D(1), D(100), D(11), D(50)), math.log(2) / 10)
    for x, v in enumerate([200.0, 190.0, 180.0, 100.0]):
        lib.PlanSetBeamDose(L(1), L(x), L(0), L(0), D(v))
    lib.PlanAccumulateDose()
    check("MeanDose", lib.PlanGetMeanDose(), 335.0 / 16)
    # Structure types 1 Target, 2 OAR, 3 Avoid, 4 External
    for st in [1, 2, 3, 4, 2]:
        lib.PlanAddStructure(L(st), L(255), L(0), L(0))
    for s, x in [(1, 0), (1, 1), (1, 2), (2, 3), (3, 0), (4, 0)]:
        lib.PlanSetRegionVoxel(L(s), L(x), L(0), L(0), D(1.0))
    check("Target mean", lib.PlanGetStructDoseStat(L(1), L(1)), 95.0)
    check("Target min", lib.PlanGetStructDoseStat(L(1), L(2)), 90.0)
    check("Target max", lib.PlanGetStructDoseStat(L(1), L(3)), 100.0)
    check("Target voxels", lib.PlanGetStructDoseStat(L(1), L(4)), 3.0)
    for name, s, rx, want in [("Target under-covered", 1, 100.0, 2),
                              ("Target covered", 1, 94.0, 0),
                              ("OAR within limit", 2, 60.0, 0),
                              ("OAR over limit", 2, 40.0, 2),
                              ("Avoid over limit", 3, 60.0, 2),
                              ("External ignored", 4, 60.0, 0),
                              ("Bad structure", 9, 60.0, -2),
                              ("Empty structure", 5, 60.0, -4)]:
        check(name, lib.PlanCheckStructure(L(s), D(rx)), want)

    # Voxel (0,0,0) is in structures 1, 3 and 4: three overlapping pairs
    check("Overlapping pairs", lib.PlanComputeOverlap(), 3)
    check("Overlap target/avoid", lib.PlanGetOverlap(L(3), L(1)), 1)
    check("Overlap target/OAR", lib.PlanGetOverlap(L(1), L(2)), 0)
    check("Target size", lib.PlanGetOverlap(L(1), L(1)), 3)
    check("Overlap bad structure", lib.PlanGetOverlap(L(1), L(9)), -2)
    check("Review flags: overlap", lib.PlanReviewFlags(), 8)
    check("No constraints, none fails", lib.PlanFirstFailure(), 0)
    check("Constraint 3: avoid (fails)", lib.PlanAddConstraint(L(3), L(3), D(60.0)), 1)
    check("Constraint 1: target (met)", lib.PlanAddConstraint(L(1), L(1), D(94.0)), 2)
    check("First failure is the avoid", lib.PlanFirstFailure(), 3)
    check("Constraint 2: OAR (fails)", lib.PlanAddConstraint(L(2), L(2), D(40.0)), 3)
    check("First failure is now the OAR", lib.PlanFirstFailure(), 2)
    check("Constraint bad structure", lib.PlanAddConstraint(L(1), L(9), D(40.0)), -2)
    check("70 Gy in 33 fractions", lib.PlanFractionDose(D(70.0), L(33)), 2.12)
    check("No fractions", lib.PlanFractionDose(D(70.0), L(0)), 0.0)
    check("PlanInit for an empty plan", lib.PlanInit(L(4), L(4), L(1)), 0)
    check("Review flags: empty plan", lib.PlanReviewFlags(), 7)
    check("PlanInit drops constraints", lib.PlanFirstFailure(), 0)

    lib.PlanClose()

    print(f"\n{'='*40}")
    print(f"Results: {passed} passed, {failed} failed")
    return 1 if failed > 0 else 0

if __name__ == "__main__":
    sys.exit(main())
