%============================================================
% clarion_overlay.pl - Storage laid OVER the bytes of a STRING
%
% Name BYTE,DIM(n),OVER(S) and a GROUP,DIM(n),OVER(S) inside a record have
% no storage of their own: their elements are read from and written to the
% bytes of S. The variable's value is an overlay marker:
%
%   overlay(Base, Offset, ElemSize, Dim, Layout)
%     Base     - name of the STRING (as written: PRE:Field or a label)
%     Offset   - byte offset of element 1 in Base
%     ElemSize - bytes in one element
%     Dim      - number of elements
%     Layout   - scalar(Type) or fields([f(Name, Type, Offset), ...])
%
% Types are parser type terms (byte, short, long, pdecimal(7,2), string(10)...).
% Byte formats: integers little-endian two's complement; REAL/SREAL IEEE 754
% little-endian; PDECIMAL packed BCD with the sign in the last nibble (F +,
% D -); DECIMAL packed BCD with the sign in the first nibble (0 +, F -);
% STRING space padded, CSTRING NUL terminated, PSTRING length-prefixed.
% These follow the Clarion documentation; they are not checked against the
% compiler.
%============================================================

:- module(clarion_overlay, [
    overlay_layout/3,     % +SubFields, -Layout, -ElemSize
    type_byte_size/2,     % +Type, -Bytes
    overlay_read/5,       % +Marker, +BaseText, +Index, +Field (none for scalar), -Value
    overlay_write/6,      % +Marker, +BaseText0, +Index, +Field, +Value, -BaseText
    overlay_clear/4,      % +Marker, +BaseText0, +Index (all for every element), -BaseText
    encode_value/3,       % +Type, +Value, -Codes
    decode_value/3        % +Type, +Codes, -Value
]).

:- use_module(library(lists)).
:- use_module(library(apply)).

%------------------------------------------------------------
% Layout
%------------------------------------------------------------

overlay_layout(SubFields, fields(Layout), Size) :-
    layout_fields(SubFields, 0, Layout, Size).

layout_fields([], Off, [], Off).
layout_fields([F|Fs], Off0, Layout, Off) :-
    (   layout_field(F, Name, Type)
    ->  type_byte_size(Type, B), Off1 is Off0 + B,
        Layout = [f(Name, Type, Off0)|Rest]
    ;   F = group(_, _, Sub)
    ->  layout_fields(Sub, Off0, SubLayout, Off1), append(SubLayout, Rest, Layout)
    ;   throw(error(overlay_field(F), context(overlay_layout/3, 'This field cannot be laid over bytes')))
    ),
    layout_fields(Fs, Off1, Rest, Off).

layout_field(field(N, T), N, T).
layout_field(field(N, T, _), N, T).
layout_field(field_init(N, T, _), N, T).

type_byte_size(T, B) :-
    atom(T), memberchk(T-B, [byte-1, short-2, ushort-2, long-4, ulong-4, signed-4, unsigned-4,
                              real-8, sreal-4, date-4, time-4]), !.
type_byte_size(T, B) :-
    compound(T), T =.. [F, N|_], integer(N),
    ( memberchk(F, [string, cstring, pstring]) -> B = N
    ; memberchk(F, [decimal, pdecimal]) -> B is N // 2 + 1 ), !.
type_byte_size(T, _) :-
    throw(error(overlay_type(T), context(type_byte_size/2, 'Size of this type in bytes is not known'))).

%------------------------------------------------------------
% Element access
%------------------------------------------------------------

overlay_read(Marker, Text, Index, Field, Value) :-
    element_slot(Marker, Index, Field, Type, Start, Len),
    base_codes(Marker, Text, Codes),
    sublist_codes(Codes, Start, Len, Bytes),
    decode_value(Type, Bytes, Value).

overlay_write(Marker, Text0, Index, Field, Value, Text) :-
    element_slot(Marker, Index, Field, Type, Start, Len),
    encode_value(Type, Value, Bytes), length(Bytes, Len),
    base_codes(Marker, Text0, Codes0),
    splice_codes(Codes0, Start, Bytes, Codes),
    string_codes(Text, Codes).

% Numbers to 0, strings to spaces, field by field
overlay_clear(Marker, Text0, all, Text) :- !,
    Marker = overlay(_, _, _, Dim, _),
    numlist_or_empty(1, Dim, Is),
    foldl(clear_element(Marker), Is, Text0, Text).
overlay_clear(Marker, Text0, Index, Text) :-
    clear_element(Marker, Index, Text0, Text).

clear_element(Marker, Index, Text0, Text) :-
    Marker = overlay(_, _, _, _, Layout),
    (   Layout = scalar(Type)
    ->  clear_value(Type, V), overlay_write(Marker, Text0, Index, none, V, Text)
    ;   Layout = fields(Fs),
        foldl(clear_field(Marker, Index), Fs, Text0, Text)
    ).

clear_field(Marker, Index, f(N, Type, _), Text0, Text) :-
    clear_value(Type, V), overlay_write(Marker, Text0, Index, N, V, Text).

numlist_or_empty(L, H, Is) :- ( H >= L -> numlist(L, H, Is) ; Is = [] ).

clear_value(T, "") :- compound(T), functor(T, F, _), memberchk(F, [string, cstring, pstring]), !.
clear_value(_, 0).

% Type, start (0-based) and length of element Index, or of its field Field
element_slot(overlay(Base, Off, ESize, Dim, Layout), Index, Field, Type, Start, Len) :-
    (   integer(Index), Index >= 1, Index =< Dim -> true
    ;   throw(error(index_out_of_range(Base, Index), context(overlay, 'Index is outside the DIM of the overlay')))
    ),
    ElemStart is Off + (Index - 1) * ESize,
    (   Layout = scalar(Type), Field == none
    ->  Start = ElemStart, Len = ESize
    ;   Layout = fields(Fs), Field \== none, upcase_atom(Field, U),
        member(f(N, Type, FOff), Fs), upcase_atom(N, U)
    ->  Start is ElemStart + FOff, type_byte_size(Type, Len)
    ;   throw(error(no_overlay_field(Base, Field), context(overlay, 'Not a field of the overlay element')))
    ).

% The base text as byte codes, padded with spaces to cover every element
base_codes(overlay(_, Off, ESize, Dim, _), Text, Codes) :-
    ( string(Text) -> string_codes(Text, C0) ; atom(Text) -> atom_codes(Text, C0) ; C0 = [] ),
    Need is Off + ESize * Dim,
    length(C0, L),
    ( L >= Need -> Codes = C0 ; Pad is Need - L, length(Sp, Pad), maplist(=(0' ), Sp), append(C0, Sp, Codes) ).

sublist_codes(Codes, Start, Len, Sub) :-
    length(Pre, Start), append(Pre, Rest, Codes), length(Sub, Len), append(Sub, _, Rest).

splice_codes(Codes0, Start, Bytes, Codes) :-
    length(Pre, Start), append(Pre, Rest0, Codes0),
    length(Bytes, Len), length(Old, Len), append(Old, Tail, Rest0),
    append([Pre, Bytes, Tail], Codes).

%------------------------------------------------------------
% Encoding
%------------------------------------------------------------

encode_value(T, V, Codes) :- int_type(T, Bytes, _), !,
    to_num(V, N0), N is truncate(N0),
    Mod is 1 << (8 * Bytes), U is N mod Mod,
    le_bytes(Bytes, U, Codes).
encode_value(real, V, Codes) :- !, to_num(V, N), ieee_bits(N, 11, 52, Bits), le_bytes(8, Bits, Codes).
encode_value(sreal, V, Codes) :- !, to_num(V, N), ieee_bits(N, 8, 23, Bits), le_bytes(4, Bits, Codes).
encode_value(T, V, Codes) :- T =.. [F, Digits, Places], memberchk(F, [pdecimal, decimal]), !,
    to_num(V, N),
    Bytes is Digits // 2 + 1, NDig is 2 * Bytes - 1,
    Scaled is abs(round(N * 10 ** Places)) mod (10 ** NDig),
    digits_of(NDig, Scaled, Ds),
    (   F == pdecimal
    ->  ( N < 0, Scaled > 0 -> S = 0xD ; S = 0xF ), append(Ds, [S], Nibs)
    ;   ( N < 0, Scaled > 0 -> S = 0xF ; S = 0x0 ), Nibs = [S|Ds]
    ),
    nibble_bytes(Nibs, Codes).
encode_value(T, V, Codes) :- T =.. [F, D], memberchk(F, [pdecimal, decimal]), !,
    T1 =.. [F, D, 0], encode_value(T1, V, Codes).
encode_value(string(N), V, Codes) :- !,
    text_codes(V, C0), fit_codes(N, 0' , C0, Codes).
encode_value(cstring(N), V, Codes) :- !,
    text_codes(V, C0), Max is N - 1, take_codes(Max, C0, C1), fit_codes(N, 0, C1, Codes).
encode_value(pstring(N), V, Codes) :- !,
    text_codes(V, C0), Max is min(N - 1, 255), take_codes(Max, C0, C1), length(C1, L),
    fit_codes(N, 0' , [L|C1], Codes).
encode_value(T, _, _) :-
    throw(error(overlay_type(T), context(encode_value/3, 'Cannot write this type over bytes'))).

decode_value(T, Codes, V) :- int_type(T, Bytes, Signed), !,
    le_value(Codes, U),
    ( Signed == signed, U >= 1 << (8 * Bytes - 1) -> V is U - (1 << (8 * Bytes)) ; V = U ).
decode_value(real, Codes, V) :- !, le_value(Codes, Bits), ieee_value(Bits, 11, 52, V).
decode_value(sreal, Codes, V) :- !, le_value(Codes, Bits), ieee_value(Bits, 8, 23, V).
decode_value(T, Codes, V) :- T =.. [F, _, Places], memberchk(F, [pdecimal, decimal]), !,
    byte_nibbles(Codes, Nibs),
    (   F == pdecimal -> append(Ds, [S], Nibs), Neg = ( S =:= 0xD ; S =:= 0xB )
    ;   Nibs = [S|Ds], Neg = ( S =\= 0 )
    ),
    foldl([D, A0, A]>>(A is A0 * 10 + D), Ds, 0, Int),
    ( call(Neg) -> SInt is -Int ; SInt = Int ),
    ( SInt mod (10 ** Places) =:= 0 -> V is SInt // (10 ** Places) ; V is SInt / 10 ** Places ).
decode_value(T, Codes, V) :- T =.. [F, D], memberchk(F, [pdecimal, decimal]), !,
    T1 =.. [F, D, 0], decode_value(T1, Codes, V).
decode_value(string(_), Codes, V) :- !, string_codes(V, Codes).
decode_value(cstring(_), Codes, V) :- !,
    ( append(C, [0|_], Codes) -> true ; C = Codes ), string_codes(V, C).
decode_value(pstring(_), [L|Codes], V) :- !,
    length(Codes, Max), N is min(L, Max), length(C, N), append(C, _, Codes), string_codes(V, C).
decode_value(T, _, _) :-
    throw(error(overlay_type(T), context(decode_value/3, 'Cannot read this type from bytes'))).

int_type(byte, 1, unsigned).
int_type(short, 2, signed).
int_type(ushort, 2, unsigned).
int_type(long, 4, signed).
int_type(signed, 4, signed).
int_type(ulong, 4, unsigned).
int_type(unsigned, 4, unsigned).
int_type(date, 4, signed).
int_type(time, 4, signed).

le_bytes(0, _, []) :- !.
le_bytes(N, U, [B|Bs]) :- B is U /\ 0xFF, U1 is U >> 8, N1 is N - 1, le_bytes(N1, U1, Bs).

le_value(Codes, U) :- foldl([B, I-A0, I1-A]>>(A is A0 + (B << (8 * I)), I1 is I + 1), Codes, 0-0, _-U).

digits_of(N, Int, Ds) :- format(atom(A), '~`0t~d~*|', [Int, N]), atom_codes(A, Cs), maplist([C, D]>>(D is C - 0'0), Cs, Ds).

nibble_bytes([], []).
nibble_bytes([H, L|Ns], [B|Bs]) :- B is (H << 4) \/ L, nibble_bytes(Ns, Bs).

byte_nibbles([], []).
byte_nibbles([B|Bs], [H, L|Ns]) :- H is B >> 4, L is B /\ 0xF, byte_nibbles(Bs, Ns).

% IEEE 754 bits of a number (normal numbers and zero; tiny values become zero)
ieee_bits(N, EBits, MBits, Bits) :-
    F is float(N),
    ( F < 0 -> Sign = 1 ; Sign = 0 ),
    A is abs(F),
    Bias is (1 << (EBits - 1)) - 1,
    (   A =:= 0.0
    ->  E = 0, M = 0
    ;   E0 is floor(log(A) / log(2)),
        normalise(A, E0, E1),
        M0 is round((A / 2.0 ** E1 - 1.0) * (1 << MBits)),
        ( M0 >= 1 << MBits -> E2 is E1 + 1, M = 0 ; E2 = E1, M = M0 ),
        E3 is E2 + Bias,
        ( E3 =< 0 -> E = 0, M = 0 ; E = E3 )
    ),
    Bits is (Sign << (EBits + MBits)) \/ (E << MBits) \/ M.

normalise(A, E0, E) :-
    ( A / 2.0 ** E0 >= 2.0 -> E1 is E0 + 1, normalise(A, E1, E)
    ; A / 2.0 ** E0 < 1.0 -> E1 is E0 - 1, normalise(A, E1, E)
    ; E = E0 ).

ieee_value(Bits, EBits, MBits, V) :-
    Sign is Bits >> (EBits + MBits),
    E is (Bits >> MBits) /\ ((1 << EBits) - 1),
    M is Bits /\ ((1 << MBits) - 1),
    Bias is (1 << (EBits - 1)) - 1,
    (   E =:= 0 -> A = 0.0
    ;   A is (1.0 + M / (1 << MBits)) * 2.0 ** (E - Bias)
    ),
    ( Sign =:= 1 -> V is -A ; V = A ).

%------------------------------------------------------------
% Values
%------------------------------------------------------------

to_num(V, N) :- number(V), !, N = V.
to_num(V, N) :- ( string(V) ; atom(V) ), catch(number_string(N0, V), _, fail), !, N = N0.
to_num(_, 0).

text_codes(V, Cs) :- string(V), !, string_codes(V, Cs).
text_codes(V, Cs) :- atom(V), !, atom_codes(V, Cs).
text_codes(V, Cs) :- number(V), !, number_codes(V, Cs).
text_codes(_, []).

take_codes(N, Cs, Take) :- length(Cs, L), ( L =< N -> Take = Cs ; length(Take, N), append(Take, _, Cs) ).

fit_codes(N, Pad, C0, Codes) :-
    take_codes(N, C0, C1), length(C1, L), P is N - L,
    length(Ps, P), maplist(=(Pad), Ps), append(C1, Ps, Codes).
