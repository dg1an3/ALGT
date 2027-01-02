%============================================================
% simulator_builtins.pl - Built-in Functions
%
% Implements Clarion built-in functions: string functions,
% file I/O operations, and window event functions.
%============================================================

:- module(simulator_builtins, [
    builtin_call/5,
    error_message/2,
    get_event_phase/2,
    set_event_phase/3
]).

:- use_module(simulator_state).
:- use_module(simulator_eval).
:- use_module(storage_backend).
:- use_module(clarion_types).
:- use_module(clarion_dates, [days_date/2]).
:- use_module(library(pcre), [re_matchsub/4]).

:- discontiguous builtin_call/5.

%------------------------------------------------------------
% Storage Backend Helper
%------------------------------------------------------------

get_file_driver(FileName, StateIn, Driver) :-
    ( get_vars(StateIn, Vars),
      member(var(file_driver(FileName), D), Vars)
    -> Driver = D
    ;  Driver = memory
    ).

%------------------------------------------------------------
% String Functions
%------------------------------------------------------------

% MESSAGE(text) or MESSAGE(text, title)
builtin_call('MESSAGE', Args, StateIn, StateOut, none) :-
    ( Args = [TextExpr]
    -> eval_expr(TextExpr, StateIn, Text),
       format("MESSAGE: ~w~n", [Text])
    ; Args = [TextExpr, TitleExpr]
    -> eval_expr(TextExpr, StateIn, Text),
       eval_expr(TitleExpr, StateIn, Title),
       format("MESSAGE [~w]: ~w~n", [Title, Text])
    ; Args = [TextExpr, TitleExpr | _Rest]
    -> eval_expr(TextExpr, StateIn, Text),
       eval_expr(TitleExpr, StateIn, Title),
       format("MESSAGE [~w]: ~w~n", [Title, Text])
    ),
    add_output(message(Text), StateIn, StateOut).

% CLIP(string) - remove trailing spaces
builtin_call('CLIP', [Expr], StateIn, StateIn, Result) :-
    eval_expr(Expr, StateIn, Str),
    ( atom(Str) -> atom_string(Str, S) ; S = Str ),
    string_codes(S, Codes),
    reverse(Codes, Rev),
    drop_spaces(Rev, TrimmedRev),
    reverse(TrimmedRev, Trimmed),
    string_codes(Result, Trimmed).

drop_spaces([32|Rest], Result) :- !, drop_spaces(Rest, Result).
drop_spaces(List, List).

% LEN(string) - string length
builtin_call('LEN', [Expr], StateIn, StateIn, Len) :-
    eval_expr(Expr, StateIn, Str),
    ( atom(Str) -> atom_length(Str, Len) ; string_length(Str, Len) ).

% INRANGE(value, low, high) - true when low <= value <= high
builtin_call('INRANGE', [VE, LE, HE], StateIn, StateIn, Result) :-
    eval_expr(VE, StateIn, V0), eval_expr(LE, StateIn, L0), eval_expr(HE, StateIn, H0),
    maplist(to_number, [V0, L0, H0], [V, L, H]),
    ( V >= L, V =< H -> Result = 1 ; Result = 0 ).

% CHR(code) - character from code
builtin_call('CHR', [Expr], StateIn, StateIn, Char) :-
    eval_expr(Expr, StateIn, Code),
    char_code(Char, Code).

% VAL(char) - code from character
builtin_call('VAL', [Expr], StateIn, StateIn, Code) :-
    eval_expr(Expr, StateIn, Char),
    ( atom(Char) -> atom_codes(Char, [Code|_]) ; string_codes(Char, [Code|_]) ).

% UPPER(string) - convert to uppercase
builtin_call('UPPER', [Expr], StateIn, StateIn, Result) :-
    eval_expr(Expr, StateIn, Str),
    ( atom(Str) -> atom_string(Str, S) ; S = Str ),
    upcase_atom(S, Result).

% LOWER(string) - convert to lowercase
builtin_call('LOWER', [Expr], StateIn, StateIn, Result) :-
    eval_expr(Expr, StateIn, Str),
    ( atom(Str) -> atom_string(Str, S) ; S = Str ),
    downcase_atom(S, Result).

% TRIM(string) - remove trailing spaces (same as CLIP in Clarion)
builtin_call('TRIM', [Expr], StateIn, StateIn, Result) :-
    builtin_call('CLIP', [Expr], StateIn, StateIn, Result).

% LEFT/RIGHT/CENTER(string [, length]) - justify within the string's own length,
% or within the given one
builtin_call('LEFT', [Expr|Len], StateIn, StateIn, Result) :-
    justify_args(Expr, Len, StateIn, S, Width),
    string_codes(S, Codes),
    drop_spaces(Codes, Trimmed),
    string_codes(T, Trimmed),
    coerce('STRING', size(Width), T, Result).
builtin_call('RIGHT', [Expr|Len], StateIn, StateIn, Result) :-
    justify_args(Expr, Len, StateIn, S, Width),
    clip_text(S, T),
    string_length(T, L),
    Pad is max(0, Width - L), Skip is max(0, L - Width),
    sub_string(T, Skip, _, 0, Kept),
    format(string(Result), "~*c~s", [Pad, 0' , Kept]).
builtin_call('CENTER', [Expr|Len], StateIn, StateIn, Result) :-
    justify_args(Expr, Len, StateIn, S, Width),
    split_string(S, "", " ", [T]),
    string_length(T, L),
    Before is max(0, (Width - L) // 2),
    format(string(Padded), "~*c~s", [Before, 0' , T]),
    coerce('STRING', size(Width), Padded, Result).

justify_args(Expr, Len, State, S, Width) :-
    eval_expr(Expr, State, Value),
    to_string(Value, S),
    ( Len = [] -> string_length(S, Width)
    ; Len = [LenExpr], eval_expr(LenExpr, State, N), Width is truncate(N), Width >= 0
    ).

% ALL(string [, length]) - repeat the string to fill length (255)
builtin_call('ALL', [Expr|Len], StateIn, StateIn, Result) :-
    eval_expr(Expr, StateIn, Value),
    to_string(Value, S),
    ( Len = [] -> Width = 255 ; Len = [LenExpr], eval_expr(LenExpr, StateIn, N), Width is truncate(N) ),
    string_length(S, L), L > 0, Width >= 0,
    Times is Width // L + 1,
    findall(S, between(1, Times, _), Parts),
    atomic_list_concat(Parts, Joined),
    sub_atom(Joined, 0, Width, _, Cut),
    atom_string(Cut, Result).

% NUMERIC(string) - 1 if the string is a number
builtin_call('NUMERIC', [Expr], StateIn, StateIn, Result) :-
    eval_expr(Expr, StateIn, Value),
    ( number(Value) -> Result = 1
    ; clip_text(Value, T), T \== "", text_number(Value, _) -> Result = 1
    ; Result = 0
    ).

% DEFORMAT(string, @n picture) - the number behind the formatting. Other
% pictures (dates, times, @p) are not handled.
builtin_call('DEFORMAT', [Expr, PicExpr], StateIn, StateIn, Result) :-
    eval_expr(PicExpr, StateIn, Pic),
    to_string(Pic, P),
    ( sub_string(P, 0, _, _, "@n") ; sub_string(P, 0, _, _, "@N") ), !,
    eval_expr(Expr, StateIn, Value),
    to_string(Value, S),
    string_codes(S, Codes),
    include([C]>>memberchk(C, `0123456789.-`), Codes, Kept),
    string_codes(Result, Kept).

% CHOOSE(n, v1, v2, ...) - the nth value, or the last when n is out of range.
% A condition is 1 or 0, so CHOOSE(cond, yes, no) follows the same rule.
builtin_call('CHOOSE', [Cond], StateIn, StateIn, Result) :-
    eval_expr(Cond, StateIn, V),
    ( is_truthy(V) -> Result = 1 ; Result = 0 ).
builtin_call('CHOOSE', [Expr, V1|Vs], StateIn, StateIn, Result) :-
    eval_expr(Expr, StateIn, N0),
    to_number(N0, N1), N is truncate(N1),
    ( nth1(N, [V1|Vs], Chosen) -> true ; last([V1|Vs], Chosen) ),
    eval_expr(Chosen, StateIn, Result).

% INSTRING(needle, haystack [, start]) - find substring, return position (1-based) or 0
% INSTRING(sub, string [, step [, start]]): compare sub at start, start+step, ...
% (a negative step moves right to left) and return the first position that
% matches, or 0. Step defaults to LEN(sub), start to 1, as in Clarion: so
% INSTRING('world', 'hello world') is 0 (positions 1 and 6 are compared) and code
% that wants every position passes a step of 1.
builtin_call('INSTRING', [NE, HE|Rest], StateIn, StateIn, Result) :-
    length(Rest, NR), NR =< 2,
    eval_expr(NE, StateIn, N0), eval_expr(HE, StateIn, H0),
    to_string(N0, NS), to_string(H0, HS),
    string_length(NS, NL), string_length(HS, HL), Last is HL - NL + 1,
    ( Rest = [StepE|_] -> eval_expr(StepE, StateIn, Step0), Step is truncate(Step0) ; Step = NL ),
    ( Rest = [_, StartE] -> eval_expr(StartE, StateIn, Start0), Start is truncate(Start0) ; Start = 1 ),
    (   Step =\= 0, NL > 0,
        instring_from(Start, Step, Last, NS, NL, HS, P)
    ->  Result = P
    ;   Result = 0
    ).

instring_from(P, Step, Last, NS, NL, HS, Found) :-
    P >= 1, P =< Last,
    (   P0 is P - 1, sub_string(HS, P0, NL, _, NS)
    ->  Found = P
    ;   P1 is P + Step, instring_from(P1, Step, Last, NS, NL, HS, Found)
    ).

% STRPOS(string, pattern [, nocase]) - position of the first match of a regular
% expression, or 0. A third argument other than 0 ignores case; it is not a MATCH:
% mode, so MATCH:Simple (0) respects case and every other MATCH: value ignores it.
% Trailing blanks of both strings are ignored, an empty pattern matches at 1 and a
% malformed one gives 0. Measured with the Clarion 11.1 compiler.
builtin_call('STRPOS', [SE, PE|NoCaseE], StateIn, StateIn, Result) :-
    eval_expr(SE, StateIn, S0), eval_expr(PE, StateIn, P0),
    ( NoCaseE = [NE] -> eval_expr(NE, StateIn, N0), to_number(N0, N) ; N = 0 ),
    ( N =:= 0 -> Opts = [] ; Opts = [caseless(true)] ),
    to_string(S0, S1), to_string(P0, P1),
    strip_trailing_blanks(S1, S), strip_trailing_blanks(P1, P),
    (   string_codes(P, Cs), once(phrase(clarion_regex(_, Re), Cs)), string_codes(ReS, Re),
        re_matchsub(ReS, S, Sub, [capture_type(range), dotall(true)|Opts])
    ->  get_dict(0, Sub, Start-_), Result is Start + 1
    ;   Result = 0
    ).

strip_trailing_blanks(S, T) :-
    string_codes(S, Cs), reverse(Cs, Rs), skip_blanks(Rs, Rs1), reverse(Rs1, Ts), string_codes(T, Ts).
skip_blanks([0'\s|Cs], Rs) :- !, skip_blanks(Cs, Rs).
skip_blanks(Cs, Cs).

% clarion_regex(-Width, -Codes)//: a Clarion regular expression as a PCRE one. { }
% group, ( ) are ordinary characters, \c is the character c for any c, and a class
% holds its characters as written (a backslash too). Width is wide when every match
% takes at least one character, else narrow: * and + after something narrow are an
% error, and so is a second repeat. Fails for a malformed expression.
clarion_regex(W, Re) -->
    regex_branch(narrow, W1, B),
    (   "|"
    ->  clarion_regex(W2, Re2), { append(B, [0'||Re2], Re), ( W1-W2 == wide-wide -> W = wide ; W = narrow ) }
    ;   { W = W1, Re = B }
    ).

regex_branch(W0, W, Re) -->
    regex_atom(AW, A), !,
    regex_repeat(AW, PW, Op),
    { ( PW == wide -> W1 = wide ; W1 = W0 ), append(Op, T, OpT), append(A, OpT, Re) },
    regex_branch(W1, W, T).
regex_branch(W, W, []) --> [].

regex_repeat(W0, W, [C]) -->
    [C], { memberchk(C, `*+?`) }, !,
    { ( C == 0'? -> true ; W0 == wide ), ( C == 0'+ -> W = wide ; W = narrow ) },
    \+ ( [C2], { memberchk(C2, `*+?`) } ).
regex_repeat(W, W, []) --> [].

% ^ and $ are grouped so that PCRE accepts ^? too
regex_atom(W, Re) --> "{", !, clarion_regex(W, G), "}", { append(`(?:`, G, G1), append(G1, `)`, Re) }.
regex_atom(narrow, `(?:^)`) --> "^", !.
regex_atom(narrow, `(?:\\z)`) --> "$", !.
regex_atom(wide, `.`) --> ".", !.
regex_atom(wide, Re) --> "[", !, regex_class(Re).
regex_atom(wide, Re) --> "\\", !, [C], { regex_literal(C, Re) }.
regex_atom(wide, Re) --> [C], { \+ memberchk(C, `|}*+?`), regex_literal(C, Re) }.

regex_literal(C, [C]) :- ( code_type(C, alnum) ; C > 127 ), !.
regex_literal(C, Re) :- format(codes(Re), "\\x{~16r}", [C]).

% The first character of a class may be ], and - makes a range between two others
regex_class([0'[|Re]) -->
    ( "^" -> { Re = [0'^|Re1] } ; { Re = Re1 } ),
    [C], regex_members(C, Re1).
regex_members(From, Re) --> "-", [To], { To =\= 0'] }, !,
    { From =< To, regex_literal(From, F), regex_literal(To, L), append(F, [0'-|LT], Re), append(L, T, LT) },
    regex_members_end(T).
regex_members(C, Re) --> { regex_literal(C, L), append(L, T, Re) }, regex_members_end(T).
regex_members_end([0']]) --> "]", !.
regex_members_end(Re) --> [C], regex_members(C, Re).

% SUB(string, position, length) - extract substring (1-based position)
builtin_call('SUB', [StrExpr, PosExpr, LenExpr], StateIn, StateIn, Result) :-
    eval_expr(StrExpr, StateIn, Str),
    eval_expr(PosExpr, StateIn, Pos0), Pos is truncate(Pos0),
    eval_expr(LenExpr, StateIn, Len0), Len is truncate(Len0),
    to_string(Str, S),
    string_length(S, SLen),
    Start is Pos - 1,
    ( Start >= 0, Start < SLen
    -> ActualLen is min(Len, SLen - Start),
       sub_string(S, Start, ActualLen, _, Result)
    ;  Result = ""
    ).

% TODAY() / CLOCK(): the system date and time. Fixed (date 80000, time 0) so runs repeat,
% until SETTODAY(date) / SETCLOCK(time) set them, as they set the system clock in Clarion.
% The clock does not advance by itself.
builtin_call('TODAY', [], StateIn, StateIn, D) :-
    system_setting(today, 80000, StateIn, D).
builtin_call('CLOCK', [], StateIn, StateIn, T) :-
    system_setting(clock, 0, StateIn, T).
% A setting not yet made is normal, so it is read without get_var's error report
system_setting(Name, Default, State, Value) :-
    get_vars(State, Vars),
    ( memberchk(var('$system'(Name), Value0), Vars) -> Value = Value0 ; Value = Default ).

builtin_call('SETTODAY', [A], StateIn, StateOut, none) :-
    eval_expr(A, StateIn, V), D is integer(V), set_var('$system'(today), D, StateIn, StateOut).
builtin_call('SETCLOCK', [A], StateIn, StateOut, none) :-
    eval_expr(A, StateIn, V), T is integer(V), set_var('$system'(clock), T, StateIn, StateOut).

% BAND/BOR/BXOR(a, b) - bitwise AND/OR/XOR
builtin_call('BAND', [A, B], StateIn, StateIn, R) :-
    eval_expr(A, StateIn, VA), eval_expr(B, StateIn, VB), R is integer(VA) /\ integer(VB).
builtin_call('BOR', [A, B], StateIn, StateIn, R) :-
    eval_expr(A, StateIn, VA), eval_expr(B, StateIn, VB), R is integer(VA) \/ integer(VB).
builtin_call('BXOR', [A, B], StateIn, StateIn, R) :-
    eval_expr(A, StateIn, VA), eval_expr(B, StateIn, VB), R is integer(VA) xor integer(VB).

% DATE(month, day, year) - Clarion standard date: days since 28 Dec 1800
% (so DATE(1,1,1801) = 4). Month overflow (13 -> January next year) is
% normalised by SWI's date arithmetic.
builtin_call('DATE', [M, D, Y], StateIn, StateIn, R) :-
    eval_expr(M, StateIn, VM), eval_expr(D, StateIn, VD), eval_expr(Y, StateIn, VY),
    date_time_stamp(date(VY, VM, VD, 0, 0, 0, 0, -, -), S),
    date_time_stamp(date(1800, 12, 28, 0, 0, 0, 0, -, -), S0),
    R is round((S - S0) / 86400).

% YEAR/MONTH/DAY(date) - parts of a standard date; 0 gives 0
builtin_call('YEAR', [A], StateIn, StateIn, R) :- date_part(A, StateIn, year, R).
builtin_call('MONTH', [A], StateIn, StateIn, R) :- date_part(A, StateIn, month, R).
builtin_call('DAY', [A], StateIn, StateIn, R) :- date_part(A, StateIn, day, R).

% NAME(file) - the file's label (the NAME() attribute is not kept)
builtin_call('NAME', [var(FileName)], StateIn, StateIn, FileName) :-
    get_file_state(FileName, StateIn, _), !.

% OMITTED(param) - true when the caller passed no argument for that parameter
builtin_call('OMITTED', [var(Name)], StateIn, StateIn, R) :-
    get_vars(StateIn, Vars),
    ( memberchk(var('$omitted'(Name), O), Vars) -> R = O
    ; atom(Name), upcase_atom(Name, U),
      member(var('$omitted'(N), O), Vars), atom(N), upcase_atom(N, U) -> R = O
    ; R = 0 ), !.

% DISPOSE(ref) - releases a NEW'd object; the reference becomes NULL
builtin_call('DISPOSE', [var(Name)], StateIn, StateOut, none) :-
    set_var(Name, null, StateIn, StateOut), !.

% ASSERT(condition [, message]) - logs a failed assertion and continues
builtin_call('ASSERT', [C|Msg], StateIn, StateIn, none) :-
    eval_expr(C, StateIn, V),
    ( V \== 0, V \== '', V \== "" -> true
    ; ( Msg = [ME], catch(eval_expr(ME, StateIn, MV), _, fail) -> true ; MV = '' ),
      format("  [ASSERT failed: ~w]~n", [MV])
    ).

% BSHIFT(value, count) - shift 32 bits left, or right when count is negative;
% vacated bits are zero
builtin_call('BSHIFT', [A, B], StateIn, StateIn, R) :-
    eval_expr(A, StateIn, VA), to_number(VA, NA),
    eval_expr(B, StateIn, VB), to_number(VB, NB),
    Bits is truncate(NA) /\ 0xFFFFFFFF,
    Count is truncate(NB),
    ( Count >= 0 -> Shifted is (Bits << min(Count, 32)) /\ 0xFFFFFFFF
    ; Right is min(-Count, 32), Shifted is Bits >> Right
    ),
    coerce('LONG', none, Shifted, R).

% Trigonometry (radians) and logarithms
builtin_call('SIN', [Expr], StateIn, StateIn, Result) :- real_function(sin, Expr, StateIn, Result).
builtin_call('COS', [Expr], StateIn, StateIn, Result) :- real_function(cos, Expr, StateIn, Result).
builtin_call('TAN', [Expr], StateIn, StateIn, Result) :- real_function(tan, Expr, StateIn, Result).
builtin_call('ASIN', [Expr], StateIn, StateIn, Result) :- real_function(asin, Expr, StateIn, Result).
builtin_call('ACOS', [Expr], StateIn, StateIn, Result) :- real_function(acos, Expr, StateIn, Result).
builtin_call('ATAN', [Expr], StateIn, StateIn, Result) :- real_function(atan, Expr, StateIn, Result).
builtin_call('LOGE', [Expr], StateIn, StateIn, Result) :- real_function(log, Expr, StateIn, Result).
builtin_call('LOG10', [Expr], StateIn, StateIn, Result) :- real_function(log10, Expr, StateIn, Result).

real_function(Function, Expr, State, Result) :-
    eval_expr(Expr, State, V),
    to_number(V, N),
    Goal =.. [Function, N],
    Result is float(Goal).

% ABS(number) - absolute value
builtin_call('ABS', [Expr], StateIn, StateIn, Result) :-
    eval_expr(Expr, StateIn, Val),
    Result is abs(Val).

% INT(number) - truncate to integer
builtin_call('INT', [Expr], StateIn, StateIn, Result) :-
    eval_expr(Expr, StateIn, Val),
    Result is truncate(Val).

% ROUND(number, decimals) - round to N decimal places
builtin_call('ROUND', [Expr, DecExpr], StateIn, StateIn, Result) :-
    eval_expr(Expr, StateIn, Val),
    eval_expr(DecExpr, StateIn, Dec),
    Factor is 10 ** Dec,
    Result is round(Val * Factor) / Factor.

% ROUND(number) - round to nearest integer
builtin_call('ROUND', [Expr], StateIn, StateIn, Result) :-
    eval_expr(Expr, StateIn, Val),
    Result is round(Val).

% SQRT(number) - square root
builtin_call('SQRT', [Expr], StateIn, StateIn, Result) :-
    eval_expr(Expr, StateIn, Val),
    ( Val >= 0
    -> Result is sqrt(Val)            % a REAL, even when whole: SQRT(25) / 2 is 2.5
    ;  Result = 0.0
    ).

% POWER(base, exponent) - exponentiation (Clarion doesn't have POWER but useful)
builtin_call('POWER', [BaseExpr, ExpExpr], StateIn, StateIn, Result) :-
    eval_expr(BaseExpr, StateIn, Base),
    eval_expr(ExpExpr, StateIn, Exp),
    Result is Base ** Exp.

% SIZE(x) - bytes in a record (PRE:Record or file), group, field or variable
builtin_call('SIZE', [var(Name)], StateIn, StateIn, Size) :-
    overlay_var(Name, StateIn, overlay(_, _, ESize, Dim, _)), !,
    Size is ESize * Dim.
builtin_call('SIZE', [array_access(Name, _)], StateIn, StateIn, ESize) :-
    overlay_var(Name, StateIn, overlay(_, _, ESize, _, _)), !.
builtin_call('SIZE', [var(Name)], StateIn, StateIn, Size) :-
    ( size_of(Name, StateIn, Size0) -> Size = Size0
    ; throw(error(unknown_size(Name), context('SIZE', 'Cannot tell how many bytes this is')))
    ).

size_of(Name, State, Size) :-
    get_file_state(Name, State, file_state(_, _, _, Fields, _, _, _, _)),
    fields_bytes(Fields, Size).
size_of(Name, State, Size) :-
    parse_prefixed_name(Name, Prefix, Field),
    ( find_file_by_prefix(Prefix, State, FileState) ; get_file_state(Prefix, State, FileState) ),
    FileState = file_state(_, _, _, Fields, _, _, _, _), !,
    ( Field == 'Record'
    -> fields_bytes(Fields, Size)
    ;  memberchk(field(Field, Type, FieldSize), Fields),
       type_bytes(Type, FieldSize, Size)
    ).
size_of(Name, State, Size) :-
    get_vars(State, Vars),
    memberchk(var(Name, Value), Vars),
    ( Value = group_val(_, Fields, _) -> fields_bytes(Fields, Size)
    ; Value = group_val(Fields, _) -> fields_bytes(Fields, Size)
    ; declared_type(Name, State, Type, TypeSize),
      type_bytes(Type, TypeSize, Each),
      ( Value = array(Count, _, _) -> Size is Each * Count ; Size = Each )
    ).

fields_bytes(Fields, Size) :-
    findall(B, ( member(field(_, Type, FieldSize), Fields), type_bytes(Type, FieldSize, B) ), Bytes),
    sum_list(Bytes, Size).

% The DOS driver addresses records by byte position, others by record number
record_pointer(FileName, State, Index, Pointer) :-
    byte_addressed(FileName, State, RecordSize), !,
    Pointer is Index * RecordSize + 1.
record_pointer(_, _, Index, Pointer) :-
    Pointer is Index + 1.

pointer_record(FileName, State, Pointer, Index) :-
    byte_addressed(FileName, State, RecordSize), !,
    (Pointer - 1) mod RecordSize =:= 0,
    Index is (Pointer - 1) // RecordSize.
pointer_record(_, _, Pointer, Index) :-
    Index is Pointer - 1.

byte_addressed(FileName, State, RecordSize) :-
    get_file_driver(FileName, State, 'DOS'),
    get_file_state(FileName, State, file_state(_, _, _, Fields, _, _, _, _)),
    fields_bytes(Fields, RecordSize),
    RecordSize > 0.

% ADDRESS(var) - returns a unique simulated address per variable name.
% The upper-cased name read as a base-256 number (+65536): deterministic,
% case-insensitive and injective. (It used to be the sum of the character
% codes, so anagram names collided: ADDRESS(Listen) = ADDRESS(Silent)
% sent a `case address(P:File)` dispatch to the wrong file's branch.)
builtin_call('ADDRESS', [var(Name)], StateIn, StateIn, Addr) :-
    !,
    upcase_atom(Name, U),
    atom_codes(U, Codes),
    foldl([C, A0, A1]>>(A1 is A0 * 256 + C), Codes, 0, N),
    Addr is N + 65536.
builtin_call('ADDRESS', [_], StateIn, StateIn, 65536).

% POINTER(file) - returns current file pointer position
builtin_call('POINTER', [var(FileName)], StateIn, StateIn, Pos) :-
    ( get_file_state(FileName, StateIn, file_state(_, _, _, _, _, _, P, _))
    -> ( P >= 0 -> record_pointer(FileName, StateIn, P, Pos) ; Pos = 0 )
    ; Pos = 0
    ).

% CHOICE(control) - returns list control selection index
% Control/window properties (Target{PROP:Name}) are plain state: a read gives
% what was last assigned, or 0. The simulator has no real window to consult.
% Each combination of indexes (column, style number) is a property of its own.
builtin_call('PROPSET__', [string(T), string(P), ValueArg|IndexArgs], StateIn, StateOut, none) :-
    eval_expr(ValueArg, StateIn, V),
    prop_key(T, P, IndexArgs, StateIn, Key),
    set_var(Key, V, StateIn, StateOut).
builtin_call('PROPGET__', [string(T), string(P)|IndexArgs], StateIn, StateIn, Value) :-
    prop_key(T, P, IndexArgs, StateIn, Key),
    get_vars(StateIn, Vars),
    ( memberchk(var(Key, V0), Vars) -> Value = V0 ; Value = 0 ).

control_state(Op, First, Rest, StateIn, StateOut) :-
    control_state_op(Op, Prop, Value),
    ( Rest == [] -> Last = First ; Rest = [Last] ),
    controls_in_range(First, Last, StateIn, Names),
    foldl([N, S0, S]>>( prop_key(N, Prop, [], S0, Key), set_var(Key, Value, S0, S) ),
          Names, StateIn, StateOut).

control_state_op('DISABLE', 'DISABLE', 1).
control_state_op('ENABLE',  'DISABLE', 0).
control_state_op('HIDE',    'HIDE', 1).
control_state_op('UNHIDE',  'HIDE', 0).

% A control is given by its equate (?Name) or by its number. Range ends in
% either order; a control no window declares affects nothing.
controls_in_range(First, Last, State, Names) :-
    get_vars(State, Vars),
    (   member(var(window_controls(_), Order), Vars),
        control_position(First, Order, State, I),
        control_position(Last, Order, State, J)
    ->  Lo is min(I, J), Hi is max(I, J),
        findall(N, ( between(Lo, Hi, K), nth1(K, Order, N) ), Names)
    ;   First = control_ref(Name), Last == First
    ->  Names = [Name]
    ;   Names = []
    ).

control_position(control_ref(Name), Order, _, I) :- !,
    upcase_atom(Name, U), nth1(I, Order, N), upcase_atom(N, U), !.
control_position(Expr, Order, State, I) :-
    eval_expr(Expr, State, I), integer(I), nth1(I, Order, _).

prop_key(T, P, IndexArgs, State, Key) :-
    upcase_atom(T, UT), upcase_atom(P, UP),
    maplist([Arg, Index]>>( eval_expr(Arg, State, V),
                            ( number(V) -> Index is integer(V) ; Index = V ) ),
            IndexArgs, Indexes),
    format(atom(Key), '{PROP}:~w:~w:~w', [UT, UP, Indexes]).

builtin_call('CHOICE', [ControlRef], StateIn, StateIn, Value) :-
    ( ControlRef = control_ref(Name) ->
        choice_key(Name, StateIn, ChoiceKey),
        ( get_vars(StateIn, Vars), memberchk(var(ChoiceKey, V0), Vars) -> Value = V0 ; Value = 1 )
    ; Value = 1
    ).

% FORMAT(value, picture) - Format a value according to picture
builtin_call('FORMAT', [ValueExpr, PictureExpr], StateIn, StateIn, Result) :-
    eval_expr(ValueExpr, StateIn, Value),
    eval_expr(PictureExpr, StateIn, Picture),
    format_value(Value, Picture, Result).

format_value(Value, picture(Pic), Result) :-
    format_with_picture(Value, Pic, Result), !.
format_value(Value, Pic, Result) :-
    atom(Pic),
    format_with_picture(Value, Pic, Result), !.
format_value(Value, _, Result) :-
    to_string(Value, Result).

format_with_picture(Value, 'D2', Result) :-
    to_string(Value, Result).
format_with_picture(Value, 'D1', Result) :-
    to_string(Value, Result).
format_with_picture(Value, Pic, Result) :-
    atom_codes(Pic, [78|_]),  % Starts with 'N'
    to_string(Value, Result).
format_with_picture(Value, _, Result) :-
    to_string(Value, Result).

%------------------------------------------------------------
% File I/O Functions
%------------------------------------------------------------

% REMOVE(file or name) / RENAME(file or name, new name). Files kept in memory
% only. A name is matched against the NAME attribute of the declared files.
builtin_call('REMOVE', [Arg], StateIn, StateOut, none) :-
    named_file(Arg, StateIn, File),
    ( file_is_open(File, StateIn)
    -> set_error(5, StateIn, StateOut)
    ;  set_records(File, [], StateIn, State1),
       set_error(0, State1, StateOut),
       format("  [REMOVE ~w]~n", [File])
    ).
builtin_call('RENAME', [Arg, NewArg], StateIn, StateOut, none) :-
    named_file(Arg, StateIn, Old),
    named_file(NewArg, StateIn, New),
    get_file_state(Old, StateIn, file_state(_, _, _, OldFields, Records, _, _, _)),
    get_file_state(New, StateIn, file_state(_, _, _, NewFields, NewRecords, _, _, _)),
    maplist([field(_, T, S), field(_, T, S)]>>true, OldFields, NewFields),   % same layout
    ( ( file_is_open(Old, StateIn) ; file_is_open(New, StateIn) ; Old \== New, NewRecords \== [] )
    -> set_error(5, StateIn, StateOut)
    ;  set_records(Old, [], StateIn, State1),
       set_records(New, Records, State1, State2),
       set_error(0, State2, StateOut),
       format("  [RENAME ~w to ~w]~n", [Old, New])
    ).

named_file(var(File), State, File) :-
    get_file_state(File, State, _), !,
    memory_file(File, State).
named_file(Expr, State, File) :-
    eval_expr(Expr, State, Value),
    clip_text(Value, Text),
    string_upper(Text, Wanted),
    get_vars(State, Vars),
    member(var(file_name(File), Name), Vars),
    string_upper(Name, Wanted), !,
    memory_file(File, State).

memory_file(File, State) :-
    get_file_driver(File, State, Driver),
    \+ ( upcase_atom(Driver, U), memberchk(U, ['ODBC', 'ADO', 'ASCII', 'BASIC']) ).

file_is_open(File, State) :-
    get_file_state(File, State, file_state(_, _, _, _, _, _, _, true)).

set_records(File, Records, StateIn, StateOut) :-
    get_file_state(File, StateIn, file_state(File, P, K, F, _, B, _, O)),
    set_file_state(File, file_state(File, P, K, F, Records, B, -1, O), StateIn, StateOut).

% CREATE(file) - Create a file (dispatches to storage backend)
builtin_call('CREATE', [var(FileName)], StateIn, StateOut, none) :-
    ( get_file_state(FileName, StateIn, FileState)
    -> get_file_driver(FileName, StateIn, Driver),
       storage_call(storage_create(Driver, FileState, NewFileState), Code),
       finish_storage(Code, FileName, NewFileState, StateIn, StateOut),
       ( Code =:= 0 -> format("  [CREATE ~w]~n", [FileName]) ; true )
    ;  set_error(0, StateIn, StateOut),
       format("  [CREATE ~w]~n", [FileName])
    ).

% OPEN(file) - Open a file (dispatches to storage backend)
builtin_call('OPEN', [var(FileName)], StateIn, StateOut, none) :-
    ( get_file_state(FileName, StateIn, FileState)
    -> get_file_driver(FileName, StateIn, Driver),
       ( FileState = file_state(_, _, _, _, _, _, _, true)
       -> set_error(52, StateIn, StateOut)
       ;  storage_call(storage_open(Driver, FileName, FileState, NewFileState), Code),
          finish_storage(Code, FileName, NewFileState, StateIn, State1),
          ( Code =:= 0
          -> set_cursor(FileName, cursor(none, start), State1, StateOut),
             format("  [OPEN ~w]~n", [FileName])
          ;  StateOut = State1
          )
       )
    ;  set_error(2, StateIn, StateOut)
    ).

% CLOSE(file) - Close a file (dispatches to storage backend)
builtin_call('CLOSE', [var(FileName)], StateIn, StateOut, none) :-
    ( get_file_state(FileName, StateIn, FileState)
    -> get_file_driver(FileName, StateIn, Driver),
       storage_call(storage_close(Driver, FileState, NewFileState), Code),
       finish_storage(Code, FileName, NewFileState, StateIn, StateOut),
       ( Code =:= 0 -> format("  [CLOSE ~w]~n", [FileName]) ; true )
    ;  set_error(2, StateIn, StateOut)
    ).

% CLEAR(label[, n]) - blank or zero a record, FILE or QUEUE buffer, GROUP,
% file or group field, or variable. (n, which asks for the lowest or
% highest possible values, is not modelled: the label is cleared.)
builtin_call('CLEAR', [var(Ref)|_], StateIn, StateOut, none) :-
    overlay_var(Ref, StateIn, Marker), !,
    overlay_reset(Marker, all, StateIn, StateOut).
builtin_call('CLEAR', [var(Ref)|_], StateIn, StateOut, none) :-
    clear_label(Ref, StateIn, StateOut).
% CLEAR(A[i]): one element of an overlay
builtin_call('CLEAR', [array_access(Ref, IndexExpr)|_], StateIn, StateOut, none) :-
    overlay_var(Ref, StateIn, Marker), !,
    eval_expr(IndexExpr, StateIn, Index),
    overlay_reset(Marker, Index, StateIn, StateOut).

% A variable or group declared with this whole name (Copy:Record LIKE(...))
clear_label(Ref, S0, S) :-
    get_vars(S0, Vars),
    ( memberchk(var(Ref, V), Vars), N = Ref -> true ; ci_var(Ref, Vars, var(N, V)) ),
    V \= alias(_), V \= instance(_, _), !,
    cleared_value(V, V1),
    bind_raw(N, V1, S0, S).
% PRE:Record, or a FILE or QUEUE by name: its record buffer
clear_label(Ref, S0, S) :-
    (   parse_prefixed_name(Ref, Prefix, F), same_name(F, 'Record'),
        find_file_by_prefix(Prefix, S0, FileState)
    ;   get_file_state(Ref, S0, FileState)
    ), !,
    FileState = file_state(FileName, _, _, _, _, _, _, _),
    get_file_driver(FileName, S0, Driver),
    storage_clear(Driver, FileState, NewFileState),
    set_file_state(FileName, NewFileState, S0, S).
% PRE:Field of a file: the field's type decides blank or zero
clear_label(Ref, S0, S) :-
    parse_prefixed_name(Ref, Prefix, F),
    find_file_by_prefix(Prefix, S0, file_state(_, _, _, Fields, _, _, _, _)),
    field_index(F, Fields, I), !,
    nth0(I, Fields, field(_, Type, Size)),
    once(simulator_classes:default_value(Type, Size, V)),
    set_var(Ref, V, S0, S).
% Anything else readable (a group field, ...): blank or zero by its value
clear_label(Ref, S0, S) :-
    get_var(Ref, S0, V), !,
    cleared_value(V, V1),
    set_var(Ref, V1, S0, S).

cleared_value(group_val(P, Fields, _), group_val(P, Fields, Vs)) :- !,
    findall(D, ( member(field(_, T, Sz), Fields), once(simulator_classes:default_value(T, Sz, D)) ), Vs).
cleared_value(V, 0) :- number(V), !.
cleared_value(V, "") :- string(V), !.
cleared_value(array(Es), array(Zs)) :- !, maplist(cleared_value, Es, Zs).
cleared_value(V, "") :- atom(V), !.
cleared_value(_, 0).

% CHOOSE(expression, value, value[, value...]): with two values the
% expression is a condition (true picks the first); with more it is a
% 1-based index, and an index out of range picks the last value.
builtin_call('CHOOSE', [E, A, B], S, S, R) :- !,
    eval_expr(E, S, C),
    ( is_truthy(C) -> eval_expr(A, S, R) ; eval_expr(B, S, R) ).
builtin_call('CHOOSE', [E|Vs], S, S, R) :-
    Vs = [_, _, _|_],
    eval_expr(E, S, I0), I is integer(I0), length(Vs, N),
    ( I >= 1, I =< N -> nth1(I, Vs, V) ; last(Vs, V) ),
    eval_expr(V, S, R).

%------------------------------------------------------------
% NULL / SETNULL / SETNONULL
%------------------------------------------------------------
% "Support for null values in a FILE is entirely dependent upon the file
% driver" (Language Reference, SETNULL). By default the null flags are kept
% per file, beside the record buffer: assigning or copying the record does
% not change them. A program embedding the simulator can model a particular
% driver by defining these hooks for its DRIVER() name:
%   driver_null_fields(+Driver, +File, +State, -FieldNames)
%   driver_set_null_fields(+Driver, +File, +FieldNames, +S0, -S)
% Field names are the declared names of the record's fields. A GROUP inside
% the record stands for all of its fields, PRE:Record for every field.

:- multifile driver_null_fields/4, driver_set_null_fields/5.
:- dynamic driver_null_fields/4, driver_set_null_fields/5.

builtin_call('SETNULL', Args, S0, S, none) :-
    null_target(Args, S0, File, Fields), !,
    file_nulls(File, S0, N0),
    union(N0, Fields, N),
    set_file_nulls(File, N, S0, S).
builtin_call('SETNONULL', Args, S0, S, none) :-
    null_target(Args, S0, File, Fields), !,
    file_nulls(File, S0, N0),
    subtract(N0, Fields, N),
    set_file_nulls(File, N, S0, S).
builtin_call('NULL', Args, S, S, R) :-
    null_target(Args, S, File, Fields), !,
    file_nulls(File, S, N),
    ( Fields \== [], subtract(Fields, N, []) -> R = 1 ; R = 0 ).

null_target([var(FieldRef)], S, File, Fields) :-
    parse_prefixed_name(FieldRef, Prefix, F),
    find_file_by_prefix(Prefix, S, FS),
    FS = file_state(File, _, _, _, _, _, _, _),
    record_field_names(F, FS, S, Fields).
null_target([var(FileRef), var(FieldRef)], S, File, Fields) :-
    get_file_state(FileRef, S, FS),
    FS = file_state(File, _, _, _, _, _, _, _),
    ( parse_prefixed_name(FieldRef, _, F) -> true ; F = FieldRef ),
    record_field_names(F, FS, S, Fields).

record_field_names(F, file_state(_, _, _, Fs, _, _, _, _), _, Names) :-
    same_name(F, 'Record'), !,
    findall(N, member(field(N, _, _), Fs), Names).
record_field_names(F, file_state(_, _, _, Fs, _, _, _, _), _, [N]) :-
    field_index(F, Fs, I), !,
    nth0(I, Fs, field(N, _, _)).
record_field_names(F, file_state(File, _, _, _, _, _, _, _), S, Names) :-
    get_vars(S, Vars), memberchk(var(file_groups(File), Groups), Vars),
    upcase_atom(F, U),
    member(G-Names, Groups), upcase_atom(G, U), !.

file_nulls(File, S, Ns) :-
    get_file_driver(File, S, D),
    (   driver_null_fields(D, File, S, Ns0) -> Ns = Ns0
    ;   get_vars(S, Vars), memberchk(var(file_nulls(File), Ns0), Vars) -> Ns = Ns0
    ;   Ns = []
    ).

set_file_nulls(File, Ns, S0, S) :-
    get_file_driver(File, S0, D),
    (   driver_set_null_fields(D, File, Ns, S0, S1) -> S = S1
    ;   bind_raw(file_nulls(File), Ns, S0, S)
    ).

% EMPTY(file) - Delete all records from file (dispatches to storage backend)
builtin_call('EMPTY', [var(FileName)], StateIn, StateOut, none) :-
    open_file(FileName, StateIn, FileState, Code0),
    ( Code0 =:= 0
    -> get_file_driver(FileName, StateIn, Driver),
       storage_call(storage_empty(Driver, FileState, NewFileState), Code),
       finish_storage(Code, FileName, NewFileState, StateIn, State1),
       ( Code =:= 0
       -> set_cursor(FileName, cursor(none, start), State1, StateOut),
          format("  [EMPTY ~w]~n", [FileName])
       ;  StateOut = State1
       )
    ;  set_error(Code0, StateIn, StateOut)
    ).

% ADD(file) - Add current buffer as new record (dispatches to storage backend).
% The new record becomes the current one for PUT and DELETE.
builtin_call('ADD', [var(FileName)], StateIn, StateOut, none) :-
    open_file(FileName, StateIn, FileState, Code0),
    ( Code0 =\= 0
    -> set_error(Code0, StateIn, StateOut)
    ; duplicate_key(FileState, none)
    -> set_error(40, StateIn, StateOut)
    ;  get_file_driver(FileName, StateIn, Driver),
       storage_call(storage_add(Driver, FileState, NewFileState0), Code),
       ( Code =:= 0
       -> NewFileState0 = file_state(N, P, K, F, Records, B, _, O),
          length(Records, Count), Pos is Count - 1,
          NewFileState = file_state(N, P, K, F, Records, B, Pos, O)
       ;  true
       ),
       finish_storage(Code, FileName, NewFileState, StateIn, StateOut),
       ( Code =:= 0 -> format("  [ADD to ~w]~n", [FileName]) ; true )
    ).

% ADD(queue, key, ...) - insert the buffer in key order: after the last entry whose
% keys are not greater (keys as in SORT, -key descending). POINTER is the new entry.
builtin_call('ADD', [var(QueueName), Key1|MoreKeys], StateIn, StateOut, none) :-
    is_queue(QueueName, StateIn),
    get_file_state(QueueName, StateIn, file_state(N, P, K, Fields, Records, Buffer, _, O)), !,
    maplist(sort_key_spec(Fields), [Key1|MoreKeys], Specs),
    ( memberchk(none, Specs)
    -> throw(error(unknown_key([Key1|MoreKeys]), context('ADD', 'Key is not a field of the queue')))
    ; true ),
    insert_position(Records, Buffer, Specs, 0, Pos),
    length(Before, Pos), append(Before, After, Records),
    append(Before, [Buffer|After], Records1),
    set_file_state(QueueName, file_state(N, P, K, Fields, Records1, Buffer, Pos, O), StateIn, State1),
    set_error(0, State1, StateOut).

insert_position([], _, _, Pos, Pos).
insert_position([R|Rs], Buffer, Specs, Pos0, Pos) :-
    (   specs_order(Specs, R, Buffer, (>))
    ->  Pos = Pos0
    ;   Pos1 is Pos0 + 1, insert_position(Rs, Buffer, Specs, Pos1, Pos)
    ).

% Order of record A against B under the key specs
specs_order([], _, _, (=)).
specs_order([Spec|Specs], A, B, Order) :-
    ( Spec = asc(I) -> nth0(I, A, VA), nth0(I, B, VB)
    ; Spec = desc(I), nth0(I, B, VA), nth0(I, A, VB) ),
    compare_values(O, VA, VB),
    ( O == (=) -> specs_order(Specs, A, B, Order) ; Order = O ).

% GET(queue, field1, field2, ...) - first entry that equals the buffer in every field
builtin_call('GET', [var(QueueName), var(R1), var(R2)|More], StateIn, StateOut, none) :-
    is_queue(QueueName, StateIn), !,
    open_file(QueueName, StateIn, FileState, _),
    FileState = file_state(_, _, _, Fields, Records, Buffer, _, _),
    (   maplist(queue_field_index(QueueName, FileState, Fields), [var(R1), var(R2)|More], Indexes)
    ->  (   nth0(Pos, Records, Record),
            forall(member(I, Indexes),
                   ( nth0(I, Record, V), nth0(I, Buffer, W), compare_values(=, V, W) ))
        ->  current_record(Pos, QueueName, FileState, StateIn, StateOut)
        ;   set_error(30, StateIn, StateOut)
        )
    ;   set_error(47, StateIn, StateOut)
    ).

queue_field_index(QueueName, FileState, Fields, var(Ref), Index) :-
    queue_field(Ref, QueueName, FileState, Field),
    nth0(Index, Fields, field(Field, _, _)), !.

% GET(file, key) - Get record by key (dispatches to storage backend)
% GET(queue, field) - Get queue entry matching a field
% GET(file/queue, pointer) - Get record by 1-based position
% GET does not affect SET/NEXT/PREVIOUS.
builtin_call('GET', [var(FileName), Arg], StateIn, StateOut, none) :-
    open_file(FileName, StateIn, FileState, Code0),
    ( Code0 =\= 0
    -> set_error(Code0, StateIn, StateOut)
    ; get_target(Arg, FileName, FileState, StateIn, Target)
    -> get_record(Target, FileName, FileState, StateIn, StateOut)
    ;  set_error(47, StateIn, StateOut)
    ).

get_target(var(Ref), FileName, FileState, State, Target) :-
    ( file_key(Ref, FileState, KeyName, KeyFields)
    -> Target = key(KeyName, KeyFields)
    ; is_queue(FileName, State), queue_field(Ref, FileName, FileState, Field)
    -> Target = field(Field)
    ; plain_variable(Ref, State)
    -> get_var(Ref, State, Value), to_number(Value, N), Target = pointer(N)
    ).
get_target(Arg, _, _, State, pointer(N)) :-
    Arg \= var(_),
    eval_expr(Arg, State, Value),
    to_number(Value, N).

plain_variable(Name, State) :-
    get_vars(State, Vars),
    memberchk(var(Name, _), Vars).

get_record(key(KeyName, KeyFields), FileName, FileState, StateIn, StateOut) :-
    FileState = file_state(_, Prefix, _, Fields, _, Buffer, _, _),
    get_key_values(KeyFields, Prefix, Fields, Buffer, SearchValues),
    get_file_driver(FileName, StateIn, Driver),
    ( storage_call(storage_get(Driver, key_search(KeyName, KeyFields, SearchValues),
                               FileState, NewFileState), Code)
    -> ( Code =:= 0 -> typed_buffer(NewFileState, Typed) ; Typed = NewFileState ),
       finish_storage(Code, FileName, Typed, StateIn, StateOut)
    ;  set_error(35, StateIn, StateOut)
    ).
get_record(field(Field), FileName, FileState, StateIn, StateOut) :-
    FileState = file_state(_, _, _, Fields, Records, Buffer, _, _),
    nth0(FieldIdx, Fields, field(Field, _, _)), !,
    nth0(FieldIdx, Buffer, Wanted),
    ( nth0(Pos, Records, Record), nth0(FieldIdx, Record, Value),
      compare_values(=, Value, Wanted)
    -> current_record(Pos, FileName, FileState, StateIn, StateOut)
    ;  set_error(30, StateIn, StateOut)
    ).
get_record(pointer(Index), FileName, FileState, StateIn, StateOut) :-
    FileState = file_state(_, _, _, _, Records, _, _, _),
    Pointer is truncate(Index),
    length(Records, Count),
    ( pointer_record(FileName, StateIn, Pointer, Pos), Pos >= 0, Pos < Count
    -> current_record(Pos, FileName, FileState, StateIn, StateOut)
    ; is_queue(FileName, StateIn)
    -> set_error(30, StateIn, StateOut)
    ;  set_error(35, StateIn, StateOut)
    ).

% PUT(file) - Update current record (dispatches to storage backend)
builtin_call('PUT', [var(FileName)], StateIn, StateOut, none) :-
    open_file(FileName, StateIn, FileState, Code0),
    ( Code0 =\= 0
    -> set_error(Code0, StateIn, StateOut)
    ;  FileState = file_state(_, _, _, _, _, _, Pos, _),
       ( duplicate_key(FileState, Pos)
       -> set_error(40, StateIn, StateOut)
       ;  get_file_driver(FileName, StateIn, Driver),
          ( storage_call(storage_put(Driver, FileState, NewFileState), Code)
          -> finish_storage(Code, FileName, NewFileState, StateIn, StateOut),
             ( Code =:= 0 -> format("  [PUT to ~w at position ~w]~n", [FileName, Pos]) ; true )
          ;  set_error(33, StateIn, StateOut)
          )
       )
    ).

% DELETE(file) - Delete current record (dispatches to storage backend)
builtin_call('DELETE', [var(FileName)], StateIn, StateOut, none) :-
    open_file(FileName, StateIn, FileState, Code0),
    ( Code0 =\= 0
    -> set_error(Code0, StateIn, StateOut)
    ;  FileState = file_state(_, _, _, _, _, _, Pos, _),
       get_file_driver(FileName, StateIn, Driver),
       ( Pos >= 0, storage_call(storage_delete(Driver, FileState, NewFileState), Code)
       -> finish_storage(Code, FileName, NewFileState, StateIn, State1),
          ( Code =:= 0
          -> cursor_after_delete(FileName, Pos, State1, StateOut),
             format("  [DELETE from ~w at position ~w]~n", [FileName, Pos])
          ;  StateOut = State1
          )
       ;  set_error(33, StateIn, StateOut)
       )
    ).

% SET(file)     - record order, from the start
% SET(key)      - key order, from the start
% SET(key, key) - key order, from the key values now in the record buffer
builtin_call('SET', [var(Ref)], StateIn, StateOut, none) :-
    ( get_file_state(Ref, StateIn, _)
    -> set_cursor(Ref, cursor(none, start), StateIn, State1),
       set_error(0, State1, StateOut)
    ; find_key(Ref, StateIn, FileName, KeyName, _)
    -> set_cursor(FileName, cursor(KeyName, start), StateIn, State1),
       set_error(0, State1, StateOut)
    ;  set_error(47, StateIn, StateOut)
    ).
builtin_call('SET', [var(Ref), var(Ref2)], StateIn, StateOut, none) :-
    find_key(Ref, StateIn, FileName, KeyName, KeyFields),
    find_key(Ref2, StateIn, FileName, KeyName, _),
    get_file_state(FileName, StateIn, file_state(_, Prefix, _, Fields, _, Buffer, _, _)),
    get_key_values(KeyFields, Prefix, Fields, Buffer, Values),
    set_cursor(FileName, cursor(KeyName, from(Values)), StateIn, State1),
    set_error(0, State1, StateOut).

% NEXT(file) / PREVIOUS(file) - read along the order chosen by SET
builtin_call('NEXT', [var(FileName)], StateIn, StateOut, none) :-
    step_cursor(next, FileName, StateIn, StateOut).
builtin_call('PREVIOUS', [var(FileName)], StateIn, StateOut, none) :-
    step_cursor(previous, FileName, StateIn, StateOut).

% RECORDS(file) - Get number of records (dispatches to storage backend)
builtin_call('RECORDS', [var(FileName)], StateIn, StateIn, Count) :-
    ( get_file_state(FileName, StateIn, FileState)
    -> get_file_driver(FileName, StateIn, Driver),
       storage_records(Driver, FileState, Count)
    ;  Count = 0
    ).

% ERRORCODE() - Get last error code
builtin_call('ERRORCODE', [], StateIn, StateIn, ErrCode) :-
    get_error(StateIn, ErrCode).

% ERROR() - Get error message for last error
builtin_call('ERROR', [], StateIn, StateIn, ErrMsg) :-
    get_error(StateIn, ErrCode),
    error_message(ErrCode, ErrMsg).

% FREE(queue) - Clear all records from a queue (dispatches to storage backend)
builtin_call('FREE', [var(QueueName)], StateIn, StateOut, none) :-
    ( get_file_state(QueueName, StateIn, FileState)
    -> get_file_driver(QueueName, StateIn, Driver),
       storage_empty(Driver, FileState, NewFileState),
       set_file_state(QueueName, NewFileState, StateIn, State1),
       set_error(0, State1, StateOut),
       format("  [FREE ~w]~n", [QueueName])
    ;  set_error(2, StateIn, StateOut)
    ).

% SORT(queue, key1 [, key2 ...]) - Sort a queue by one or more fields.
% A key is a field reference; a leading minus (neg(Key)) sorts that key descending, a leading plus
% (or none) ascending. Keys are applied left to right as most- to least-significant (stable sorts
% from the last key to the first).
builtin_call('SORT', [var(QueueName), Key1|MoreKeys], StateIn, StateOut, none) :-
    ( get_file_state(QueueName, StateIn, FileState)
    -> FileState = file_state(QueueName, Prefix, Keys, Fields, Records, Buffer, Pos, Open),
       maplist(sort_key_spec(Fields), [Key1|MoreKeys], Specs),
       ( \+ memberchk(none, Specs) ->
           reverse(Specs, RevSpecs),
           foldl(sort_records_by_spec, RevSpecs, Records, SortedRecords),
           NewFileState = file_state(QueueName, Prefix, Keys, Fields, SortedRecords, Buffer, Pos, Open),
           set_file_state(QueueName, NewFileState, StateIn, State1),
           set_error(0, State1, StateOut),
           format("  [SORT ~w by ~w key(s)]~n", [QueueName, [Key1|MoreKeys] ])
       ;  format("  [SORT ~w - field not found]~n", [QueueName]),
          set_error(0, StateIn, StateOut)
       )
    ;  set_error(2, StateIn, StateOut)
    ).

% sort_key_spec(+Fields, +KeyExpr, -asc(Idx) | -desc(Idx) | -none)
sort_key_spec(Fields, neg(Key), Spec) :- !,
    sort_key_spec(Fields, Key, Spec0),
    ( Spec0 = asc(I) -> Spec = desc(I) ; Spec = none ).
sort_key_spec(Fields, Key, Spec) :-
    % A PRE may itself hold colons (PRE(M:Q) gives M:Q:Field), so try each way of
    % splitting the name, then the whole name
    (   Key = var(QualifiedName)
    ->  findall(F, parse_prefixed_name(QualifiedName, _, F), Fs), append(Fs, [QualifiedName], Cands)
    ;   Cands = [Key]
    ),
    ( member(C, Cands), key_field_index(Fields, C, Idx) -> Spec = asc(Idx) ; Spec = none ).

% group members are stored under their own name; accept Group.Member by trying the last segment too
key_field_index(Fields, Name, Idx) :- sort_field_index(Fields, Name, Idx), !.
key_field_index(Fields, Name, Idx) :-
    atomic(Name), atomic_list_concat(Parts, '.', Name), last(Parts, Last),
    sort_field_index(Fields, Last, Idx).

sort_field_index(Fields, Name, Idx) :- nth0(Idx, Fields, field(Name, _, _)), !.

sort_records_by_spec(asc(Idx), Records, Sorted) :-
    map_list_to_pairs(nth0_key(Idx), Records, Pairs),
    sort(1, @=<, Pairs, SortedPairs), pairs_values(SortedPairs, Sorted).
sort_records_by_spec(desc(Idx), Records, Sorted) :-
    map_list_to_pairs(nth0_key(Idx), Records, Pairs),
    sort(1, @>=, Pairs, SortedPairs), pairs_values(SortedPairs, Sorted).

nth0_key(Idx, Record, Key) :-
    nth0(Idx, Record, Key).

%------------------------------------------------------------
% Window Event Functions
%------------------------------------------------------------

% EVENT() - Get current event code (set by ACCEPT loop event handlers)
% Falls back to phase-based lookup for legacy integer-event path
builtin_call('EVENT', [], StateIn, StateIn, Value) :-
    ( get_var('__EVENT__', StateIn, Value) -> true
    ; get_event_phase(StateIn, Phase),
      phase_to_event(Phase, Value)
    ).

phase_to_event(open_window, 4).   % EVENT:OpenWindow
phase_to_event(close_window, 5).  % EVENT:CloseWindow
phase_to_event(accepted, 1).      % EVENT:Accepted
phase_to_event(_, 0).

% ACCEPTED() - Get last accepted control equate number
builtin_call('ACCEPTED', [], StateIn, StateIn, Value) :-
    ( get_var('__ACCEPTED__', StateIn, Value) -> true ; Value = 0 ).

% FIELD() - Get control equate number of field that generated the event
% In the simulator, this is the same as ACCEPTED() since events target controls
builtin_call('FIELD', [], StateIn, StateIn, Value) :-
    ( get_var('__ACCEPTED__', StateIn, Value) -> true ; Value = 0 ).


% SELECT(control) - Select a control (no-op for non-GUI)
builtin_call('SELECT', [_Control], StateIn, StateIn, none).
% SELECT(control, index) - Select item in list control, store choice
builtin_call('SELECT', [ControlRef, IndexExpr], StateIn, StateOut, none) :-
    eval_expr(IndexExpr, StateIn, Index),
    ( ControlRef = control_ref(Name) ->
        choice_key(Name, StateIn, ChoiceKey),
        set_var(ChoiceKey, Index, StateIn, StateOut)
    ; StateOut = StateIn
    ).

% BEEP - Make a beep sound (no-op for non-GUI)
builtin_call('BEEP', [], StateIn, StateIn, none).

% DISPLAY - Refresh window display (no-op for non-GUI)
% SETCURSOR([cursor]): the mouse cursor shape; nothing to simulate
builtin_call('SETCURSOR', _, StateIn, StateIn, none).
builtin_call('DISPLAY', [], StateIn, StateIn, none).
% DISPLAY(control) and DISPLAY(first, last) - redraw controls (no-op headless)
builtin_call('DISPLAY', [_], StateIn, StateIn, none).
builtin_call('DISPLAY', [_, _], StateIn, StateIn, none).

% MAXIMUM(array, n) - elements in dimension n. The parser replaces it by a constant
% when the DIM is known; here only a one-dimension array's size is available.
builtin_call('MAXIMUM', [var(Name), DimExpr], StateIn, StateIn, Max) :-
    eval_expr(DimExpr, StateIn, Dim),
    (   Dim =:= 1, get_var(Name, StateIn, V), ( V = array(Max0, _, _) ; V = overlay(_, _, _, Max0, _) )
    ->  Max = Max0
    ;   throw(error(unknown_maximum(Name, Dim), context('MAXIMUM', 'Dimension of this array is not known')))
    ).

% DISABLE/ENABLE/HIDE/UNHIDE(first[, last]) set PROP:Disable or PROP:Hide on one
% control, or on the controls declared from first to last.
builtin_call('DISABLE', [First|Rest], StateIn, StateOut, none) :-
    control_state('DISABLE', First, Rest, StateIn, StateOut).
builtin_call('ENABLE', [First|Rest], StateIn, StateOut, none) :-
    control_state('ENABLE', First, Rest, StateIn, StateOut).
builtin_call('HIDE', [First|Rest], StateIn, StateOut, none) :-
    control_state('HIDE', First, Rest, StateIn, StateOut).
builtin_call('UNHIDE', [First|Rest], StateIn, StateOut, none) :-
    control_state('UNHIDE', First, Rest, StateIn, StateOut).

%------------------------------------------------------------
% Event Phase Management
%------------------------------------------------------------

set_event_phase(Phase, state(Vars, Procs, Out, Files, Err, Classes, Self, UI, Cont),
                       state([var('__EVENT_PHASE__', Phase)|Vars1], Procs, Out, Files, Err, Classes, Self, UI, Cont)) :-
    exclude(is_event_phase_var, Vars, Vars1).

is_event_phase_var(var('__EVENT_PHASE__', _)).

get_event_phase(state(Vars, _, _, _, _, _, _, _, _), Phase) :-
    member(var('__EVENT_PHASE__', Phase), Vars), !.
get_event_phase(_, none).

%------------------------------------------------------------
% Error Messages
%------------------------------------------------------------

error_message(0, "").
error_message(2, "File not found").
error_message(5, "Access denied").
error_message(30, "Entry not found").
error_message(33, "Record not available").
error_message(35, "Record not found").
error_message(37, "File not open").
error_message(40, "Creates duplicate key").
error_message(47, "Invalid key").
error_message(52, "File already open").
error_message(89, "Record changed by another station").
error_message(90, "File system error").
error_message(_, "Unknown error").

%------------------------------------------------------------
% File I/O Helpers
%------------------------------------------------------------

%% open_file(+Name, +State, -FileState, -Code)
%  Code is 0, 2 (no such file) or 37 (not open).
open_file(Name, State, FileState, Code) :-
    ( get_file_state(Name, State, FileState0)
    -> FileState = FileState0,
       ( FileState = file_state(_, _, _, _, _, _, _, true) -> Code = 0 ; Code = 37 )
    ;  Code = 2
    ).

% Make the record at Pos the current one
current_record(Pos, FileName, file_state(FileName, P, K, F, Records, _, _, O), StateIn, StateOut) :-
    nth0(Pos, Records, Record),
    typed_buffer(file_state(FileName, P, K, F, Records, Record, Pos, O), NewFileState),
    set_file_state(FileName, NewFileState, StateIn, State1),
    set_error(0, State1, StateOut).

% Stored values may come from outside (CSV, database): convert the buffer to
% the declared field types. Records themselves keep the stored form.
typed_buffer(file_state(N, P, K, Fields, R, Buffer, Pos, O),
             file_state(N, P, K, Fields, R, Typed, Pos, O)) :-
    typed_values(Fields, Buffer, Typed).

typed_values([field(_, Type, Size)|Fs], [V|Vs], [T|Ts]) :- !,
    coerce(Type, Size, V, T),
    typed_values(Fs, Vs, Ts).
typed_values(_, _, []).

% A key reference is PRE:Key, or Key when the file has no prefix
% (Clarion also accepts the file's own label as the qualifier: Queue:By_Que_ID with PRE(QUE).)
file_key(Ref, file_state(FileName, Prefix, Keys, _, _, _, _, _), KeyName, KeyFields) :-
    (   parse_prefixed_name(Ref, Q, KeyName0), ( Q == Prefix ; upcase_atom(Q, QU), upcase_atom(FileName, QU) ) -> true
    ;   KeyName0 = Ref ),
    memberchk(key(KeyName0, KeyFields), Keys),
    KeyName = KeyName0.

find_key(Ref, State, FileName, KeyName, KeyFields) :-
    get_files(State, Files),
    member(FileState, Files),
    FileState = file_state(FileName, _, _, _, _, _, _, _),
    file_key(Ref, FileState, KeyName, KeyFields), !.

queue_field(Ref, FileName, file_state(_, Prefix, _, Fields, _, _, _, _), Field) :-
    parse_prefixed_name(Ref, Qualifier, Field),
    ( Qualifier == FileName ; Qualifier == Prefix ), !,
    memberchk(field(Field, _, _), Fields).

key_attributes(KeyName, Keys, Attrs) :-
    ( memberchk(key_attrs(KeyName, Attrs0), Keys) -> Attrs = Attrs0 ; Attrs = [] ).

% The buffer repeats a unique key of some record other than the one at Pos.
% A key is unique unless DUP; OPT ignores blank key values.
duplicate_key(file_state(_, Prefix, Keys, Fields, Records, Buffer, _, _), Pos) :-
    member(key_attrs(KeyName, Attrs), Keys),
    \+ memberchk(dup, Attrs),
    memberchk(key(KeyName, KeyFields), Keys),
    get_key_values(KeyFields, Prefix, Fields, Buffer, Values),
    \+ ( memberchk(opt, Attrs), forall(member(V, Values), blank_value(V)) ),
    nth0(Index, Records, Record),
    Index \== Pos,
    get_key_values(KeyFields, Prefix, Fields, Record, Others),
    same_values(Values, Others, Attrs), !.

blank_value(V) :- number(V), !, V =:= 0.
blank_value('$null$') :- !.
blank_value(V) :- clip_text(V, "").

%------------------------------------------------------------
% Sequential access
%------------------------------------------------------------
% Entries are KeyValues-Index, ordered by key values then record index.
% Record order is the same thing with no key values.

step_cursor(Direction, FileName, StateIn, StateOut) :-
    open_file(FileName, StateIn, FileState, Code),
    ( Code =\= 0
    -> set_error(Code, StateIn, StateOut)
    ;  get_cursor(FileName, StateIn, cursor(Key, At)),
       FileState = file_state(_, _, Keys, _, _, _, _, _),
       key_attributes(Key, Keys, Attrs),
       findall(Entry,
               ( cursor_entry(Key, FileState, Entry), beyond(Direction, At, Entry, Attrs) ),
               Entries),
       ( nearest(Direction, Entries, Attrs, Values-Index)
       -> current_record(Index, FileName, FileState, StateIn, State1),
          set_cursor(FileName, cursor(Key, at(Values, Index)), State1, StateOut)
       ;  set_error(33, StateIn, StateOut)
       )
    ).

cursor_entry(none, file_state(_, _, _, _, Records, _, _, _), []-Index) :- !,
    nth0(Index, Records, _).
cursor_entry(Key, file_state(_, Prefix, Keys, Fields, Records, _, _, _), Values-Index) :-
    memberchk(key(Key, KeyFields), Keys),
    nth0(Index, Records, Record),
    get_key_values(KeyFields, Prefix, Fields, Record, Values).

beyond(_, start, _, _).
beyond(next, from(Values), V-_, Attrs) :- compare_keys(O, V, Values, Attrs), O \== (<).
beyond(previous, from(Values), V-_, Attrs) :- compare_keys(O, V, Values, Attrs), O \== (>).
beyond(next, at(Values, Index), E, Attrs) :- compare_entries(>, E, Values-Index, Attrs).
beyond(previous, at(Values, Index), E, Attrs) :- compare_entries(<, E, Values-Index, Attrs).

compare_entries(Order, V1-I1, V2-I2, Attrs) :-
    compare_keys(O, V1, V2, Attrs),
    ( O == (=) -> compare(Order0, I1, I2) ; Order0 = O ),
    Order = Order0.

nearest(Direction, [E|Es], Attrs, Nearest) :-
    ( Direction == next -> Better = (<) ; Better = (>) ),
    foldl([X, Best0, Best]>>( compare_entries(Better, X, Best0, Attrs) -> Best = X ; Best = Best0 ),
          Es, E, Nearest).

% Records after the deleted one move down by one
cursor_after_delete(FileName, Pos, StateIn, StateOut) :-
    get_cursor(FileName, StateIn, cursor(Key, At)),
    ( At = at(Values, Index), Pos =< Index
    -> Index1 is Index - 1,
       set_cursor(FileName, cursor(Key, at(Values, Index1)), StateIn, StateOut)
    ;  StateOut = StateIn
    ).

%% storage_call(:Goal, -Code)
%  Code is 0 if Goal succeeds, or the code of a storage_error/1 it throws.
%  Fails if Goal fails.
storage_call(Goal, Code) :-
    catch((call(Goal), Code0 = 0), storage_error(Code0), true),
    Code = Code0.

%% finish_storage(+Code, +FileName, +NewFileState, +StateIn, -StateOut)
%  Keep the new file state only if the operation succeeded; set ERRORCODE().
finish_storage(0, FileName, NewFileState, StateIn, StateOut) :- !,
    set_file_state(FileName, NewFileState, StateIn, State1),
    set_error(0, State1, StateOut).
finish_storage(Code, _, _, StateIn, StateOut) :-
    set_error(Code, StateIn, StateOut).

get_key_values([], _, _, _, []).
get_key_values([KeyFieldRef|Rest], Prefix, Fields, Buffer, [Value|Values]) :-
    ( parse_prefixed_name(KeyFieldRef, Prefix, FieldName)
    -> true
    ; FieldName = KeyFieldRef
    ),
    nth0(Index, Fields, field(FieldName, _, _)),
    nth0(Index, Buffer, Value),
    get_key_values(Rest, Prefix, Fields, Buffer, Values).

find_record_by_key(KeyFields, Prefix, Fields, SearchValues, [Record|_], Pos, Record, Pos) :-
    get_key_values(KeyFields, Prefix, Fields, Record, RecordValues),
    SearchValues = RecordValues, !.
find_record_by_key(KeyFields, Prefix, Fields, SearchValues, [_|Rest], Pos, FoundRecord, FoundPos) :-
    NextPos is Pos + 1,
    find_record_by_key(KeyFields, Prefix, Fields, SearchValues, Rest, NextPos, FoundRecord, FoundPos).

delete_nth0(0, [_|T], T) :- !.
delete_nth0(N, [H|T], [H|R]) :-
    N > 0,
    N1 is N - 1,
    delete_nth0(N1, T, R).

date_part(A, State, Part, R) :-
    eval_expr(A, State, V), Days is integer(V),
    ( Days =< 0 -> R = 0
    ; days_date(Days, date(Y, M, D)),
      ( Part == year -> R = Y ; Part == month -> R = M ; R = D ) ).

% The variable holding a list control's selection: __CHOICE__Name, found ignoring case
% (control names ignore case, as all Clarion names do), or made with this spelling
choice_key(Name, State, Key) :-
    atom_concat('__CHOICE__', Name, Key0), upcase_atom(Key0, U), get_vars(State, Vars),
    (   memberchk(var(Key0, _), Vars) -> Key = Key0
    ;   member(var(K, _), Vars), atom(K), upcase_atom(K, U) -> Key = K
    ;   Key = Key0
    ).
