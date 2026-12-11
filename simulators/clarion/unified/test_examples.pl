%============================================================
% test_examples.pl - Example projects exercise simulator features
%
% Included by test_unified.pl. Each test loads one of the example
% Clarion projects (dH, medical, RADAR) and runs the procedures that
% use simulator features, with the same scenario and expected values
% as the project's own Python ctypes test. When a simulator feature
% is added, add its use to an example project and a check here; see
% check_example_coverage.py for the feature catalogue.
%============================================================

% Numbers compare with a small tolerance (REAL results), anything else
% must unify.
ex_check(Label, Got, Expected) :-
    (   number(Got), number(Expected), abs(Got - Expected) < 1.0e-6
    ->  check(Label, Expected, Expected)
    ;   check(Label, Got, Expected)
    ).

% ex_run(+S0, +Steps, -S): Steps is a list of
%   call(Label, Proc, Args, Expected)  - call and check the result
%   do(Proc, Args)                     - call, ignore the result
ex_run(S, [], S).
ex_run(S0, [call(Label, Proc, Args, Expected)|T], S) :-
    call_procedure(S0, Proc, Args, R, S1),
    ex_check(Label, R, Expected),
    ex_run(S1, T, S).
ex_run(S0, [do(Proc, Args)|T], S) :-
    call_procedure(S0, Proc, Args, _, S1),
    ex_run(S1, T, S).

ex_session(RelPath, S) :-
    atom_concat('../../../clarion_projects/', RelPath, Path),
    read_file_to_string(Path, Src, []),
    init_session(Src, S).

%------------------------------------------------------------
% dH RT_MODEL plan review (clarion_projects/dh-rtmodel)
% Features: string/real EQUATE, ITEMIZE+PRE, COMPILE, QUEUE+SORT,
% CLASS,TYPE + NEW/DISPOSE + reference, ROUTINE with DATA, CASE OF
% ranges, OROF, LOOP n TIMES, modulo, optional <param> + OMITTED,
% CHOOSE, LOGE, SIN/COS, ASSERT, RECORDS, ULONG, ELSIF, CYCLE, DO.
%------------------------------------------------------------

test_example_rtmodel :-
    format("~nExample tests (dH RtModelLib plan review):~n"),
    ex_session('dh-rtmodel/RtModelLib.clw', S0),
    Sqrt3by2 is sqrt(3) / 2,
    Mu is log(2) / 10,
    Mean is 335 / 16,
    ex_run(S0, [
        call('PlanInit(4,4,1)', 'PlanInit', [4, 4, 1], 0),
        call('PlanAddArc(3,350,20,0.5)', 'PlanAddArc', [3, 350, 20, 0.5], 1),
        call('PlanAddBeam after arc', 'PlanAddBeam', [0.8, 10, 0, 0], 4),
        call('PlanAddArc bad args', 'PlanAddArc', [0, 0, 10, 1.0], -3),
        call('PlanSortBeams()', 'PlanSortBeams', [], 4),
        call('sorted 1', 'PlanGetSortedBeam', [1], 4),
        call('sorted 2', 'PlanGetSortedBeam', [2], 2),
        call('sorted 3', 'PlanGetSortedBeam', [3], 3),
        call('sorted 4', 'PlanGetSortedBeam', [4], 1),
        call('sorted 5 (none)', 'PlanGetSortedBeam', [5], 0),
        call('PlanBeamDirection x', 'PlanBeamDirection', [3, 1], 0.5),
        call('PlanBeamDirection y', 'PlanBeamDirection', [3, 2], Sqrt3by2),
        call('PlanEffectiveMu', 'PlanEffectiveMu', [1, 100, 11, 50], Mu),
        do('PlanSetBeamDose', [1, 0, 0, 0, 200.0]),
        do('PlanSetBeamDose', [1, 1, 0, 0, 190.0]),
        do('PlanSetBeamDose', [1, 2, 0, 0, 180.0]),
        do('PlanSetBeamDose', [1, 3, 0, 0, 100.0]),
        do('PlanAccumulateDose', []),
        call('PlanGetMeanDose()', 'PlanGetMeanDose', [], Mean),
        do('PlanAddStructure', [1, 255, 0, 0]),
        do('PlanAddStructure', [2, 255, 0, 0]),
        do('PlanAddStructure', [3, 255, 0, 0]),
        do('PlanAddStructure', [4, 255, 0, 0]),
        do('PlanAddStructure', [2, 255, 0, 0]),
        do('PlanSetRegionVoxel', [1, 0, 0, 0, 1.0]),
        do('PlanSetRegionVoxel', [1, 1, 0, 0, 1.0]),
        do('PlanSetRegionVoxel', [1, 2, 0, 0, 1.0]),
        do('PlanSetRegionVoxel', [2, 3, 0, 0, 1.0]),
        do('PlanSetRegionVoxel', [3, 0, 0, 0, 1.0]),
        do('PlanSetRegionVoxel', [4, 0, 0, 0, 1.0]),
        call('Target mean', 'PlanGetStructDoseStat', [1, 1], 95),
        call('Target min', 'PlanGetStructDoseStat', [1, 2], 90),
        call('Target max', 'PlanGetStructDoseStat', [1, 3], 100),
        call('Target voxels', 'PlanGetStructDoseStat', [1, 4], 3),
        call('Target under-covered', 'PlanCheckStructure', [1, 100.0], 2),
        call('Target covered', 'PlanCheckStructure', [1, 94.0], 0),
        call('OAR within limit', 'PlanCheckStructure', [2, 60.0], 0),
        call('OAR over limit', 'PlanCheckStructure', [2, 40.0], 2),
        call('Avoid over limit', 'PlanCheckStructure', [3, 60.0], 2),
        call('External ignored', 'PlanCheckStructure', [4, 60.0], 0),
        call('Bad structure', 'PlanCheckStructure', [9, 60.0], -2),
        call('Empty structure', 'PlanCheckStructure', [5, 60.0], -4),
        call('PlanClose()', 'PlanClose', [], 0)
    ], _).
