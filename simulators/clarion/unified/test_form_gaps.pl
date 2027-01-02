%============================================================
% test_form_gaps.pl - Structure, array and built-in constructs that a
% large legacy form uses, which parsed but did not run, or did not parse.
%
% Included by test_unified.pl. Same case format as test_fidelity.pl:
% gap(Label, Globals, Map, Locals, Code, Procs, Expected).
% Expected values are Claude's understanding of Clarion; byte layouts
% (little-endian integers, packed decimals) are not checked against the
% compiler.
%============================================================

test_form_gaps :-
    format("~nForm gap tests:~n"),
    forall(gap(Label, G0, Map, Loc, Code, Procs, Exp),
           ( ( G0 = files(Extra) -> fid_files(F), string_concat(F, Extra, G) ; G = G0 ),
             run_fid(fid(Label, G, Map, Loc, Code, Procs, Exp)) )),
    fid_source("F FILE,DRIVER('MEMORY'),PRE(FF)\nRecord RECORD\nA LONG,NAME('ColA')\nG GROUP\nB STRING(4),NAME('ColB')\n  END\nC SHORT\n  END\n  END\n", "", "", "  RETURN(0)\n", "", Src),
    parse_clarion(Src, AST),
    ( sub_term(file('F', _, Attrs, _), AST), memberchk(columns(Cols), Attrs) -> true ; Cols = none ),
    check('FILE fields with NAME() are its columns', Cols, ['A'-'ColA', 'B'-'ColB']).

% Results of the Clarion 11.1 compiler (strpos(String, Pattern, NoCase, Position)); the
% same code agreed with it on 10,000 random patterns on 2026-12-16.
test_strpos :-
    format("~nSTRPOS as compiled Clarion gives it:~n"),
    forall(strpos(S, P, N, Pos),
           ( simulator_builtins:builtin_call('STRPOS', [string(S), string(P), number(N)], none, _, Got),
             format(string(Label), "STRPOS(~q, ~q, ~w)", [S, P, N]),
             check(Label, Got, Pos) )).

strpos("abc123", "[0-9]+", 0, 4).
strpos("bid daily", "DAILY", 0, 0).
strpos("bid daily", "DAILY", 1, 5).
strpos("aXb", "[^a-z]", 0, 2).
strpos("aXb", "[^a-z]", 1, 0).
strpos("abc", "", 0, 1).               % an empty pattern matches at 1
strpos("", "a", 0, 0).
strpos("abc  ", "c$", 0, 3).           % trailing blanks are ignored in both
strpos("abc", "abc  ", 0, 1).
strpos("foobar", "{foo|bar}bar", 0, 1).    % { } groups, ( ) are characters
strpos("foobar", "(foo|bar)bar", 0, 0).
strpos("foo(x)", "(x)", 0, 4).
strpos("xaab", "a{2}", 0, 0).
strpos("a1", "\\d", 0, 0).             % \d is the character d
strpos("ad", "\\d", 0, 2).
strpos("a.b", "\\.", 0, 2).
strpos("a]b", "[]]", 0, 2).            % a class holds its characters as written
strpos("a\\", "[\\]", 0, 2).
strpos("a\r\nb", "a.*b", 0, 1).        % . matches a line break, ^ only the start
strpos("a\r\nb", "^b", 0, 0).
strpos("a*b", "*b", 0, 0).             % malformed: nothing to repeat, repeated twice,
strpos("aab", "a+?b", 0, 0).           % repeat of what can be empty, open class or group
strpos("ab", "{a*}*b", 0, 0).
strpos("ab", "[b", 0, 0).
strpos("ab", "{b", 0, 0).
strpos("ab", "^?b", 0, 2).

gap_window("W WINDOW('w'),AT(0,0,10,10)\n BUTTON('a'),AT(0,0,1,1),USE(?A)\n BUTTON('b'),AT(0,0,1,1),USE(?B)\n BUTTON('l'),AT(0,0,1,1),USE(?L:Item:Edit)\n END\n").

gap_slots("Plan FILE,DRIVER('TOPSPEED'),PRE(PLN),CREATE\nKeyID KEY(PLN:ID),PRIMARY\nRecord RECORD\nID LONG\nBin STRING(24)\nSlot GROUP,DIM(4),OVER(Bin)\nAmt PDECIMAL(7,2)\nKind SHORT\n END\nTail SHORT\n END\n END\n").

% --- A :=: B copies the fields with matching names ---
gap(':=: group to group by name',
    "A GROUP,PRE(A)\nX LONG\nY LONG\n END\nB GROUP,PRE(B)\nY LONG\nZ LONG\n END\n", "", "",
    "  A:X = 1\n  B:Y = 5\n  B:Z = 6\n  A :=: B\n  RETURN(A:X * 100 + A:Y)\n", "", 105).
gap(':=: record to group by name',
    files("C GROUP,PRE(C)\nID LONG\nOther LONG\n END\n"), "", "",
    "  ITM:ID = 3\n  C:Other = 4\n  C :=: ITM:Record\n  RETURN(C:ID * 10 + C:Other)\n", "", 34).
gap(':=: PRE:Record to PRE:Record',
    files("SQ QUEUE,PRE(SQ)\nID LONG\nN SHORT\n END\n"), "", "",
    "  ITM:ID = 9\n  SQ:N = 2\n  SQ:Record :=: ITM:Record\n  RETURN(SQ:ID * 10 + SQ:N)\n", "", 92).

% --- LIKE(PRE:Group) and LIKE(PRE:Field) as QUEUE and GROUP fields ---
gap_acct_dt("Acct FILE,DRIVER('TOPSPEED'),PRE(ACC),CREATE\nRecord RECORD\nID LONG\nOpen_DtTm GROUP\nOpen_Date DATE\nOpen_Time TIME\n END\nAmt PDECIMAL(7,2)\n END\n END\n").
gap('QUEUE field LIKE(PRE:Group) has the group''s fields',
    G, "", "",
    "  RQ:When.Open_Date = 80000\n  RQ:When.Open_Time = 4500\n  ADD(RQ)\n  CLEAR(RQ)\n  GET(RQ, 1)\n  RETURN(RQ:When.Open_Date + RQ:When.Open_Time)\n", "", 84500) :-
    gap_acct_dt(F), string_concat(F, "RQ QUEUE,PRE(RQ)\nID LIKE(ACC:ID)\nWhen LIKE(ACC:Open_DtTm)\n END\n", G).
gap('GROUP field LIKE(PRE:Field) takes the field''s type',
    G, "", "",
    "  R:Amt = 2.345\n  R:N = 7.9\n  RETURN(R:Amt * 100 + R:N)\n", "", 242) :-
    gap_acct_dt(F), string_concat(F, "R GROUP,PRE(R)\nAmt LIKE(ACC:Amt)\nN LIKE(ACC:ID)\n END\n", G).

gap('QUEUE field Name GROUP(Type). has the type''s fields',
    "GT GROUP,TYPE\nA LONG\nB LONG\n END\nQ QUEUE,PRE(Q)\nH LONG\nG GROUP(GT).\nT LONG\n END\n", "", "",
    "  Q:H = 1\n  Q:G.B = 5\n  Q:T = 7\n  ADD(Q)\n  CLEAR(Q)\n  GET(Q, 1)\n  RETURN(Q:H * 100 + Q:G.B * 10 + Q:T)\n", "", 157).

% --- QUEUE(Type), GROUP(Type) and a label typed by a QUEUE/GROUP type ---
gap('QUEUE(Type) has the type''s fields',
    "T GROUP,TYPE\nX LONG\n END\nQ QUEUE(T),PRE(Q)\n END\n", "", "",
    "  Q:X = 4\n  ADD(Q)\n  Q:X = 0\n  GET(Q, 1)\n  RETURN(Q:X)\n", "", 4).
gap('GROUP(Type) has the type''s fields',
    "T GROUP,TYPE\nX LONG\nY LONG\n END\nG GROUP(T),PRE(G)\n END\n", "", "",
    "  G:Y = 3\n  RETURN(G:Y)\n", "", 3).
gap('label typed by a QUEUE type is a queue',
    "QT QUEUE,TYPE\nSeq SHORT\n END\nWQ QT\n", "", "",
    "  WQ:Seq = 2\n  ADD(WQ)\n  RETURN(RECORDS(WQ) * 10 + WQ:Seq)\n", "", 12).

% --- A QUEUE field LIKE(PRE:Record) is a group of the record's fields ---
gap('QUEUE field LIKE(Record) opens into fields',
    files("SQ QUEUE,PRE(SQ)\nRecord LIKE(ITM:Record)\nN SHORT\n END\n"), "", "",
    "  SQ:ID = 9\n  SQ:N = 1\n  ADD(SQ)\n  CLEAR(SQ)\n  GET(SQ, 1)\n  RETURN(SQ:ID * 10 + SQ:N)\n", "", 91).
gap('QUEUE field LIKE(Record) :=: the record',
    files("SQ QUEUE,PRE(SQ)\nRecord LIKE(ITM:Record)\nN SHORT\n END\n"), "", "",
    "  ITM:ID = 7\n  SQ:Record :=: ITM:Record\n  RETURN(SQ:ID)\n", "", 7).

% --- A global named with a file's prefix ---
gap('global named PRE:Field:Suffix beside the file',
    files("ITM:Nm:Entry LONG\n"), "", "",
    "  ITM:Nm:Entry = 5\n  ITM:ID = 2\n  RETURN(ITM:Nm:Entry * 10 + ITM:ID)\n", "", 52).
gap('global LIKE(PRE:Field) named with the prefix',
    files("ITM:ID:Entry LIKE(ITM:ID)\n"), "", "",
    "  ITM:ID:Entry = 6\n  RETURN(ITM:ID:Entry)\n", "", 6).

% --- Built-ins and statements ---
gap('ADD(Queue, Key) inserts in key order',
    "Q QUEUE,PRE(Q)\nK LONG\n END\n", "", "",
    "  Q:K = 3\n  ADD(Q, Q:K)\n  Q:K = 1\n  ADD(Q, Q:K)\n  Q:K = 2\n  ADD(Q, Q:K)\n  GET(Q, 1)\n  A# = Q:K\n  GET(Q, 3)\n  RETURN(A# * 10 + Q:K)\n", "", 13).
gap('ADD(Queue, -Key, Key) inserts in descending order, then ascending at a tie',
    "Q QUEUE,PRE(Q)\nK LONG\nN LONG\n END\n", "", "",
    "  Q:K = 1\n  Q:N = 4\n  ADD(Q, -Q:K, Q:N)\n  Q:K = 3\n  Q:N = 2\n  ADD(Q, -Q:K, Q:N)\n  Q:N = 1\n  ADD(Q, -Q:K, Q:N)\n  GET(Q, 1)\n  A# = Q:K * 10 + Q:N\n  GET(Q, 3)\n  RETURN(A# * 100 + Q:K * 10 + Q:N)\n", "", 3114).
gap('MAXIMUM(array, 1)',
    "A LONG,DIM(7)\n", "", "", "  RETURN(MAXIMUM(A, 1))\n", "", 7).
gap('DIM(a,b) array, A[i,j] and MAXIMUM per dimension',
    "A LONG,DIM(2,3)\n", "", "",
    "  A[2,3] = 5\n  A[1,3] = 1\n  RETURN(A[2,3] + A[1,3] * 1000 + MAXIMUM(A, 1) * 10 + MAXIMUM(A, 2) * 100)\n", "", 1325).
gap('DIM(SIZE(field)) is a constant',
    "S STRING(12)\n", "", "B BYTE,DIM(SIZE(S)),OVER(S)\n", "  RETURN(MAXIMUM(B, 1))\n", "", 12).
gap('DIM(SIZE(PRE:Field)) of a record field is a constant',
    G, "", "B BYTE,DIM(SIZE(PLN:Bin)),OVER(PLN:Bin)\n", "  RETURN(MAXIMUM(B, 1))\n", "", 24) :- gap_slots(G).
gap('SELECT(?) and DISPLAY(first, last) run',
    G, "", "", "  SELECT(?)\n  DISPLAY(?A, ?B)\n  RETURN(1)\n", "", 1) :- gap_window(G).
gap('SELECT(?Ctl:With:Colons, n) sets CHOICE',
    G, "", "", "  SELECT(?L:Item:Edit, 3)\n  RETURN(CHOICE(?L:Item:Edit))\n", "", 3) :- gap_window(G).

gap('BSTRING local is a variable-length string',
    "", "", "N bstring\n", "  N = 'Proc'\n  N = CLIP(N) & 'Name'\n  RETURN(LEN(N))\n", "", 8).

gap('STRPOS: the third argument only ignores case, MATCH: values are not modes',
    "", "", "S STRING(30)\n",
    "  S = 'bid daily x2/day'\n  RETURN(STRPOS(S, 'DAILY', Match:Wild) * 10000 + STRPOS(S, '[1-9]/Day', TRUE) * 100 + STRPOS(S, 'd*', Match:Simple) + STRPOS(S, 'DAILY', Match:Simple) + STRPOS(S, 'zz'))\n",
    "", 51201).
gap('MAP prototype with PROC attribute, result ignored',
    "", "    Bump(LONG N), LONG, PROC\n", "C LONG\n", "  Bump(2)\n  C = Bump(3)\n  RETURN(C)\n", "Bump PROCEDURE(LONG N)\n  CODE\n  RETURN(N * 10)\n", 30).
gap('DIM(EQUATE) on QUEUE fields, LIKE of an array field',
    "N EQUATE(3)\nQ QUEUE,PRE(Q)\nA SHORT,  DIM(N)\nB LIKE(Q:A),DIM(N)\nC LONG\n END\n", "", "",
    "  Q:C = 4\n  Q:A[3] = 5\n  Q:B[2] = 6\n  RETURN(Q:C + Q:A[3] * 10 + Q:B[2] * 100 + SIZE(Q) * 1000)\n", "", 16654).
gap('global with STATIC, THREAD attributes',
    "M:N LONG,STATIC,THREAD\nT SHORT(5),THREAD\n", "", "", "  M:N = 3\n  RETURN(M:N * 10 + T)\n", "", 35).
gap('SETCURSOR does nothing',
    "", "", "", "  SETCURSOR(CURSOR:Wait)\n  SETCURSOR()\n  RETURN(1)\n", "", 1).
gap('keyed ADD and SORT on a queue whose PRE has a colon',
    "Q QUEUE,PRE(M:Q)\nID LONG\nV LONG\n END\n", "", "",
    "  M:Q:ID = 5\n  M:Q:V = 1\n  ADD(Q, M:Q:ID)\n  M:Q:ID = 2\n  M:Q:V = 2\n  ADD(Q, M:Q:ID)\n  SORT(Q, -M:Q:ID)\n  GET(Q, 1)\n  RETURN(M:Q:ID * 10 + M:Q:V)\n", "", 51).
gap('<n> escapes and {n} repeats in string literals and EQUATEs',
    "LF EQUATE('<10>')\nS STRING('a<13,10>b')\n", "", "",
    "  RETURN(VAL(LF) * 100000 + LEN(S) * 10000 + VAL(S[2]) * 100 + LEN('x{3}<<<0FFh>') + VAL('<0FFh>') - 255 + INSTRING('{{', '{{a', 1))\n", "", 1041306).
gap('a FILE field''s NAME() is kept as its column',
    "F FILE,DRIVER('MEMORY'),PRE(FF)\nRecord RECORD\nA LONG,NAME('ColA')\nB STRING(4)\nBin STRING(8),NAME('Raw')\nG GROUP,DIM(2),OVER(Bin)\nX LONG\n  END\n  END\n  END\n", "", "",
    "  FF:Bin = '<1,0,0,0,2,0,0,0>'\n  RETURN(FF:G[2].X * 10 + FF:A)\n", "", 20).
gap('SETTODAY and SETCLOCK set what TODAY and CLOCK return, also after the procedure that set them returns',
    "", "    SetIt()\n", "D LONG\n",
    "  D = TODAY() + CLOCK()\n  SetIt()\n  RETURN((TODAY() - 90000) * 1000000 + CLOCK() + D - 80000)\n",
    "SetIt PROCEDURE()\n  CODE\n  SETTODAY(90002)\n  SETCLOCK(360001)\n", 2360001).
gap('an omittable by-reference parameter of a QUEUE type, including a type name with a colon',
    "RQ:Type QUEUE,TYPE\nN LONG\n  END\nQ RQ:Type\n", "    Cnt(<*RQ:Type P:Q>),LONG\n", "",
    "  Q.N = 4\n  ADD(Q)\n  ADD(Q)\n  RETURN(Cnt(Q) * 10 + Cnt())\n",
    "Cnt PROCEDURE(<*RQ:Type P:Q>)\n  CODE\n  IF OMITTED(P:Q) THEN RETURN(7).\n  RETURN(RECORDS(P:Q))\n", 27).
gap('an EQUATE label ending in $ or in colons',
    "RPT:SUM$ EQUATE(12030)\nNEXT_BIT::: EQUATE(8)\nRPT:OTHER EQUATE(5)\n", "", "S STRING(5)\nI LONG(2)\nJ LONG(3)\n",
    "  S = 'abcde'\n  RETURN(RPT:OTHER + RPT:SUM$ + NEXT_BIT::: * 100000 + CHOOSE(S[I : J] = 'bc', 1000000, 0))\n", "", 1812035).
gap('a type EQUATE (UNSIGNED, SIGNED, LONG) types globals, locals and GROUP fields',
    "HANDLE EQUATE(UNSIGNED)\nINT EQUATE(SIGNED)\nWORD EQUATE(SHORT)\nG GROUP\nH HANDLE\nI INT\nW WORD\n  END\nX WORD\n", "", "L WORD\n",
    "  G.H = 7\n  G.I = -3\n  G.W = 70000\n  X = 70001\n  L = 70002\n  RETURN(G.H * 1000 + G.I * 100 + (G.W - 4464) + (X - 4465) + (L - 4466) + SIZE(G))\n", "", 6710).
gap('binary and octal literals',
    "B1 EQUATE(00000101b)\n", "", "", "  RETURN(B1 * 100 + 17o + 11B * 1000)\n", "", 3515).
gap('QUEUE(Type) and GROUP(Type) with a colon in the type name',
    "Q:T QUEUE,TYPE\nN LONG\n  END\nG:T GROUP,TYPE\nA LONG\n  END\n", "", "Q QUEUE(Q:T)\nM LONG\n  END\nG GROUP(G:T).\n",
    "  Q.N = 4\n  Q.M = 5\n  ADD(Q)\n  G.A = 6\n  RETURN(Q.N * 100 + Q.M * 10 + G.A)\n", "", 456).
gap('YEAR, MONTH and DAY of a date',
    "", "", "D LONG\n", "  D = DATE(1, 20, 2009)\n  RETURN(YEAR(D) * 10000 + MONTH(D) * 100 + DAY(D) + YEAR(0))\n", "", 20090120).
gap('an array field in a prefixed QUEUE starts at zero and is kept by ADD and GET',
    "", "", "Q QUEUE,PRE(QQ)\nDay LONG\nMarks SHORT,DIM(4)\nAmt REAL,DIM(2)\n  END\n",
    "  QQ:Day = 1\n  QQ:Marks[4] = 9\n  QQ:Amt[2] = 2.5\n  ADD(Q)\n  CLEAR(Q)\n  R# = QQ:Marks[4] + QQ:Marks[1]\n  GET(Q, 1)\n  RETURN(R# * 1000 + QQ:Marks[4] * 100 + QQ:Marks[3] * 10 + QQ:Amt[2] * 2 + SIZE(QQ:Marks) * 10000)\n", "", 80905).
gap('an array field in a GROUP: dotted access, string elements, record copy',
    "", "", "G GROUP\nN LONG,DIM(3)\nS STRING(2),DIM(2)\n  END\nH LIKE(G)\n",
    "  G.N[2] = 7\n  G.S[2] = 'ab'\n  H = G\n  RETURN(H.N[2] * 10 + H.N[1] + CHOOSE(G.S[1] = '' AND H.S[2] = 'ab', 1000, 0) + SIZE(G) * 100000)\n", "", 1601070).
gap('an array field OVER a sibling STRING in a FILE record',
    "F FILE,DRIVER('MEMORY'),PRE(F)\nRec RECORD\nRaw STRING(4)\nB BYTE,DIM(4),OVER(Raw)\n  END\n  END\n", "", "",
    "  F:Raw = 'AB'\n  F:B[4] = 67\n  RETURN(F:B[1] * 1000 + F:B[2] + CHOOSE(F:Raw = 'AB C', 1000000, 0))\n", "", 1065066).
gap('a LIKE(PRE:Field),DIM(n) field in a QUEUE',
    "F FILE,DRIVER('MEMORY'),PRE(FF)\nRec RECORD\nDose REAL\n  END\n  END\n", "", "Q QUEUE,PRE(QQ)\nPer LIKE(FF:Dose),DIM(3)\n  END\n",
    "  QQ:Per[3] = 1.5\n  ADD(Q)\n  CLEAR(Q)\n  GET(Q, 1)\n  RETURN(QQ:Per[3] * 2 + QQ:Per[1] + SIZE(QQ:Per))\n", "", 27).
gap('CHR(n), VAL(c) and & in an EQUATE',
    "LF EQUATE(CHR(10))\nA_CODE EQUATE(VAL('A'))\nSP EQUATE(' ')\nIND EQUATE(SP & SP & 'x')\n", "", "", "  RETURN(VAL(LF) * 100 + A_CODE + LEN(IND) * 10000)\n", "", 31065).
gap('one-line GROUPs with ; and unlabelled fields, SIZE(PRE:Record)',
    "F FILE,DRIVER('MEMORY'),PRE(REC)\nRecord RECORD\nA LONG\nB STRING(6)\n  END\n  END\n", "",
    "O:REC GROUP;STRING(SIZE(REC:Record)).\nO:B GROUP;BYTE,DIM(SIZE(REC:RECORD)).\nG GROUP\nN LONG\n  STRING(3)\n  END\n",
    "  R# = SIZE(O:REC) * 1000 + SIZE(O:B) * 100 + SIZE(G)\n  REC:A = 1\n  REC:B = 'xy'\n  O:REC = REC:Record\n  REC:B = 'z'\n  REC:Record = O:REC\n  RETURN(R# + CHOOSE(REC:B = 'xy', 10000000, 0))\n", "", 10011007).
gap('a GROUP parameter P:Ids without PRE is reached as Ids:Field',
    "IdsT GROUP,TYPE\nA LONG\nB LONG\n  END\n", "  S(IdsT P:Ids),LONG\n", "G GROUP(IdsT).\n",
    "  G.A = 4\n  G.B = 5\n  RETURN(S(G))\n",
    "S PROCEDURE(IdsT P:Ids)\n  CODE\n  Ids:B = Ids:B + 1\n  RETURN(Ids:A * 10 + Ids:B)\n", 46).
gap('SELECT and CHOICE find a list control by name ignoring case',
    "", "", "",
    "  SELECT(?List:Item:Edit, 3)\n  R# = CHOICE(?LIST:ITEM:EDIT)\n  SELECT(?list:item:edit, 2)\n  RETURN(R# * 10 + CHOICE(?List:Item:Edit))\n", "", 32).
gap('XOR',
    "", "", "", "  RETURN((1 XOR 0) * 1000 + (1 xor 1) * 100 + (0 XOR 0) * 10 + (2 = 2 XOR 3 = 4))\n", "", 1001).
gap('INRANGE(value, low, high)',
    "", "", "", "  RETURN(INRANGE(3, 1, 5) * 100 + INRANGE(7, 1, 5) * 10 + INRANGE(5, 5, 5))\n", "", 101).
gap('INSTRING(sub, string, step, start)',
    "", "", "", "  RETURN(INSTRING('@', 'a@b@c', 1, 1) * 10 + INSTRING('@', 'a@b@c', 1, 3))\n", "", 24).

% --- A typed group laid OVER a *GROUP parameter is the caller's group ---
gap('LIKE(Type),PRE(P),OVER(*GROUP param) reads and writes the caller''s group',
    "T GROUP,TYPE\nX LONG\nY LONG\n END\nG LIKE(T),PRE(G)\n", "  Bump(*GROUP pg)\n  Inner(*GROUP q)\n", "",
    "  G:X = 4\n  Bump(G)\n  RETURN(G:Y)\n",
    "Bump PROCEDURE(*GROUP pg)\nL:G LIKE(T),PRE(L),OVER(pg)\n  CODE\n  L:Y = L:X + 1\n  Inner(L:G)\nInner PROCEDURE(*GROUP q)\nM:G LIKE(T),PRE(M),OVER(q)\n  CODE\n  M:Y = M:Y * 10\n", 50).

% --- A queue buffer and a group of the same type assign to each other ---
gap('group = queue buffer and back',
    "T GROUP,TYPE\nX LONG\nY LONG\n END\nQ QUEUE(T),PRE(Q)\n END\nG GROUP(T),PRE(G)\n END\n", "", "",
    "  Q:X = 1\n  Q:Y = 2\n  G = Q\n  Q:X = 0\n  Q = G\n  RETURN(G:Y * 10 + Q:X)\n", "", 21).

% --- PDECIMAL keeps its scale; equal values have equal record images ---
gap('PDECIMAL(7,2) rounds to 2 places',
    "D PDECIMAL(7,2)\n", "", "", "  D = 1 / 3\n  RETURN(D * 100)\n", "", 33).
gap('PDECIMAL 1800 and 3600/2.0 give the same record image',
    "Acct FILE,DRIVER('TOPSPEED'),PRE(ACC),CREATE\nRecord RECORD\nD PDECIMAL(7,2)\nN SHORT\n END\n END\nS STRING(40)\n", "", "",
    "  ACC:D = 1800\n  S = ACC:Record\n  ACC:D = 3600 / 2.0\n  IF S = ACC:Record THEN RETURN(1).\n  RETURN(0)\n", "", 1).

gap('Division is decimal: 1000 / 3 into PDECIMAL(7,2)',
    "D PDECIMAL(7,2)\nT LONG\n", "", "", "  T = 1000\n  D = T / 3\n  RETURN(D * 100)\n", "", 33333).
gap('Division into a LONG truncates',
    "L LONG\n", "", "", "  L = 7 / 2\n  RETURN(L)\n", "", 3).

% --- A DIM'd GROUP OVER a STRING in a record: fields live in the string's bytes ---
gap('DIM''d GROUP OVER string: element fields',
    G, "", "", "  PLN:Slot[2].Amt = 180\n  PLN:Slot[3].Kind = 2\n  RETURN(PLN:Slot[2].Amt + PLN:Slot[3].Kind)\n", "", 182) :- gap_slots(G).
gap('DIM''d GROUP OVER string: BYTE array over the same string sees the bytes',
    G, "", "B BYTE,DIM(24),OVER(PLN:Bin)\n", "  PLN:Slot[2].Kind = 7\n  RETURN(B[11])\n", "", 7) :- gap_slots(G).
gap('DIM''d GROUP OVER string: zeroing the bytes clears the element',
    G, "", "B BYTE,DIM(24),OVER(PLN:Bin)\nI LONG\n",
    "  PLN:Slot[2].Kind = 7\n  PLN:Slot[2].Amt = 200\n  LOOP I = 7 TO 12\n    B[I] = 0\n  END\n  RETURN(PLN:Slot[2].Kind + PLN:Slot[2].Amt)\n", "", 0) :- gap_slots(G).
gap('DIM''d GROUP OVER string: MAXIMUM and SIZE',
    G, "", "", "  RETURN(MAXIMUM(PLN:Slot, 1) * 1000 + SIZE(PLN:Slot[1]) * 100 + SIZE(PLN:Bin))\n", "", 4624) :- gap_slots(G).
gap('DIM''d GROUP OVER string: CLEAR(element)',
    G, "", "", "  PLN:Slot[2].Amt = 180\n  PLN:Slot[3].Amt = 90\n  CLEAR(PLN:Slot[2])\n  RETURN(PLN:Slot[2].Amt + PLN:Slot[3].Amt)\n", "", 90) :- gap_slots(G).
gap('DIM''d GROUP OVER string: fields after the overlay keep their place',
    G, "", "", "  PLN:Tail = 5\n  PLN:Slot[4].Kind = 3\n  RETURN(PLN:Tail * 10 + PLN:Slot[4].Kind)\n", "", 53) :- gap_slots(G).
gap('DIM''d GROUP OVER string: the record copies with its bytes',
    G, "", "",
    "  PLN:Slot[2].Amt = 180\n  SQ:Record :=: PLN:Record\n  ADD(SQ)\n  CLEAR(PLN:Record)\n  GET(SQ, 1)\n  PLN:Record :=: SQ:Record\n  RETURN(PLN:Slot[2].Amt)\n", "", 180) :-
    gap_slots(S), string_concat(S, "SQ QUEUE,PRE(SQ)\nRecord LIKE(PLN:Record)\n END\n", G).

% --- Round trips through the bytes of other field types ---
gap_mixed("Log FILE,DRIVER('TOPSPEED'),PRE(LG),CREATE\nRecord RECORD\nBin STRING(44)\nE GROUP,DIM(2),OVER(Bin)\nR REAL\nS SREAL\nTx STRING(3)\nD DECIMAL(5,1)\nL LONG\n END\n END\n END\n").
gap('Overlay: LIKE(PRE:Record),PRE(P) has the overlays as P:Name',
    G, "", "CP:Record LIKE(PLN:Record),PRE(CP)\n",
    "  PLN:Slot[3].Amt = 45.5\n  PLN:Slot[3].Kind = 0\n  CP:Record = PLN:Record\n  CP:Slot[3].Kind = 2\n  RETURN(CP:Slot[3].Amt * 10 + CP:Slot[3].Kind + PLN:Slot[3].Kind)\n", "", 457) :- gap_slots(G).
gap('Overlay: negative PDECIMAL round trip',
    G, "", "", "  PLN:Slot[1].Amt = -12.5\n  RETURN(PLN:Slot[1].Amt * 10)\n", "", -125) :- gap_slots(G).
gap('Overlay larger than its STRING is an error',
    "Big FILE,DRIVER('TOPSPEED'),PRE(BG),CREATE\nRecord RECORD\nBin STRING(5)\nE GROUP,DIM(2),OVER(Bin)\nL LONG\n END\n END\n END\n", "", "",
    "  RETURN(0)\n", "", error(overlay_too_big('BG:E', 8, 5))).
gap('Overlay: REAL, SREAL, STRING, DECIMAL and LONG fields',
    G, "", "",
    "  LG:E[2].R = 2.5\n  LG:E[2].S = -0.75\n  LG:E[2].Tx = 'abcd'\n  LG:E[2].D = -3.25\n  LG:E[2].L = -70000\n  LG:E[1].L = 9\n  IF LG:E[2].Tx <> 'abc' THEN RETURN(-1).\n  RETURN(LG:E[2].R * 1000 + LG:E[2].S * 100 + LG:E[2].D * 10 + LG:E[2].L + LG:E[1].L)\n", "", -67599) :- gap_mixed(G).

% A local WINDOW's body is skipped by the parser, but its label and field
% equates are still declared.
gap('local window: field equates', "", "", "W WINDOW('w'),AT(0,0,10,10)\n BUTTON('a'),AT(0,0,1,1),USE(?A)\n BUTTON('b'),AT(0,0,1,1),USE(?B)\n LIST,AT(0,0,1,1),USE(?L:Item:Edit)\n END\n",
    "  RETURN(?A * 100 + ?B * 10 + ?l:item:EDIT)\n", "", 123).
gap('local window: USE(Variable) declares ?Variable', "", "", "V LONG\nW WINDOW('w'),AT(0,0,10,10)\n PROMPT('v'),AT(0,0,1,1),USE(?P)\n ENTRY(@n3),AT(0,0,1,1),USE(V)\n END\n",
    "  RETURN(?P * 10 + ?V)\n", "", 12).
gap('local window passed to a WINDOW parameter', "", "    P(WINDOW w),LONG\n", "W WINDOW('w'),AT(0,0,10,10)\n BUTTON('a'),AT(0,0,1,1),USE(?A)\n END\n",
    "  RETURN(P(W))\n", "P PROCEDURE(WINDOW w)\n  CODE\n  RETURN(7)\n", 7).
gap('global window passed to a WINDOW parameter', "W WINDOW('w'),AT(0,0,10,10)\n BUTTON('a'),AT(0,0,1,1),USE(?A)\n END\n", "    P(WINDOW w),LONG\n", "",
    "  RETURN(P(W))\n", "P PROCEDURE(WINDOW w)\n  CODE\n  RETURN(8)\n", 8).
gap('a constant is found whatever its case', "Color:Made EQUATE(15)\n", "", "",
    "  RETURN(COLOR:MADE)\n", "", 15).

% Indexed control properties: a column, a style number, and a sum of property
% names. Each index has its own value.
gap_list("W WINDOW('w'),AT(0,0,100,100)\n LIST,AT(0,0,90,90),USE(?L),FORMAT('40L|20R|'),FROM('a')\n END\n").

gap('PROPLIST by column', "", "", W, "  ?L{PROPLIST:Width, 1} = 40\n  ?L{PROPLIST:Width, 2} = 25\n  RETURN(?L{PROPLIST:Width, 1} * 100 + ?L{PROPLIST:Width, 2})\n", "", 4025) :- gap_list(W).
gap('property index is an expression', "", "", L, "  N = 2\n  ?l{proplist:width, N + 1} = 7\n  RETURN(?L{PROPLIST:Width, 3})\n", "", 7) :-
    gap_list(W), string_concat("N LONG\n", W, L).
gap('PROPSTYLE by style number', "", "", W, "  ?L{PROPSTYLE:TextColor, 2} = 255\n  RETURN(?L{PROPSTYLE:TextColor, 2} + ?L{PROPSTYLE:TextColor, 1})\n", "", 255) :- gap_list(W).
gap('a sum of property names, in either order', "", "", W, "  ?L{PROPLIST:Width + PROPLIST:Group, 1} = 60\n  ?L{PROPLIST:Width, 1} = 5\n  RETURN(?L{PROPLIST:Group + PROPLIST:Width, 1})\n", "", 60) :- gap_list(W).
gap('a PROPLIST read with no index, in a condition', "", "", W, "  ?L{PROPList:MouseDownZone} = 2\n  IF ?L{PROPLIST:MouseDownZone} = 2 THEN RETURN(1).\n  RETURN(0)\n", "", 1) :- gap_list(W).

% Declaration forms used by shared include files
gap('QUEUE() with empty parentheses', "Q QUEUE(),TYPE\nA LONG\n END\n", "", "R QUEUE(Q),PRE(R)\n END\n",
    "  R:A = 4\n  ADD(R)\n  RETURN(RECORDS(R) * 10 + R:A)\n", "", 14).
gap('LIKE with no label brings in the type\'s fields', "G GROUP,TYPE\nA LONG\nB LONG\n END\n", "", "Q QUEUE,PRE(Q)\n LIKE(G)\nC LONG\n END\n",
    "  Q:A = 1\n  Q:B = 2\n  Q:C = 3\n  ADD(Q)\n  CLEAR(Q)\n  GET(Q, 1)\n  RETURN(Q:A * 100 + Q:B * 10 + Q:C)\n", "", 123).
gap('a decimal with no leading zero', "K EQUATE(.25)\n", "", "X REAL\n", "  X = K + .5\n  RETURN(X * 100)\n", "", 75).
gap('GROUP(Type) with no label brings in the type\'s fields', "G GROUP,TYPE\nA LONG\n END\n", "", "H GROUP,PRE(H)\n GROUP(G).\nB LONG\n END\n",
    "  H:A = 5\n  H:B = 6\n  RETURN(H:A * 10 + H:B)\n", "", 56).
gap('a reference field in a QUEUE is NULL until assigned', "", "", "N LONG\nQ QUEUE,PRE(Q)\nR &LONG\nK LONG\n END\n",
    "  N = 0\n  IF Q:R &= NULL THEN N += 1.\n  Q:R &= N\n  IF ~(Q:R &= NULL) THEN N += 10.\n  CLEAR(Q)\n  IF Q:R &= NULL THEN N += 100.\n  RETURN(N)\n", "", 111).
gap('a string EQUATE joined from literals', "S EQUATE('ab' & 'cd')\n", "", "",
    "  RETURN(LEN(S))\n", "", 4).
gap('ITEMIZE entries that name earlier equates', "Bar ITEMIZE(10),PRE\nFirst EQUATE\nSame EQUATE(Bar:First)\nNext EQUATE\n END\n ITEMIZE,PRE(T)\nA EQUATE(BAR:Next)\nB EQUATE\n END\n", "", "",
    "  RETURN(Bar:First * 1000000 + Bar:Same * 10000 + Bar:Next * 100 + T:B)\n", "", 10101112).
gap('USHORT wraps at 16 bits', "", "", "U USHORT\nG GROUP,PRE(G)\nV USHORT\n END\n",
    "  U = 65537\n  G:V = -1\n  RETURN(U * 100000 + G:V)\n", "", 165535).
gap('a type EQUATE of a type EQUATE', "HANDLE EQUATE(LONG)\nHWND EQUATE(HANDLE)\nHDLG EQUATE(HWND)\n", "", "G GROUP,PRE(G)\nH HDLG\n END\n",
    "  G:H = 7\n  RETURN(G:H)\n", "", 7).
gap('DISABLE and ENABLE of one control and of a range', "", "",
    "W WINDOW('t'),AT(,,90,90)\n BUTTON('a'),AT(1,1),USE(?A)\n BUTTON('b'),AT(1,20),USE(?B)\n BUTTON('c'),AT(1,40),USE(?C)\n END\n",
    "  OPEN(W)\n  DISABLE(?A, ?C)\n  ENABLE(?B)\n  RETURN(?A{PROP:Disable} * 100 + ?B{PROP:Disable} * 10 + ?C{PROP:Disable})\n", "", 101).
gap('HIDE and UNHIDE of a range, by equate or number', "", "",
    "W WINDOW('t'),AT(,,90,90)\n BUTTON('a'),AT(1,1),USE(?A)\n BUTTON('b'),AT(1,20),USE(?B)\n BUTTON('c'),AT(1,40),USE(?C)\n END\nN LONG\n",
    "  OPEN(W)\n  HIDE(?C, ?A)\n  N = ?B\n  UNHIDE(N)\n  RETURN(?A{PROP:Hide} * 100 + ?B{PROP:Hide} * 10 + ?C{PROP:Hide})\n", "", 101).
gap('GET a QUEUE entry by several fields', "", "",
    "Q QUEUE,PRE(Q)\nA LONG\nB LONG\nC LONG\nV LONG\n END\nR LONG\n",
    "  Q:A = 1\n  Q:B = 1\n  Q:C = 1\n  Q:V = 5\n  ADD(Q)\n  Q:B = 2\n  Q:V = 7\n  ADD(Q)\n  CLEAR(Q)\n  Q:A = 1\n  Q:B = 2\n  Q:C = 1\n  GET(Q, Q:A, Q:B, Q:C)\n  R = Q:V * 100\n  Q:C = 9\n  GET(Q, Q:A, Q:C)\n  IF ERRORCODE() THEN R += 1.\n  RETURN(R)\n", "", 701).
