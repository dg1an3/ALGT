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
    ex_call(S0, Proc, Args, R, S1),
    ex_check(Label, R, Expected),
    ex_run(S1, T, S).
ex_run(S0, [do(Proc, Args)|T], S) :-
    ex_call(S0, Proc, Args, _, S1),
    ex_run(S1, T, S).

% A call that fails or throws is reported by name before the test stops.
ex_call(S0, Proc, Args, R, S) :-
    (   catch(call_procedure(S0, Proc, Args, R, S), E,
              ( format("  ~w~w raised ~q~n", [Proc, Args, E]), fail ))
    ->  true
    ;   format("  ~w~w did not run~n", [Proc, Args]),
        fail
    ).

% The module's own directory is searched for INCLUDE files, as the
% Clarion project build does.
% When the module does not load, the stage that failed is reported, and
% for a parse failure each procedure is parsed alone to name the one the
% parser cannot read.
ex_session(RelPath, S) :-
    atom_concat('../../../samples/clarion/', RelPath, Path),
    read_file_to_string(Path, Src, []),
    file_directory_name(Path, Dir),
    Opts = [include_dirs([Dir])],
    (   init_session(Src, S, Opts)
    ->  true
    ;   ex_diagnose(RelPath, Src, Opts),
        fail
    ).

ex_diagnose(RelPath, Src, Opts) :-
    (   \+ parse_clarion(Src, _, Opts)
    ->  format("  ~w does not parse~n", [RelPath]),
        ex_split_procedures(Src, Head, Procs),
        (   \+ parse_clarion(Head, _, Opts)
        ->  format("    the module data or MAP does not parse~n")
        ;   forall(( member(Name-Body, Procs),
                     string_concat(Head, Body, One),
                     \+ parse_clarion(One, _, Opts) ),
                   format("    procedure ~w does not parse~n", [Name]))
        )
    ;   parse_clarion(Src, AST, Opts),
        \+ bridge_ast(AST, _)
    ->  format("  ~w parses but does not bridge~n", [RelPath])
    ;   format("  ~w parses and bridges but its globals or procedures do not load~n", [RelPath])
    ).

% Head is everything before the first procedure; Procs pairs each
% procedure (or routine) label with its text. A procedure starts at a
% line whose first word, in column 1, is followed by PROCEDURE.
ex_split_procedures(Src, Head, Procs) :-
    split_string(Src, "\n", "", Lines),
    ex_after_map(Lines, Pre, Post),
    ex_chunks(Post, none, Pre, HeadLines, Procs0),
    atomic_list_concat(HeadLines, '\n', HeadA),
    atom_string(HeadA, Head0),
    string_concat(Head0, "\n", Head),
    Procs = Procs0.

% Procedures follow the module's MAP ... END; CLASS members before it
% can also start in column 1, so the search starts after the MAP.
ex_after_map(Lines, Pre, Post) :-
    (   append(P1, [M|Rest], Lines),
        normalize_space(string(MU0), M), string_upper(MU0, "MAP"),
        append(P2, [E|Post0], Rest),
        normalize_space(string(EU0), E), string_upper(EU0, "END")
    ->  append(P1, [M|P2], P12), append(P12, [E], Pre), Post = Post0
    ;   Pre = [], Post = Lines
    ).

ex_chunks([], _, Acc, Acc, []).
ex_chunks([L|Ls], Cur, Acc, Head, Procs) :-
    (   ex_proc_start(L, Name)
    ->  ex_take_body(Ls, Body, Rest),
        atomic_list_concat([L|Body], '\n', BodyA),
        atom_string(BodyA, BodyS),
        string_concat(BodyS, "\n", BodyS1),
        Procs = [Name-BodyS1|More],
        Head = Acc,
        ex_chunks(Rest, Cur, Acc, _, More)
    ;   append(Acc, [L], Acc1),
        ex_chunks(Ls, Cur, Acc1, Head, Procs)
    ).

ex_take_body([], [], []).
ex_take_body([L|Ls], Body, Rest) :-
    (   ex_proc_start(L, _)
    ->  Body = [], Rest = [L|Ls]
    ;   Body = [L|B1], ex_take_body(Ls, B1, Rest)
    ).

ex_proc_start(Line, Name) :-
    sub_atom(Line, 0, 1, _, C), char_type(C, csym),
    split_string(Line, " \t", " \t", [Name0|Words]),
    exclude(==(""), Words, [W|_]),
    string_upper(W, WU),
    ( sub_string(WU, 0, _, _, "PROCEDURE") ; WU == "ROUTINE" ; sub_string(WU, 0, _, _, "FUNCTION") ),
    atom_string(Name, Name0).

%------------------------------------------------------------
% dH RT_MODEL plan review (samples/clarion/dh-rtmodel)
% Features: string/real EQUATE, ITEMIZE+PRE, COMPILE, QUEUE+SORT,
% CLASS,TYPE + NEW/DISPOSE + reference, ROUTINE with DATA, CASE OF
% ranges, OROF, LOOP n TIMES, modulo, optional <param> + OMITTED,
% CHOOSE, LOGE, SIN/COS, ASSERT, RECORDS, ULONG, ELSIF, CYCLE, DO,
% DIM(a, b) + MAXIMUM, INRANGE, QUEUE,TYPE, keyed ADD, DECIMAL, binary
% literals.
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
        call('Overlapping pairs', 'PlanComputeOverlap', [], 3),
        call('Overlap target/avoid', 'PlanGetOverlap', [3, 1], 1),
        call('Overlap target/OAR', 'PlanGetOverlap', [1, 2], 0),
        call('Target size', 'PlanGetOverlap', [1, 1], 3),
        call('Overlap bad structure', 'PlanGetOverlap', [1, 9], -2),
        call('Review flags: overlap', 'PlanReviewFlags', [], 8),
        call('No constraints, none fails', 'PlanFirstFailure', [], 0),
        call('Constraint 3: avoid (fails)', 'PlanAddConstraint', [3, 3, 60.0], 1),
        call('Constraint 1: target (met)', 'PlanAddConstraint', [1, 1, 94.0], 2),
        call('First failure is the avoid', 'PlanFirstFailure', [], 3),
        call('Constraint 2: OAR (fails)', 'PlanAddConstraint', [2, 2, 40.0], 3),
        call('First failure is now the OAR', 'PlanFirstFailure', [], 2),
        call('Constraint bad structure', 'PlanAddConstraint', [1, 9, 40.0], -2),
        call('70 Gy in 33 fractions', 'PlanFractionDose', [70.0, 33], 2.12),
        call('No fractions', 'PlanFractionDose', [70.0, 0], 0),
        call('PlanInit for an empty plan', 'PlanInit', [4, 4, 1], 0),
        call('Review flags: empty plan', 'PlanReviewFlags', [], 7),
        call('PlanInit drops constraints', 'PlanFirstFailure', [], 0),
        call('PlanClose()', 'PlanClose', [], 0)
    ], _).

%------------------------------------------------------------
% Medical: DiagnosisStore (samples/clarion/diagnosis-store)
% Features: *FILE parameter, UPPER/LEFT, string slice, NUMERIC,
% DEFORMAT with a picture, VAL, NOT, STRPOS, BYTE,DIM,OVER a STRING,
% '<13,10>', INSTRING step and start, YEAR/MONTH/DAY, :=:.
%------------------------------------------------------------

test_example_diagstore :-
    format("~nExample tests (DiagnosisStore counts and ICD categories):~n"),
    ex_session('diagnosis-store/DiagnosisStore.clw', S0),
    call_procedure(S0, 'DSOpenStore', [], _, S1),
    call_procedure(S1, 'DSCountDiagnoses', [], Before, S2),
    After is Before + 2,
    clarion_day(1960, 6, 15, Born), clarion_day(2025, 6, 14, Eve), clarion_day(2025, 6, 15, Bday),
    clarion_day(1960, 2, 29, Leap), clarion_day(2025, 2, 28, Feb28),
    ex_run(S2, [
        do('DSCreateDiagnosis', [4000, 'C50.9', 'Breast cancer', 'T2', 'N0', 'M0', 'IIA', 0]),
        do('DSCreateDiagnosis', [4000, 'C61', 'Prostate cancer', 'T1', 'N0', 'M0', 'I', 0]),
        call('DSCountDiagnoses() after two adds', 'DSCountDiagnoses', [], After),
        call('DSIcdCategory(C50.9)', 'DSIcdCategory', ['C50.9'], 350),
        call('DSIcdCategory(  c61)', 'DSIcdCategory', ['  c61'], 361),
        call('DSIcdCategory(Z99)', 'DSIcdCategory', ['Z99'], 2699),
        call('DSIcdCategory(9AB)', 'DSIcdCategory', ['9AB'], -1),
        call('DSIcdCategory(CXY)', 'DSIcdCategory', ['CXY'], -1),
        call('DSIcdCheckNumber(C50.9)', 'DSIcdCheckNumber', ['C50.9'], 3),
        call('DSIcdCheckNumber(  c50.9)', 'DSIcdCheckNumber', ['  c50.9'], 3),
        call('DSIcdCheckNumber(C05.9) swapped', 'DSIcdCheckNumber', ['C05.9'], 8),
        call('DSStageDigit(T2a)', 'DSStageDigit', ['T2a'], 2),
        call('DSStageDigit(pn1)', 'DSStageDigit', [pn1], 1),
        call('DSStageDigit(Tis)', 'DSStageDigit', ['Tis'], -1),
        call('DSStageDigit(IIA4)', 'DSStageDigit', ['IIA4'], -1),
        call('DSDescriptionLines() empty', 'DSDescriptionLines', [''], 0),
        call('DSDescriptionLines() one', 'DSDescriptionLines', ['Breast cancer'], 1),
        call('DSDescriptionLines() three', 'DSDescriptionLines', ['Breast cancer\r\nleft\r\nupper outer'], 3),
        call('DSAgeAt day before birthday', 'DSAgeAt', [Born, Eve], 64),
        call('DSAgeAt birthday', 'DSAgeAt', [Born, Bday], 65),
        call('DSAgeAt 29 February', 'DSAgeAt', [Leap, Feb28], 64),
        call('DSAgeAt born later', 'DSAgeAt', [Bday, Born], -1)
    ], S3),
    call_procedure(S3, 'DSCreateDiagnosis', [5000, 'C50.9', 'Breast cancer', 'T2', 'N0', 'M0', 'IIA', 0], Id, S4),
    NewId is Id + 1,
    ex_run(S4, [
        call('DSAmendDiagnosis of a draft', 'DSAmendDiagnosis', [Id], -3),
        call('DSApproveDiagnosis', 'DSApproveDiagnosis', [Id, 'Dr. Smith'], 0),
        call('DSAmendDiagnosis adds a record', 'DSAmendDiagnosis', [Id], NewId),
        call('the amendment is a draft', 'DSAmendDiagnosis', [NewId], -3),
        call('the approved record stays', 'DSApproveDiagnosis', [Id, 'Dr. Jones'], -3),
        call('the draft can be approved', 'DSApproveDiagnosis', [NewId, 'Dr. Jones'], 0),
        call('DSAmendDiagnosis of no record', 'DSAmendDiagnosis', [99999], -1),
        call('DSCloseStore()', 'DSCloseStore', [], 0)
    ], _).

% clarion_day(+Y, +M, +D, -Day): days since 1800-12-28, a Clarion date
clarion_day(Y, M, D, Day) :-
    date_time_stamp(date(Y, M, D, 0, 0, 0, 0, -, -), T),
    date_time_stamp(date(1800, 12, 28, 0, 0, 0, 0, -, -), T0),
    Day is round((T - T0) / 86400).

%------------------------------------------------------------
% RADAR terminal: RadarLib (samples/clarion/radar-term)
% Features: INCLUDE of an equates file, string/REAL/scientific EQUATEs,
% ITEMIZE+PRE, COMPILE, BSHIFT, LOG10, CASE OF ranges + ELSIF, modulo,
% SIN/COS, CHOOSE, ABS, INT, SQRT, *FILE parameter, local LIKE of a
% record, QUEUE+SORT, RECORDS, LOOP BY -1, implicit #, ROUTINE with
% DATA, DATE, YEAR/MONTH/DAY, :=:, DIM(a, b) + MAXIMUM, INRANGE,
% QUEUE,TYPE by reference, keyed ADD.
%------------------------------------------------------------

test_example_radarlib :-
    format("~nExample tests (RADAR RadarLib):~n"),
    ex_session('radar-term/RadarLib.clw', S0),
    ex_run(S0, [
        call('RLOpen()', 'RLOpen', [], 0),
        call('RLGetPictureCount() empty', 'RLGetPictureCount', [], 0),
        call('RLSetParams in range', 'RLSetParams', [11, 4, 17], 0),
        call('RLSetParams tilt too high', 'RLSetParams', [12, 4, 17], -1),
        call('RLSetMode(RxPic)', 'RLSetMode', [3], 0),
        call('RLSetMode(RxGraph) refused', 'RLSetMode', [4], -1),
        call('RLRangeToKm(0)', 'RLRangeToKm', [0], 25),
        call('RLRangeToKm(3)', 'RLRangeToKm', [3], 200),
        call('RLRangeToKm(4)', 'RLRangeToKm', [4], 400),
        call('RLRangeToKm(5)', 'RLRangeToKm', [5], -1),
        call('RLRangeToKm(-1)', 'RLRangeToKm', [-1], -1),
        call('RLReflectivityDbz(1000)', 'RLReflectivityDbz', [1000.0], 30.0),
        call('RLReflectivityDbz(0)', 'RLReflectivityDbz', [0.0], -99),
        call('VIP 17', 'RLVipLevel', [17], 0),
        call('VIP 18', 'RLVipLevel', [18], 1),
        call('VIP 29', 'RLVipLevel', [29], 1),
        call('VIP 30', 'RLVipLevel', [30], 2),
        call('VIP 45', 'RLVipLevel', [45], 3),
        call('VIP 46', 'RLVipLevel', [46], 4),
        call('VIP 56', 'RLVipLevel', [56], 5),
        call('VIP 57', 'RLVipLevel', [57], 6),
        call('VIP 70', 'RLVipLevel', [70], 6),
        call('VIP -5', 'RLVipLevel', [-5], -1),
        call('RingPoint(2,90,1)', 'RLRingPoint', [2, 90, 1], 100),
        call('RingPoint(2,90,2)', 'RLRingPoint', [2, 90, 2], 0),
        call('RingPoint(2,0,2)', 'RLRingPoint', [2, 0, 2], -100),
        call('RingPoint(2,-90,1)', 'RLRingPoint', [2, -90, 1], -100),
        call('RingPoint(1,30,1)', 'RLRingPoint', [1, 30, 1], 25),
        call('RingPoint(3,45,1)', 'RLRingPoint', [3, 45, 1], 141),
        call('RingPoint(3,45,2)', 'RLRingPoint', [3, 45, 2], -141),
        call('RingPoint bad range', 'RLRingPoint', [9, 0, 1], 0),
        call('RingPoint bad axis', 'RLRingPoint', [2, 0, 3], 0),
        call('PointRangeKm(30,40)', 'RLPointRangeKm', [30, 40], 50),
        call('PointRangeKm(1,1)', 'RLPointRangeKm', [1, 1], 1),
        call('RLNewestPicture() none', 'RLNewestPicture', [], 0),
        call('AddPicture 1', 'RLAddPicture', [0, 0, 2026, 3, 12, 14, 30, 3, 2, 10], 1),
        call('AddPicture 2', 'RLAddPicture', [0, 0, 2026, 3, 12, 15, 5, 3, 1, 10], 2),
        call('AddPicture 3', 'RLAddPicture', [0, 0, 2026, 3, 11, 23, 59, 3, 2, 10], 3),
        call('AddPicture 4', 'RLAddPicture', [0, 0, 2026, 3, 12, 15, 5, 3, 3, 10], 4),
        call('RLNewestPicture() tie goes to later', 'RLNewestPicture', [], 4),
        call('RLLatestAtRange(2)', 'RLLatestAtRange', [2], 3),
        call('RLLatestAtRange(1)', 'RLLatestAtRange', [1], 2),
        call('RLLatestAtRange(4) none', 'RLLatestAtRange', [4], 0),
        call('RLGetPictureCount()', 'RLGetPictureCount', [], 4),
        call('RLPictureExpiry month end', 'RLPictureExpiry', [4, 30], 20260411),
        call('RLPictureExpiry year end', 'RLPictureExpiry', [4, 300], 20270106),
        call('RLPictureExpiry none', 'RLPictureExpiry', [99, 30], -1),
        call('RLClearEchoes()', 'RLClearEchoes', [], 0),
        call('RLStormSector() none', 'RLStormSector', [1], 0),
        call('RLSetEcho(3,2,41)', 'RLSetEcho', [3, 2, 41], 0),
        call('RLSetEcho(7,5,57)', 'RLSetEcho', [7, 5, 57], 0),
        call('RLSetEcho(7,1,20)', 'RLSetEcho', [7, 1, 20], 0),
        call('RLSetEcho(2,4,41)', 'RLSetEcho', [2, 4, 41], 0),
        call('RLSetEcho(5,1,17) below VIP 1', 'RLSetEcho', [5, 1, 17], 0),
        call('RLSetEcho bad sector', 'RLSetEcho', [9, 1, 30], -1),
        call('RLSetEcho bad ring', 'RLSetEcho', [1, 6, 30], -1),
        call('RLStormSector(1) strongest', 'RLStormSector', [1], 7),
        call('RLStormSector(2) tie, lower sector', 'RLStormSector', [2], 2),
        call('RLStormSector(3)', 'RLStormSector', [3], 3),
        call('RLStormSector(4) none', 'RLStormSector', [4], 0),
        call('RLClose()', 'RLClose', [], 0),
        call('RLParamOfControl(tilt entry)', 'RLParamOfControl', [2], 1),
        call('RLParamOfControl(range entry)', 'RLParamOfControl', [4], 2),
        call('RLParamOfControl(gain entry)', 'RLParamOfControl', [6], 3),
        call('RLParamOfControl(a prompt)', 'RLParamOfControl', [1], 0),
        call('RLTitleForm(7)', 'RLTitleForm', [7], 11),
        call('RLLockTrack(1,2)', 'RLLockTrack', [1, 2], 111044),
        call('RLLockTrack(0,3)', 'RLLockTrack', [0, 3], 99),
        call('RLScanRecord(7)', 'RLScanRecord', [7], 73421),
        call('RLEchoColumn(2,45)', 'RLEchoColumn', [2, 45], 4508)
    ], _).

%------------------------------------------------------------
% Treatment offset: OffsetLib (samples/clarion/treatment-offset)
% Features: local WINDOW field equates, WINDOW parameter.
%------------------------------------------------------------

test_example_offsetlib :-
    format("~nExample tests (medical OffsetLib):~n"),
    ex_session('treatment-offset/OffsetLib.clw', S0),
    ex_run(S0, [
        call('OLFieldOfControl(AP entry)', 'OLFieldOfControl', [2], 1),
        call('OLFieldOfControl(SI entry)', 'OLFieldOfControl', [4], 3),
        call('OLFieldOfControl(LR entry)', 'OLFieldOfControl', [6], 5),
        call('OLFieldOfControl(a prompt)', 'OLFieldOfControl', [1], 0),
        call('OLTitleForm(12)', 'OLTitleForm', [12], 11),
        call('OLLockShift(1,2)', 'OLLockShift', [1, 2], 111044),
        call('OLLockShift(0,3)', 'OLLockShift', [0, 3], 99),
        call('OLShiftRecord(3)', 'OLShiftRecord', [3], 33421),
        call('OLShiftColumns(1,55)', 'OLShiftColumns', [1, 55], 1055020),
        call('OLShiftColumns(2,35)', 'OLShiftColumns', [2, 35], 1020035)
    ], _).

%------------------------------------------------------------
% RADAR modem: ModemLib (samples/clarion/radar-modem)
% Features: string EQUATE, DIM(EQUATE), STRING('...') initial value,
% CLASS,TYPE used by reference with NEW/DISPOSE, LOOP WHILE on a method
% result, NOT, ASSERT, hex literal, BAND/BOR/BXOR/BSHIFT, LOOP n TIMES,
% ULONG, CYCLE, SUB/VAL/LEN, UPPER/LEFT, optional <param> + OMITTED,
% *= and /=, STRPOS, '<13,10>', binary literals, SHORT,DIM,OVER a
% STRING, INRANGE, MAXIMUM, DECIMAL.
%------------------------------------------------------------

test_example_modemlib :-
    format("~nExample tests (RADAR ModemLib):~n"),
    ex_session('radar-modem/ModemLib.clw', S0),
    ex_run(S0, [
        call('MLInit()', 'MLInit', [], 0),
        call('MLParity(65)', 'MLParity', [65], 65),
        call('MLParity(67)', 'MLParity', [67], 195),
        call('MLParity(255)', 'MLParity', [255], 255),
        call('MLParity(0)', 'MLParity', [0], 0),
        call('MLChecksum(E250 PIC 0412)', 'MLChecksum', ['E250 PIC 0412'], 17680),
        call('MLChecksum(ABC)', 'MLChecksum', ['ABC'], 451),
        call('MLChecksum(A B)', 'MLChecksum', ['A B'], 192),
        call('MLIsDialCommand(  atdt5551234)', 'MLIsDialCommand', ['  atdt5551234'], 1),
        call('MLIsDialCommand(ATH)', 'MLIsDialCommand', ['ATH'], 0),
        call('MLTransferMs idle', 'MLTransferMs', [1000], -1),
        call('MLSetResponse(5)', 'MLSetResponse', [5], 0),
        call('MLCall connects 1200', 'MLCall', [0, 0], 5),
        call('MLTransferMs at 1200', 'MLTransferMs', [1000], 8333),
        call('MLTransferMsAt 2400', 'MLTransferMsAt', [1000, 2400], 4166),
        call('MLTransferMsAt bad baud', 'MLTransferMsAt', [1000, 0], -1),
        call('MLInit() again', 'MLInit', [], 0),
        call('MLSetResponse(BUSY)', 'MLSetResponse', [7], 0),
        call('MLDialWithRetry(3) busy', 'MLDialWithRetry', [3], -3),
        call('redial 3 was busy', 'MLGetRedialResult', [3], 7),
        call('redial 4 not made', 'MLGetRedialResult', [4], 0),
        call('MLSetResponse(CONNECT 2400)', 'MLSetResponse', [10], 0),
        call('MLDialWithRetry(5) answers', 'MLDialWithRetry', [5], 1),
        call('connected after dial', 'MLGetState', [], 1),
        call('MLSetResponse(NO CARRIER)', 'MLSetResponse', [3], 0),
        call('MLDialWithRetry(20) capped at 9', 'MLDialWithRetry', [20], -9),
        call('MLDialWithRetry(0)', 'MLDialWithRetry', [0], 0),
        call('MLGetRedialResult(10)', 'MLGetRedialResult', [10], -1),
        call('MLResponseBaud(CONNECT 2400)', 'MLResponseBaud', ['\r\nCONNECT 2400\r\n'], 2400),
        call('MLResponseBaud(connect 1200)', 'MLResponseBaud', ['connect 1200'], 1200),
        call('MLResponseBaud(CONNECT)', 'MLResponseBaud', ['\r\nCONNECT\r\n'], 300),
        call('MLResponseBaud(NO CARRIER)', 'MLResponseBaud', ['\r\nNO CARRIER\r\n'], 0),
        call('MLLineState(B0h) carrier', 'MLLineState', [0xB0], 2),
        call('MLLineState(30h) ready', 'MLLineState', [0x30], 1),
        call('MLLineState(90h) no DSR', 'MLLineState', [0x90], 0),
        call('MLHeaderWord(E250, 1)', 'MLHeaderWord', ['E250', 1], 0x3245),
        call('MLHeaderWord(E250, 2)', 'MLHeaderWord', ['E250', 2], 0x3035),
        call('MLHeaderWord(E250, 8) blanks', 'MLHeaderWord', ['E250', 8], 0x2020),
        call('MLHeaderWord(E250, 9) none', 'MLHeaderWord', ['E250', 9], -1),
        call('MLCallCents(100)', 'MLCallCents', [100], 62),
        call('MLCallCents(3600)', 'MLCallCents', [3600], 2220),
        call('MLCallCents(0)', 'MLCallCents', [0], 0)
    ], _).
