% clarion_parser.pl — DCG grammar for Clarion syntax → AST
%
% Parses Clarion .clw source text into an AST suitable for
% interpretation by clarion_simulator.pl.

:- module(clarion_parser, [
    parse_clarion/2,
    parse_clarion/3,
    program//1,
    is_keyword/1,
    is_builtin_type/1
]).

:- set_prolog_flag(double_quotes, codes).
:- use_module(library(option), [option/3]).
:- use_module(library(occurs), [sub_term/2]).
:- use_module(library(apply), [foldl/4]).
:- use_module(library(yall)).
:- use_module(clarion_overlay, [overlay_layout/3, type_byte_size/2]).

:- use_module(library(dcg/basics), [string_without//2]).
:- use_module(clarion_preproc, [preprocess_codes/4]).
:- discontiguous top_decl_item//1.
:- discontiguous statement//1.

%% ==========================================================================
%% Generic DCG combinators
%% ==========================================================================

:- meta_predicate star(3, -, ?, ?).
:- meta_predicate comma_list(3, -, ?, ?).
:- meta_predicate comma_attrs(3, -, ?, ?).

%% star(+Goal, -List)// — zero or more Goal, whitespace-separated
star(Goal, [X|Xs]) --> call(Goal, X), !, ws, star(Goal, Xs).
star(_, []) --> [].

%% comma_list(+Goal, -List)// — comma-separated list (zero or more)
comma_list(Goal, [X|Xs]) --> call(Goal, X), ws, comma_list_rest(Goal, Xs).
comma_list(_, []) --> [].

comma_list_rest(Goal, [X|Xs]) --> ",", ws, call(Goal, X), ws, comma_list_rest(Goal, Xs).
comma_list_rest(_, []) --> [].

%% comma_attrs(+Goal, -List)// — comma-prefixed attribute list
comma_attrs(Goal, [A|As]) --> ",", ws, call(Goal, A), !, ws, comma_attrs(Goal, As).
comma_attrs(_, []) --> [].

%% ==========================================================================
%% AST definition
%% ==========================================================================
%
%   program(Files, Groups, Globals, MapEntries, Procedures)
%
%   File declarations:
%     file(Name, Prefix, Attrs, Fields)
%
%   Group declarations:
%     group(Name, Prefix, Fields)
%
%   Global variables:
%     global(Name, Type, InitVal)
%
%   Map entries:
%     map_entry(Name, Params, RetType, Attrs)
%     module_entry(ModName, Entries)
%
%   Procedures:
%     procedure(Name, Params, ReturnType, Locals, Body)
%       Locals = [local(Name, Type, InitVal), ...]
%
%   Types: long, cstring(Size)
%
%   Statements: return(Expr), assign(Var, Expr), if(Cond, Then, Else),
%               loop(Body), loop_for(Var, Start, End, Body),
%               case(Expr, Ofs, Else), break
%
%   Expressions: lit(N), var(Name), array_ref(Name, Index),
%                add(A,B), sub(A,B), mul(A,B), div(A,B),
%                eq(A,B), neq(A,B), lt(A,B), lte(A,B), gt(A,B), gte(A,B),
%                call(Name, Args)

%% ==========================================================================
%% Entry point
%% ==========================================================================

parse_clarion(Source, AST) :-
    parse_clarion(Source, AST, []).

% parse_clarion(+Source, -AST, +Options)
%   Options: defines(Pairs) — Name=Value pairs for COMPILE/OMIT conditions
%            (undefined names are 0).
%            include_dirs(Dirs) — directories searched for INCLUDE('file'); a
%            found file is inlined (see clarion_preproc.pl).
parse_clarion(Source, AST, Options) :-
    ( atom(Source) -> atom_codes(Source, Codes0)
    ; string_to_list(Source, Codes0)
    ),
    option(defines(Defines), Options, []),
    option(include_dirs(IncDirs), Options, []),
    preprocess_codes(Codes0, Defines, IncDirs, Codes),
    phrase(program(AST000), Codes),
    strip_named(AST000, AST00),
    resolve_type_aliases(AST00, AST0),
    resolve_constants(AST0, AST1a),
    expand_dim_fields(AST1a, AST1),
    resolve_types(AST1, AST2),
    resolve_overlays(AST2, AST).

decl_bytes(global(N, T, _), N, B) :- type_size_bytes(T, B).
decl_bytes(local(N, T, _), N, B) :- type_size_bytes(T, B).
decl_bytes(field(N, T), N, B) :- type_size_bytes(T, B).
decl_bytes(field(N, T, _), N, B) :- type_size_bytes(T, B).
decl_bytes(array(N, T, Sz), N, B) :- integer(Sz), type_size_bytes(T, E), B is E * Sz.
decl_bytes(dim_field(N, T, Sz, _), N, B) :- integer(Sz), type_size_bytes(T, E), B is E * Sz.
% SIZE(PRE:Record) of a FILE: the sum of its fields (overlays take no bytes)
decl_bytes(file(_, P, _, Fs), QN, B) :- atom(P), is_list(Fs), fields_bytes(Fs, B), atom_concat(P, ':Record', QN).
% A field of a FILE or GROUP with a prefix, as PRE:Field
decl_bytes(file(_, P, _, Fs), QN, B) :- prefixed_field_bytes(P, Fs, QN, B).
decl_bytes(group(_, P, Fs), QN, B) :- atom(P), P \== none, prefixed_field_bytes(P, Fs, QN, B).

fields_bytes(Fs, B) :- foldl(field_bytes, Fs, 0, B).
field_bytes(F, B0, B) :-
    (   F = named(G, _) -> field_bytes(G, B0, B)
    ;   F = field(_, T) -> type_size_bytes(T, E), B is B0 + E
    ;   F = field_init(_, T, _) -> type_size_bytes(T, E), B is B0 + E
    ;   F = dim_field(_, T, D, none) -> integer(D), type_size_bytes(T, E), B is B0 + E * D
    ;   F = dim_field(_, _, _, _) -> B = B0
    ;   F = overlay_group(_, _, _, _) -> B = B0
    ;   F = group(_, _, Sub) -> is_list(Sub), fields_bytes(Sub, S), B is B0 + S
    ).

prefixed_field_bytes(P, Fs, QN, B) :-
    is_list(Fs), member(F, Fs),
    (   decl_bytes(F, N, B) -> atomic_list_concat([P, ':', N], QN)
    ;   F = group(_, none, Sub) -> prefixed_field_bytes(P, Sub, QN, B)
    ).

type_size_bytes(T, B) :- atom(T), memberchk(T-B, [byte-1, short-2, ushort-2, long-4, ulong-4, signed-4, unsigned-4,
                                                   real-8, sreal-4, date-4, time-4]), !.
type_size_bytes(T, B) :- compound(T), T =.. [F, N|_], integer(N),
    ( memberchk(F, [string, cstring, pstring, bytes]) -> B = N
    ; memberchk(F, [decimal, pdecimal]) -> B is N // 2 + 1 ).

%% ==========================================================================
%% Overlays
%% ==========================================================================
% A GROUP,DIM(n),OVER(x) in a record and an array declared OVER(x) take no
% storage: they become overlay_decl(Name, Marker) (see clarion_overlay.pl),
% declared next to the structure they belong to. A FILE's overlays become
% globals. An overlay in a structure with PRE(P) is P:Name over P:x; without
% a prefix, Label:Name over Label:x.

resolve_overlays(program(Files0, Groups0, Globals0, Map, Procs0), program(Files, Groups, Globals, Map, Procs)) :-
    findall(Key-Ovs, ( sub_term(T, program(Files0, Groups0, Globals0, Map, Procs0)), likeable_overlays(T, Key, Ovs) ), Table),
    b_setval(clarion_like_overlays, Table),
    overlay_decls(Files0, Files1),
    overlay_decls(Groups0, Groups1),
    overlay_decls(Globals0, Globals1),
    partition(is_overlay_decl, Files1, FOvs, Files),
    partition(is_overlay_decl, Groups1, GOvs, Groups),
    append([Globals1, FOvs, GOvs], Globals),
    overlay_term(Procs0, Procs).

is_overlay_decl(overlay_decl(_, _)).

% A declaration list: each structure is followed by the overlays taken out of it
overlay_decls([], []).
overlay_decls([D0|Ds0], Out) :-
    (   strip_overlays(D0, D, Ovs) -> true
    ;   like_overlays(D0, Ovs) -> D = D0
    ;   D0 = over_array(N, T, Size, Base)
    ->  type_byte_size(T, B), D = overlay_decl(N, overlay(Base, 0, B, Size, scalar(T))), Ovs = []
    ;   overlay_term(D0, D), Ovs = []
    ),
    overlay_decls(Ds0, Rest),
    append([D|Ovs], Rest, Out).

overlay_term(T, T) :- \+ compound(T), !.
overlay_term(L0, L) :- is_list(L0), !, overlay_decls(L0, L).
overlay_term(T0, T) :- T0 =.. [F|As0], maplist(overlay_term, As0, As), T =.. [F|As].

strip_overlays(file(N, P, A, Fs0), file(N, P, A, Fs), Ovs) :- strip_fields(Fs0, N, P, Fs, Ovs).
strip_overlays(group(N, P, Fs0), group(N, P, Fs), Ovs) :- is_list(Fs0), strip_fields(Fs0, N, P, Fs, Ovs).
strip_overlays(queue(N, Fs0), queue(N, Fs), Ovs) :- is_list(Fs0), strip_fields(Fs0, N, none, Fs, Ovs).
strip_overlays(queue(N, P, Fs0), queue(N, P, Fs), Ovs) :- is_list(Fs0), strip_fields(Fs0, N, P, Fs, Ovs).

strip_fields(Fs0, Label, P, Fs, Ovs) :-
    ( nb_current(clarion_overlay_siblings, Old) -> true ; Old = [] ),
    b_setval(clarion_overlay_siblings, Fs0),
    strip_fields_(Fs0, Label, P, Fs, Ovs),
    b_setval(clarion_overlay_siblings, Old).

strip_fields_([], _, _, [], []).
strip_fields_([F|Fs0], Label, P, Fs, Ovs) :-
    (   F = overlay_group(N, Over, Dim, Sub)
    ->  overlay_layout(Sub, Layout, Size),
        overlay_fits(Label, P, N, Over, Size, Dim),
        qualify(Label, P, N, QN), qualify(Label, P, Over, QOver),
        Ovs = [overlay_decl(QN, overlay(QOver, 0, Size, Dim, Layout))|Ovs1], Fs = Fs1
    ;   F = overlay_field(N, T, Dim, Over)
    ->  clarion_overlay:type_byte_size(T, Size),
        overlay_fits(Label, P, N, Over, Size, Dim),
        qualify(Label, P, N, QN), qualify(Label, P, Over, QOver),
        Ovs = [overlay_decl(QN, overlay(QOver, 0, Size, Dim, scalar(T)))|Ovs1], Fs = Fs1
    ;   F = group(GN, GP, Sub0)
    ->  strip_fields(Sub0, Label, P, Sub, SubOvs),
        Fs = [group(GN, GP, Sub)|Fs1], append(SubOvs, Ovs1, Ovs)
    ;   Fs = [F|Fs1], Ovs = Ovs1
    ),
    strip_fields_(Fs0, Label, P, Fs1, Ovs1).

% The base is declared before the overlay; when it is a STRING in the same list,
% the overlay must fit in it
overlay_fits(Label, P, N, Over, Size, Dim) :-
    nb_current(clarion_overlay_siblings, Sibs), upcase_atom(Over, U),
    member(field(B, string(Len)), Sibs), upcase_atom(B, U), integer(Len), !,
    Need is Size * Dim,
    (   Need =< Len -> true
    ;   qualify(Label, P, N, QN),
        throw(error(overlay_too_big(QN, Need, Len), context(parse_clarion/2, 'The overlay needs more bytes than the STRING it is OVER')))
    ).
overlay_fits(_, _, _, _, _, _).

% Name LIKE(PRE:Record)[,PRE(P)] / LIKE(Group): the overlays of the referenced
% structure, as P:Name over P:x (Name:Name over Name:x without a PRE)
like_overlays(like(Name, Ref, Attrs), Ovs) :- like_overlays_(Name, Ref, Attrs, Ovs).
like_overlays(global(Name, like(Ref, Attrs), _), Ovs) :- like_overlays_(Name, Ref, Attrs, Ovs).

like_overlays_(Name, Ref, Attrs, Ovs) :-
    nb_current(clarion_like_overlays, Table), upcase_atom(Ref, U),
    member(K-Src, Table), upcase_atom(K, U), !,
    ( memberchk(pre(P), Attrs), P \== none -> true ; P = none ),
    findall(overlay_decl(QN, overlay(QB, 0, Size, Dim, Layout)),
            ( member(ov(N, Over, Size, Dim, Layout), Src), qualify(Name, P, N, QN), qualify(Name, P, Over, QB) ),
            Ovs).

% Overlays a LIKE can copy, keyed as LIKE names them
likeable_overlays(file(N, P, _, Fs), Key, Ovs) :- is_list(Fs), field_overlays(Fs, Ovs), Ovs \== [],
    ( atom_concat(P, ':Record', Key) ; atom_concat(N, ':Record', Key) ).
likeable_overlays(group(N, _, Fs), N, Ovs) :- is_list(Fs), field_overlays(Fs, Ovs), Ovs \== [].

field_overlays(Fs, Ovs) :-
    findall(O, ( member(F, Fs), field_overlay(F, O) ), Ovs0), append(Ovs0, Ovs).
field_overlay(overlay_group(N, Over, Dim, Sub), [ov(N, Over, Size, Dim, Layout)]) :- overlay_layout(Sub, Layout, Size).
field_overlay(group(_, _, Sub), Ovs) :- is_list(Sub), field_overlays(Sub, Ovs).
field_overlay(overlay_field(N, T, Dim, Over), [ov(N, Over, Size, Dim, scalar(T))]) :- clarion_overlay:type_byte_size(T, Size).

qualify(Label, P, N, QN) :- ( P == none -> atomic_list_concat([Label, ':', N], QN) ; atomic_list_concat([P, ':', N], QN) ).

%% ==========================================================================
%% Arrays in a FILE, GROUP or QUEUE: Name Type,DIM(n)[,OVER(x)]
%% ==========================================================================
% Each becomes an overlay_field, a scalar overlay resolved by resolve_overlays/2. Without
% OVER the elements need bytes of their own: a hidden field Name$dim before the array, a
% STRING for text elements and otherwise BYTES, which starts and CLEARs to zero bytes.
expand_dim_fields(AST0, AST) :-
    findall(Q-T, scalar_decl(AST0, Q, T), Scalars),
    b_setval(clarion_scalar_decls, Scalars),
    expand_dims(AST0, AST).

expand_dims(T, T) :- \+ compound(T), !.
expand_dims(L0, L) :- is_list(L0), !, expand_dim_list(L0, L).
expand_dims(T0, T) :- T0 =.. [F|As0], maplist(expand_dims, As0, As), T =.. [F|As].

% Declarations a LIKE(x),DIM(n) field may name: PRE:Field of a FILE or GROUP, and globals
scalar_decl(program(Files, Groups, Globals, _, _), Q, T) :-
    (   member(file(_, P, _, Fs), Files), atom(P)
    ;   member(D, Groups), ( D = group(_, P, Fs) ; D = queue(_, P, Fs) ), atom(P), P \== none
    ;   member(D, Globals), ( D = group(_, P, Fs) ; D = queue(_, P, Fs) ), atom(P), P \== none
    ),
    is_list(Fs), sub_term(F, Fs), compound(F),
    ( F = field(N, T) ; F = named(field(N, T), _) ; F = dim_field(N, T, _, _) ), \+ T = like(_, _), \+ T = alias_ref(_),
    atomic_list_concat([P, ':', N], Q).
scalar_decl(program(_, _, Globals, _, _), N, T) :- member(global(N, T, _), Globals), \+ T = like(_, _).

expand_dim_list([], []).
expand_dim_list([dim_field(N, T, D, O)|Fs0], Out) :- !,
    (   integer(D) -> true
    ;   throw(error(dim_field(N, D), context(parse_clarion/2, 'An array in a structure needs one constant size')))
    ),
    (   O \== none
    ->  Out = [overlay_field(N, T, D, O)|Fs]
    ;   clarion_overlay:type_byte_size(T, E), Len is E * D, atom_concat(N, '$dim', H),
        ( T =.. [F|_], memberchk(F, [string, cstring, pstring]) -> BT = string(Len) ; BT = bytes(Len) ),
        Out = [field(H, BT), overlay_field(N, T, D, H)|Fs]
    ),
    expand_dim_list(Fs0, Fs).
expand_dim_list([field(N, like(Ref, As))|Fs0], Out) :-
    memberchk(dim(D), As), !,
    nb_getval(clarion_scalar_decls, Scalars), upcase_atom(Ref, U),
    (   member(R-T, Scalars), upcase_atom(R, U) -> true
    ;   throw(error(like_dim(N, Ref), context(parse_clarion/2, 'LIKE with DIM in a structure needs a field of known type')))
    ),
    ( memberchk(over(O), As) -> true ; O = none ),
    expand_dim_list([dim_field(N, T, D, O)|Fs0], Out).
expand_dim_list([F0|Fs0], [F|Fs]) :- expand_dims(F0, F), expand_dim_list(Fs0, Fs).

%% ==========================================================================
%% Type aliases: Name EQUATE(Type). A variable, local or field declared with Name has Type.
%% ==========================================================================
resolve_type_aliases(AST0, AST) :-
    findall(U-T, ( sub_term(E, AST0), compound(E), E = equate(N, type_alias(T)), upcase_atom(N, U) ), Direct),
    findall(U-M, ( sub_term(E, AST0), compound(E), E = equate(N, const(var(M0))), atom(M0),
                   upcase_atom(N, U), upcase_atom(M0, M) ), Names),
    chained_aliases(Names, Direct, Aliases),
    alias_rewrite(AST0, Aliases, AST).
% HWND EQUATE(HANDLE), where HANDLE EQUATE(LONG): an alias of an alias is one too
chained_aliases(Names, Known, All) :-
    select(U-M, Names, Rest), memberchk(M-T, Known), !,
    chained_aliases(Rest, [U-T|Known], All).
chained_aliases(_, All, All).
alias_rewrite(T, _, T) :- \+ compound(T), !.
alias_rewrite(equate(N, const(var(_))), Al, equate(N, type_alias(T))) :- alias_type(N, Al, T), !.
alias_rewrite(global_instance(X, C), Al, global(X, T, 0)) :- alias_type(C, Al, T), !.
alias_rewrite(instance_var(X, C), Al, local(X, T, 0)) :- alias_type(C, Al, T), !.
alias_rewrite(field(X, alias_ref(C)), Al, field(X, T)) :- !,
    ( alias_type(C, Al, T) -> true
    ; throw(error(unknown_type(C), context(parse_clarion/2, 'Field type is not a type or a type EQUATE'))) ).
alias_rewrite(T0, Al, T) :- T0 =.. [F|As0], maplist([A0, A]>>alias_rewrite(A0, Al, A), As0, As), T =.. [F|As].
alias_type(C, Al, T) :- atom(C), upcase_atom(C, U), memberchk(U-T, Al).

%% ==========================================================================
%% GROUP/QUEUE types
%% ==========================================================================
% A GROUP or QUEUE declared ,TYPE is a layout: QUEUE(T) and GROUP(T) start with
% T's fields, and a label declared with T as its type (ItemQ  ItemQType)
% is a QUEUE (T a queue type) or a group LIKE(T). Types may be used before
% they are declared, and anywhere (globals, locals, routine DATA).

resolve_types(AST0, AST) :-
    findall(N-K-Fs, ( sub_term(T, AST0), type_struct(T, N, K, Fs0), memberchk(type_decl, Fs0),
                      exclude(==(type_decl), Fs0, Fs) ), Types),
    findall(Ref-Fs, ( sub_term(T, AST0), likeable(T, Ref, Fs) ), Likes),
    b_setval(clarion_like_targets, Likes),
    rewrite_types(AST0, Types, AST1),
    findall(N-Ds, ( sub_term(T, AST1), array_dims(T, N, Ds) ), Dims),
    rewrite_dims(AST1, Dims, AST).

% Arrays and their dimensions. DIM(a,b) is stored flat, a*b elements, row-major:
% A[i,j] is element (i-1)*b + j. MAXIMUM(A, n) is a constant, the n-th dimension.
array_dims(array(N, _, dims(Ds)), N, Ds) :- !.
array_dims(array(N, _, Sz), N, [Sz]) :- integer(Sz).

rewrite_dims(T, _, T) :- \+ compound(T), !.
rewrite_dims(array(N, Ty, dims(Ds)), _, array(N, Ty, Sz)) :- !, foldl([D, P0, P]>>(P is P0 * D), Ds, 1, Sz).
rewrite_dims(array_ref(N, multi(Is0)), Dims, array_ref(N, Index)) :- !,
    rewrite_dims_list(Is0, Dims, Is),
    ( dims_of(N, Dims, Ds), length(Ds, L), length(Is, L) -> true
    ; throw(error(index_count(N), context(parse_clarion/2, 'Indexes do not match the DIM of the array'))) ),
    Ds = [_|Strides0], linear_index(Is, Strides0, Index).
rewrite_dims(call(F, [var(N), lit(K)]), Dims, lit(D)) :-
    upcase_atom(F, 'MAXIMUM'), integer(K), dims_of(N, Dims, Ds), nth1(K, Ds, D), !.
rewrite_dims(T0, Dims, T) :- T0 =.. [F|As0], rewrite_dims_list(As0, Dims, As), T =.. [F|As].

rewrite_dims_list([], _, []).
rewrite_dims_list([A0|As0], Dims, [A|As]) :- rewrite_dims(A0, Dims, A), rewrite_dims_list(As0, Dims, As).

dims_of(N, Dims, Ds) :- upcase_atom(N, U), member(N1-Ds, Dims), upcase_atom(N1, U), !.

% ((i1-1)*d2 + (i2-1))*d3 + ... + in
linear_index([I], [], I) :- !.
linear_index([I1, I2|Is], [D2|Ds], Index) :-
    linear_index([add(mul(sub(I1, lit(1)), lit(D2)), I2)|Is], Ds, Index).

% Structures a field LIKE(Ref) can copy: PRE:Record / Label:Record of a FILE, and a GROUP
likeable(file(N, P, _, Fs), Ref, Fs) :- is_list(Fs), ( atom_concat(P, ':Record', Ref) ; atom_concat(N, ':Record', Ref) ).
likeable(group(N, _, Fs), N, Fs) :- is_list(Fs).

type_struct(group(N, _, Fs), N, group, Fs) :- is_list(Fs).
type_struct(queue(N, Fs), N, queue, Fs) :- is_list(Fs).
type_struct(queue(N, _, Fs), N, queue, Fs) :- is_list(Fs).

rewrite_types(T, _, T) :- \+ compound(T), !.
rewrite_types(global_instance(N, C), Types, T) :- type_named(C, Types, K, Fs), !, typed_label(K, N, C, Fs, Types, global, T).
rewrite_types(instance_var(N, C), Types, T) :- type_named(C, Types, K, Fs), !, typed_label(K, N, C, Fs, Types, local, T).
rewrite_types(T0, Types, T) :-
    type_struct(T0, _, _, Fs0), !,
    expand_fields(Fs0, Types, Fs),
    T0 =.. [F|As0], append(As1, [_], As0),
    rewrite_types_list(As1, Types, As2), append(As2, [Fs], As),
    T =.. [F|As].
rewrite_types(T0, Types, T) :-
    T0 =.. [F|As0], rewrite_types_list(As0, Types, As), T =.. [F|As].

rewrite_types_list([], _, []).
rewrite_types_list([A0|As0], Types, [A|As]) :- rewrite_types(A0, Types, A), rewrite_types_list(As0, Types, As).

type_named(C, Types, K, Fs) :- upcase_atom(C, U), member(N-K-Fs, Types), upcase_atom(N, U), !.

expand_fields([], _, []).
expand_fields([type_decl|Fs0], Types, Fs) :- !, expand_fields(Fs0, Types, Fs).
expand_fields([type_base(B)|Fs0], Types, Fs) :- !,
    ( type_named(B, Types, _, BFs0) -> expand_fields(BFs0, Types, BFs) ; BFs = [] ),
    expand_fields(Fs0, Types, Fs1), append(BFs, Fs1, Fs).
% A field LIKE(PRE:Record) or LIKE(Group) is a group of the referenced fields
expand_fields([field(N, like(Ref, _))|Fs0], Types, [group(N, none, Sub)|Fs]) :-
    nb_current(clarion_like_targets, Likes), upcase_atom(Ref, U),
    member(R-Sub0, Likes), upcase_atom(R, U), !,
    expand_fields(Sub0, Types, Sub), expand_fields(Fs0, Types, Fs).
expand_fields([F0|Fs0], Types, [F|Fs]) :- rewrite_types(F0, Types, F), expand_fields(Fs0, Types, Fs).

% A label typed by a QUEUE type is a queue (no PRE: its fields are reached as Label:Field);
% one typed by a GROUP type is LIKE(Type).
typed_label(queue, N, _, Fs0, Types, _, queue(N, Fs)) :- !, expand_fields(Fs0, Types, Fs).
typed_label(group, N, C, _, _, global, global(N, like(C, []), 0)).
typed_label(group, N, C, _, _, local, like(N, C, [])).

%% ==========================================================================
%% Constant expressions
%% ==========================================================================
% A declaration may use an EQUATE where a number goes (DIM(N), LONG(N),
% EQUATE(N * 2)). The grammar leaves const(Expr); EQUATEs are evaluated in
% order, then every const(Expr) is replaced by its value.

resolve_constants(program(Files, Groups, Globals0, Map, Procs), AST) :-
    findall(N-B, ( sub_term(T, program(Files, Groups, Globals0, Map, Procs)), decl_bytes(T, N, B) ), Sizes),
    b_setval(clarion_decl_sizes, Sizes),
    resolve_equates(Globals0, [], Env, Globals),
    resolve_term(program(Files, Groups, Globals, Map, Procs), Env, AST).

resolve_equates([], Env, Env, []).
resolve_equates([equate(Name, V0)|Gs0], Env0, Env, [equate(Name, V)|Gs]) :- !,
    ( V0 = const(E) -> const_value(E, Env0, V) ; V = V0 ),
    resolve_equates(Gs0, [Name-V|Env0], Env, Gs).
resolve_equates([G|Gs0], Env0, Env, [G|Gs]) :-
    resolve_equates(Gs0, Env0, Env, Gs).

resolve_term(T, _, T) :- \+ compound(T), !.
resolve_term(string(const(E)), Env, T) :- E = call(F, [_]), upcase_atom(F, 'SIZE'), !,
    (   catch(const_value(E, Env, V), error(unknown_constant(_), _), fail)
    ->  T = string(V)
    ;   format(user_error, "Warning: ~q has no known size; STRING(~q) is taken as a plain STRING~n", [E, E]),
        T = string
    ).
resolve_term(const(E), Env, V) :- !, const_value(E, Env, V).
resolve_term(T0, Env, T) :-
    T0 =.. [F|As0],
    resolve_terms(As0, Env, As),
    T =.. [F|As].

resolve_terms([], _, []).
resolve_terms([A0|As0], Env, [A|As]) :- resolve_term(A0, Env, A), resolve_terms(As0, Env, As).

const_value(lit(V), _, V) :- !.
const_value(var(Name), Env, V) :- memberchk(Name-V0, Env), !, V = V0.
const_value(var(Name), Env, V) :-               % names are case-insensitive
    upcase_atom(Name, U), member(N-V0, Env), upcase_atom(N, U), !, V = V0.
const_value(var(Name), _, V) :- upcase_atom(Name, U), memberchk(U-V0, ['TRUE'-1, 'FALSE'-0]), !, V = V0.
% SIZE(x) of a declared variable or field of fixed size
const_value(call(F, [var(Name)]), _, V) :-
    upcase_atom(F, 'SIZE'), nb_current(clarion_decl_sizes, Sizes), upcase_atom(Name, U),
    member(N-B, Sizes), upcase_atom(N, U), !, V = B.
% A & B joins string constants (or numbers, as text)
const_value(concat(A, B), Env, V) :- !,
    const_value(A, Env, VA), const_value(B, Env, VB), atomic_list_concat([VA, VB], V).
% CHR(n) is a one-character string equate; VAL('c') its code
const_value(call(F, [A]), Env, V) :-
    upcase_atom(F, 'CHR'), const_value(A, Env, N), integer(N), !, char_code(V, N).
const_value(call(F, [A]), Env, V) :-
    upcase_atom(F, 'VAL'), const_value(A, Env, C), atom(C), atom_length(C, 1), !, char_code(C, V).
const_value(var(Name), _, _) :- !,
    throw(error(unknown_constant(Name), context(parse_clarion/2, 'No EQUATE of this name comes before its use'))).
const_value(E, Env, V) :-
    E =.. [Op, A, B], memberchk(Op, [add, sub, mul, div, modulo]),
    const_value(A, Env, VA), const_value(B, Env, VB),
    number(VA), number(VB),
    const_op(Op, VA, VB, V), !.
const_value(E, _, _) :-
    throw(error(unknown_constant(E), context(parse_clarion/2, 'Not a constant expression'))).

const_op(add, A, B, V) :- V is A + B.
const_op(sub, A, B, V) :- V is A - B.
const_op(mul, A, B, V) :- V is A * B.
% Same rule as division at run time (simulator_eval.pl)
const_op(div, A, B, V) :- B =\= 0, ( integer(A), integer(B) -> V is A // B ; V is A / B ).
const_op(modulo, A, B, V) :- B =\= 0, V is truncate(A) mod truncate(B).

% A number, or a constant expression
const_num(N) --> number(N), const_end_ahead, !.
const_num(const(E)) --> add_expr(E).

index_rest([I|Is]) --> expr(I), ws, ( ",", ws, index_rest(Is) ; { Is = [] } ).

const_end_ahead(S, S) :- skip_blanks(S, R), R = [C|_], ( C == 0', ; C == 0') ).

%% ==========================================================================
%% Top-level structure
%% ==========================================================================

% MEMBER('file') form — strip filename, treat as MEMBER()
program(program(Files, Groups, Globals, MapEntries, Procs)) -->
    ws, kw("MEMBER"), ws, "(", ws,
    ( "'", qchars(_), "'" ; [] ), ws,
    ")", ws,
    decls_and_map(Files, Groups, Globals, MapEntries), ws,
    procedures(Procs), ws.

% PROGRAM form (EXE with inline CODE + optional procedures)
program(program(Files, Groups, Globals, MapEntries, [MainProc|Procs])) -->
    ws, kw("PROGRAM"), ws,
    decls_and_map(Files, Groups, Globals, MapEntries), ws,
    kw("CODE"), ws,
    statements(Body), ws,
    procedures(Procs),
    { MainProc = procedure('_main', [], void, [], Body) }.

% --- Top-level declarations (FILE, GROUP, global vars) ---

% Declarations may come before and after MAP
decls_and_map(Files, Groups, Globals, MapEntries) -->
    top_decls(Files1, Groups1, Globals1), ws,
    opt_map_block(MapEntries), ws,
    top_decls(Files2, Groups2, Globals2),
    { append(Files1, Files2, Files),
      append(Groups1, Groups2, Groups),
      append(Globals1, Globals2, Globals) }.

top_decls(Files, Groups, Globals) -->
    star(top_decl_item, Items),
    { partition_decls(Items, Files, Groups, Globals) }.

% FILE declaration
% The label may be a keyword (e.g. a FILE named Prompt or Queue)
% INCLUDE('file'[,'section'])[,ONCE] at module level: the file is not available, skip it
top_decl_item(include_skipped) -->
    kw("INCLUDE"), ws, "(", include_args, ")",
    include_tail.
% Not star//2: that skips whitespace (newlines too) between items and would eat the next lines.
include_args --> string_without(`)\n`, _).
include_tail --> string_without(`\n\r`, _).

top_decl_item(file(Name, Prefix, Attrs, Fields)) -->
    word(Name), ws, kw("FILE"), ws, !,
    file_attrs(Attrs0, Prefix), ws,
    key_decls(Keys), ws,
    record_block(Fields0), ws,
    end_or_dot,
    { exclude_pre(Attrs0, Attrs1), append(Attrs1, Keys, Attrs2),
      field_columns(Fields0, Fields, Cols),
      ( Cols == [] -> Attrs = Attrs2 ; append(Attrs2, [columns(Cols)], Attrs) ) }.

% GROUP declaration
top_decl_item(group(Name, Prefix, Fields)) -->
    ident(Name), ws, kw("GROUP"), ws, !,
    type_base(Base), ws,
    group_local_attrs(Prefix, IsType), ws,    % PRE, OVER and TYPE
    field_list(Fields0), ws,
    end_or_dot,
    { type_markers(Base, IsType, Fields0, Fields) }.

% QUEUE declaration (with optional ,PRE(prefix) and END or . terminator)
top_decl_item(Queue) -->
    ident(Name), ws, kw("QUEUE"), ws, !,
    type_base(Base), ws,
    queue_attrs(Prefix, IsType), ws,
    field_list(Fields0), ws,
    end_or_dot,
    { type_markers(Base, IsType, Fields0, Fields),
      queue_term(Name, Prefix, Fields, Queue) }.

% QUEUE(Type) / GROUP(Type): the base type's fields come first (see resolve_types/2)
type_base(Base) --> "(", ws, callable_name(Base), ws, ")", !.
type_base(none) --> "(", ws, ")", !.     % QUEUE() is a plain QUEUE
type_base(none) --> [].

% Markers in the field list, removed by resolve_types/2:
% type_base(T) stands for T's fields; type_decl marks a ,TYPE declaration.
type_markers(Base, IsType, Fields0, Fields) :-
    ( Base == none -> F1 = Fields0 ; F1 = [type_base(Base)|Fields0] ),
    ( IsType == true -> Fields = [type_decl|F1] ; Fields = F1 ).

% queue(Name, Fields), or queue(Name, Prefix, Fields) when it has a PRE
queue_term(Name, none, Fields, queue(Name, Fields)) :- !.
queue_term(Name, Prefix, Fields, queue(Name, Prefix, Fields)).

% QUEUE attributes in any order, e.g. ,PRE(Q) ,TYPE ,THREAD ,NAME('x'). Only PRE is kept.
queue_attrs(Pre) --> queue_attrs(Pre, _).
queue_attrs(Pre, IsType) --> queue_attr_list(none-false, Pre-IsType).
queue_attr_list(S0, S) --> ",", ws, queue_attr(S0, S1), ws, queue_attr_list(S1, S).
queue_attr_list(S, S) --> [].
queue_attr(_-T, Pre-T) --> kw("PRE"), ws, "(", ws,
    ( ident(Pre) ; { Pre = none } ), ws, ")".
queue_attr(Pre-_, Pre-true) --> kw("TYPE"), !.
queue_attr(S, S) --> word(_), ( ws, "(", star(attr_arg_char, _), ")" ; [] ).
% a character inside an attribute's parenthesised argument (not nested)
attr_arg_char(C) --> [C], { C \== 0'), C \== 0'\n }.

% CLASS declaration: Name CLASS[(Parent)][,TYPE]
top_decl_item(class(Name, Parent, Attrs, Members)) -->
    word(Name), ws, kw("CLASS"), ws, !,
    class_parent(Parent), ws,
    class_attrs(Attrs), ws,
    star(class_member, Members), ws,
    end_or_dot.

% An APPLICATION frame is declared like a WINDOW (its menus and toolbar are skipped)
window_kw --> kw("WINDOW").
window_kw --> kw("APPLICATION").

% WINDOW declaration — full 4-arg parse (title, attrs, controls)
% Commits only once the whole window parsed; otherwise the skipping rule below applies
% (menus, toolbars and other controls without a rule here).
top_decl_item(window(Name, Title, Attrs, Controls)) -->
    ident(Name), ws, window_kw, ws,
    "(", ws, "'", qchars(TCs), "'", ws, ")", ws,
    comma_attrs(window_attr, Attrs), ws,
    star(control_decl, Controls), ws,
    kw("END"), !,
    { atom_codes(Title, TCs) }.

% WINDOW declaration — fallback: parse title then skip body (handles nested GROUP/SHEET/TAB ENDs)
top_decl_item(Window) -->
    callable_name(Name), ws, window_kw, ws, !,
    "(", ws, "'", qchars(TCs), "'", ws, ")",
    skipped_window_equates(Equates),
    { atom_codes(Title, TCs), skipped_window(Name, Title, Equates, Window) }.

% Array declaration: Name TYPE,DIM(n)
top_decl_item(Array) -->
    ident(Name), ws, type(Type), ws,
    ",", ws, kw("DIM"), ws, "(", ws, dim_sizes(Size), ws, ")",
    comma_attrs(local_attr, As),
    { memberchk(over(V), As) -> Array = over_array(Name, Type, Size, V) ; Array = array(Name, Type, Size) }.

% DIM(n) or DIM(n1, n2, ...): one size, or dims(Sizes) (made a flat array by resolve_types/2)
dim_sizes(Size) --> const_num(S1), ws, dim_more(Ss), { Ss == [] -> Size = S1 ; Size = dims([S1|Ss]) }.
dim_more([S|Ss]) --> ",", !, ws, const_num(S), ws, dim_more(Ss).
dim_more([]) --> [].

% INCLUDE('file'[,'section'])[,ONCE] that was not expanded (no include_dirs, or the file was
% not found): skipped, so the declarations that follow still parse.
top_decl_item(include_skipped) -->
    kw("INCLUDE"), ws, "(", star(attr_arg_char, _), ")", !, ( ws_nonnl, ",", ws_nonnl, word(_) ; [] ).

% ITEMIZE[(Start)][,PRE[(Prefix)]] ... END: auto-numbered equates. An entry is
% Name EQUATE or Name EQUATE(N); an explicit N restarts the numbering. With PRE the
% names become Prefix:Name (a bare PRE uses the block's label, if it has one).
top_decl_item(itemize(Eqs)) -->
    callable_name(Label), ws_nonnl, kw("ITEMIZE"), !, itemize_rest(Label, Eqs).
top_decl_item(itemize(Eqs)) -->
    kw("ITEMIZE"), !, itemize_rest(none, Eqs).

itemize_rest(Label, Eqs) -->
    ( "(", ws, number(Start), ws, ")" ; { Start = 0 } ), ws,
    itemize_pre(Label, Prefix), ws,
    star(itemize_entry, Entries), ws,
    end_or_dot,
    { itemize_equates(Entries, Start, Prefix, Eqs) }.

itemize_pre(Label, Prefix) -->
    ",", ws, kw("PRE"), !, ws,
    ( "(", ws, callable_name(Prefix), ws, ")" ; { Prefix = Label } ).
itemize_pre(_, none) --> [].

itemize_entry(entry(Name, Value)) -->
    equate_label(Name), ws, kw("EQUATE"), ws,
    ( "(", ws, const_num(Value), ws, ")" ; { Value = auto } ), ws.

itemize_equates([], _, _, []).
itemize_equates([entry(N0, V0)|Es], Next, Prefix, [equate(N, V)|Eqs]) :-
    ( V0 == auto -> V = Next ; V = V0 ),
    ( Prefix == none -> N = N0 ; atomic_list_concat([Prefix, ':', N0], N) ),
    % a value that names another equate is numbered once it is resolved
    ( V = const(E) -> Next1 = const(add(E, lit(1))) ; number(V) -> Next1 is V + 1 ; Next1 = const(add(V, lit(1))) ),
    itemize_equates(Es, Next1, Prefix, Eqs).

% EQUATE declaration: Name EQUATE(Value)
% Uses word/1 instead of ident/1 because EQUATE names may shadow keywords
% (e.g., Size EQUATE(640) where SIZE is also a builtin function)
% callable_name also accepts colon chains, including '::' (NT::THIS_MODULE).
% Value may be numeric or a string constant (Name EQUATE('text')).
top_decl_item(equate(Name, Value)) -->
    equate_label(Name), ws, kw("EQUATE"), ws, !,
    "(", ws, equate_value(Value), ws, ")".

equate_value(Value) --> "'", qchars(Cs0), "'", \+ ( ws, "&" ), !, { string_lit_codes(Cs0, Cs), atom_codes(Value, Cs) }.
% A type alias (SIGNED EQUATE(SHORT)): kept as type_alias(Type); it gives no value.
equate_value(type_alias(Type)) --> word(W), { downcase_atom(W, T0), equate_type_name(T0), equate_type_base(T0, Type) }, !.
equate_value(Value) --> const_num(Value).

equate_type_name(T) :-
    memberchk(T, [byte, short, ushort, long, ulong, real, sreal, date, time,
                  string, cstring, pstring, decimal, pdecimal, signed, unsigned, bool]).
% SIGNED and UNSIGNED are the 32-bit LONG and ULONG; BOOL is a LONG
equate_type_base(signed, long) :- !.
equate_type_base(unsigned, ulong) :- !.
equate_type_base(bool, long) :- !.
equate_type_base(T, T).

% Global LIKE declaration: Name LIKE(Ref)[,PRE(p)][,DIM(n)]...
top_decl_item(global(Name, like(Ref, Attrs), 0)) -->
    ident(Name), ws, like_decl(Ref, Attrs).

% Global string with initial value: Name STRING('text')
top_decl_item(global(Name, string(Len), Init)) -->
    ident(Name), ws, string_init(Len, Init).

% Global variable: Name TYPE(Init)
top_decl_item(global(Name, Type, Init)) -->
    ident(Name), ws, type(Type), ws,
    ( "(", ws, const_num(Init), ws, ")" ; { Init = 0 } ),
    comma_attrs(global_attr, _).

% Storage attributes on a global (,STATIC ,THREAD ,NAME('x')): one program, one
% thread, so they do not change simulation. OVER is not accepted here.
global_attr(static) --> kw("STATIC").
global_attr(thread) --> kw("THREAD").
global_attr(name(N)) --> kw("NAME"), ws, "(", ws, "'", qchars(Cs), "'", ws, ")", { atom_codes(N, Cs) }.

% Global object: Name ClassName (both on one line; ClassName not a keyword/type)
top_decl_item(global_instance(Name, ClassName)) -->
    ident(Name), ws_nonnl, callable_name(ClassName),
    { \+ is_keyword(ClassName), \+ is_builtin_type(ClassName) }.

%% --- CLASS helpers ---

class_parent(Parent) --> "(", ws, word(Parent), ws, ")".
class_parent(none) --> [].

class_attrs(Attrs) --> comma_attrs(class_attr, Attrs).

class_attr(type) --> kw("TYPE").
class_attr(virtual) --> kw("VIRTUAL").
% MODULE('file'), LINK('file'[,flag]), DLL(flag), THREAD, NAME('x'), ...: accepted and ignored
class_attr(other(Name)) --> word(Name),
    ( ws, "(", star(attr_arg_char, _), ")" ; [] ).

% CLASS members: properties (fields) and method declarations

% Method declaration with params and optional return type + VIRTUAL
class_member(method(Name, Params, RetType, MAttrs)) -->
    method_name(Name), ws, kw("PROCEDURE"), ws,
    class_method_params(Params), ws,
    class_method_ret_attrs(RetType, MAttrs).

% Property declaration (field)
class_member(property(Name, Type, Size)) -->
    word(Name), ws, type(Type0), ws,
    { ( Type0 = string(S) -> Type = string, Size = size(S)
      ; Type0 = cstring(S) -> Type = cstring, Size = size(S)
      ; Type0 = pstring(S) -> Type = pstring, Size = size(S)
      ; Type0 = decimal(S,P) -> Type = decimal, Size = size(S,P)
      ; Type0 = decimal(S) -> Type = decimal, Size = size(S)
      ; bridge_type_name_simple(Type0, Type), Size = none
      ) }.

bridge_type_name_simple(long, long).
bridge_type_name_simple(short, short).
bridge_type_name_simple(byte, byte).
bridge_type_name_simple(real, real).
bridge_type_name_simple(sreal, sreal).
bridge_type_name_simple(date, date).
bridge_type_name_simple(time, time).
bridge_type_name_simple(decimal, decimal).
bridge_type_name_simple(string, string).
bridge_type_name_simple(cstring, cstring).
bridge_type_name_simple(pstring, pstring).
bridge_type_name_simple(T, T).

class_method_params(Params) --> "(", ws, proc_param_list(Params), ws, ")".
class_method_params([]) --> [].

% Return type and attributes for class method declarations
class_method_ret_attrs(RetType, Attrs) -->
    ",", ws, class_method_ret_or_attr(RetType, Attrs).
class_method_ret_attrs(void, []) --> [].

class_method_ret_or_attr(RetType, Attrs) -->
    type(RetType), !, ws, comma_attrs(class_method_attr, Attrs).
class_method_ret_or_attr(void, [Attr|Attrs]) -->
    class_method_attr(Attr), ws, comma_attrs(class_method_attr, Attrs).

class_method_attr(virtual) --> kw("VIRTUAL").

%% --- Skip WINDOW body (nesting-aware) ---
%  Depth starts at 1 (the WINDOW itself). GROUP/SHEET/TAB increase depth, END decreases.
%  A dot-terminator closes current nesting level.
%  Quoted strings are skipped to avoid false keyword matches.

% A skipped window still declares its field equates: they are what ACCEPTED()
% and FIELD() are compared with.
skipped_window_equates(Equates, In, Out) :-
    skip_window_body(1, In, Out),
    length(In, InLength), length(Out, OutLength),
    Length is InLength - OutLength,
    length(Body, Length), append(Body, _, In),
    use_equates(Body, Equates).

% The field equates of the USE() attributes, in order, outside strings and
% comments: USE(?Name), and USE(Variable), which declares ?Variable.
use_equates(Codes, Equates) :-
    string_codes(Text0, Codes),
    re_replace("'[^'\n]*'|![^\n]*"/g, "", Text0, Code),
    re_foldl([Match, Names0, [Name|Names0]]>>(get_dict(1, Match, Text), atom_string(Name, Text)),
             "\\bUSE\\s*\\(\\s*\\??([A-Za-z_][A-Za-z0-9_:]*)"/i,
             Code, [], Reversed, []),
    reverse(Reversed, All),
    list_to_set(All, Equates).

skipped_window(Name, Title, [], window(Name, Title)) :- !.
skipped_window(Name, Title, Equates, window(Name, Title, [], Controls)) :-
    findall(use_equate(E), member(E, Equates), Controls).

% skip_window_body: Implemented in Prolog (not DCG) for efficiency.
%  Reads the code list, processes line by line, and adjusts nesting depth.
skip_window_body(Depth, In, Out) :-
    skip_win_body(Depth, In, Out).

skip_win_body(0, Rest, Rest) :- !.
skip_win_body(D, In, Out) :-
    skip_win_ws(In, In1),
    ( In1 = [] -> Out = In1  % shouldn't happen for well-formed input
    ; % Check for dot-terminator (just a dot followed by whitespace/newline/EOF)
      In1 = [0'.|After],
      win_is_dot_terminator(After) ->
        D1 is D - 1,
        skip_win_body(D1, After, Out)
    ; % Read a line token: collect chars to newline
      win_read_line(In1, LineCodes, Rest),
      win_classify_line(LineCodes, Action),
      ( Action = end ->
          D1 is D - 1,
          skip_win_body(D1, Rest, Out)
      ; Action = nest ->
          D1 is D + 1,
          skip_win_body(D1, Rest, Out)
      ; % Action = skip
          skip_win_body(D, Rest, Out)
      )
    ).

% Skip whitespace and comments
skip_win_ws([C|Cs], Out) :-
    (C =:= 0' ; C =:= 0'\t ; C =:= 0'\r ; C =:= 0'\n), !,
    skip_win_ws(Cs, Out).
skip_win_ws([0'!|Cs], Out) :- !,
    skip_win_to_eol(Cs, Cs1),
    skip_win_ws(Cs1, Out).
skip_win_ws(Cs, Cs).

skip_win_to_eol([0'\n|Cs], Cs) :- !.
skip_win_to_eol([_|Cs], Out) :- !, skip_win_to_eol(Cs, Out).
skip_win_to_eol([], []).

% Check if after a dot it's a terminator (not a decimal number)
win_is_dot_terminator([]) :- !.
win_is_dot_terminator([C|_]) :- \+ (C >= 0'0, C =< 0'9).

% Read to end of line (or end of input)
win_read_line([], [], []) :- !.
win_read_line([0'\n|Rest], [], Rest) :- !.
win_read_line([C|Cs], [C|Ls], Rest) :- win_read_line(Cs, Ls, Rest).

% Classify a line by its first keyword token
win_classify_line(Codes, Action) :-
    win_skip_line_ws(Codes, Trimmed),
    win_extract_word(Trimmed, Word, _),
    ( Word = [] -> Action = skip
    ; upcase_codes(Word, Upper),
      ( Upper = "END" -> Action = end
      ; ( Upper = "GROUP" ; Upper = "SHEET" ; Upper = "TAB" ; Upper = "OPTION"
      ; Upper = "MENUBAR" ; Upper = "MENU" ; Upper = "TOOLBAR" ) -> Action = nest
      ; Action = skip
      )
    ).

win_skip_line_ws([C|Cs], Out) :- (C =:= 0' ; C =:= 0'\t), !, win_skip_line_ws(Cs, Out).
win_skip_line_ws(Cs, Cs).

win_extract_word([], [], []) :- !.
win_extract_word([C|Cs], [C|Ws], Rest) :-
    (C >= 0'a, C =< 0'z ; C >= 0'A, C =< 0'Z ; C >= 0'0, C =< 0'9 ; C =:= 0'_), !,
    win_extract_word(Cs, Ws, Rest).
win_extract_word(Cs, [], Cs).

upcase_codes([], []).
upcase_codes([C|Cs], [U|Us]) :-
    ( C >= 0'a, C =< 0'z -> U is C - 32 ; U = C ),
    upcase_codes(Cs, Us).

%% --- WINDOW attributes ---

window_attr(at(X, Y, W, H)) -->
    kw("AT"), ws, "(", ws, opt_number(X), ws, ",", ws, opt_number(Y), ws,
    ",", ws, number(W), ws, ",", ws, number(H), ws, ")".
window_attr(center) --> kw("CENTER").
window_attr(gray) --> kw("GRAY").
window_attr(system) --> kw("SYSTEM").
window_attr(font(Name, Size)) --> kw("FONT"), ws, "(", ws, "'", qchars(Cs), "'", ws, ",", ws, number(Size), ws, ")",
    { atom_codes(Name, Cs) }.
window_attr(attr(Name)) --> word(Name).

opt_number(N) --> number(N), !.
opt_number(0) --> [].

%% --- Control list inside WINDOW ---

control_decl(prompt(Text, Attrs)) -->
    kw("PROMPT"), ws, "(", ws, "'", qchars(TCs), "'", ws, ")", ws,
    comma_attrs(control_attr, Attrs),
    { atom_codes(Text, TCs) }.

control_decl(entry(Format, Attrs, UseVar)) -->
    kw("ENTRY"), ws, "(", ws, format_picture(Format), ws, ")", ws,
    control_attrs_with_use(Attrs, UseVar).

control_decl(button(Text, Attrs, UseRef)) -->
    kw("BUTTON"), ws, "(", ws, "'", qchars(TCs), "'", ws, ")", ws,
    control_attrs_with_use(Attrs, UseRef),
    { atom_codes(Text, TCs) }.

control_decl(string_ctl(Format, Attrs, UseVar)) -->
    kw("STRING"), ws, "(", ws, format_picture(Format), ws, ")", ws,
    control_attrs_with_use(Attrs, UseVar).

control_decl(string_ctl(Text, Attrs, UseVar)) -->
    kw("STRING"), ws, "(", ws, "'", qchars(TCs), "'", ws, ")", ws,
    control_attrs_with_use(Attrs, UseVar),
    { atom_codes(Text, TCs) }.

control_decl(check(Text, Attrs, UseVar)) -->
    kw("CHECK"), ws, "(", ws, "'", qchars(TCs), "'", ws, ")", ws,
    control_attrs_with_use(Attrs, UseVar),
    { atom_codes(Text, TCs) }.

control_decl(group_ctl(Text, Attrs, Controls)) -->
    kw("GROUP"), ws, "(", ws, "'", qchars(TCs), "'", ws, ")", ws,
    comma_attrs(control_attr, Attrs), ws,
    star(control_decl, Controls), ws,
    kw("END"),
    { atom_codes(Text, TCs) }.

control_decl(group_ctl('', Attrs, Controls)) -->
    kw("GROUP"), ws,
    comma_attrs(control_attr, Attrs), ws,
    star(control_decl, Controls), ws,
    kw("END").

% LIST drop-down: LIST,AT(...),USE(?name),DROP(n),FROM('items')
control_decl(list_ctl(Attrs, UseRef, Drop, Items)) -->
    kw("LIST"), ws,
    control_attrs_with_use(AllAttrs, UseRef),
    { extract_list_attrs(AllAttrs, Drop, Items, Attrs) }.

% Format picture: @n9, @s30, @n-5, @n-5.1, @D17, @T7, etc.
format_picture(Format) -->
    "@", [T], { T >= 0'a, T =< 0'z ; T >= 0'A, T =< 0'Z },
    opt_minus(Ms),
    digits(Ds),
    opt_dot_digits(DotDs),
    { append(Ms, Ds, MDs), append(MDs, DotDs, Suffix), Suffix \= [] },
    { atom_codes(Format, [0'@, T | Suffix]) }.

opt_minus([0'-]) --> "-".
opt_minus([]) --> [].
opt_dot_digits([0'.|Ds]) --> ".", digits(Ds), { Ds \= [] }.
opt_dot_digits([]) --> [].

% Control attributes (comma-separated)
control_attrs_with_use(Attrs, UseRef) -->
    comma_attrs(control_attr, AllAttrs),
    { select(use(UseRef), AllAttrs, Attrs) -> true
    ; Attrs = AllAttrs, UseRef = none
    }.

control_attr(at(X, Y, W, H)) -->
    kw("AT"), ws, "(", ws, number(X), ws, ",", ws, number(Y), ws,
    ",", ws, number(W), ws, ",", ws, number(H), ws, ")".
control_attr(at(X, Y)) -->
    kw("AT"), ws, "(", ws, number(X), ws, ",", ws, number(Y), ws, ")".
control_attr(use(Ref)) -->
    kw("USE"), ws, "(", ws, use_ref(Ref), ws, ")".
control_attr(drop(N)) -->
    kw("DROP"), ws, "(", ws, number(N), ws, ")".
control_attr(from(Items)) -->
    kw("FROM"), ws, "(", ws, "'", qchars(Cs), "'", ws, ")",
    { atom_codes(ItemStr, Cs), split_pipe(ItemStr, Items) }.

% Helper: split pipe-delimited atom into list of atoms
split_pipe(Atom, Items) :-
    atom_codes(Atom, Codes),
    split_pipe_codes(Codes, Items).
split_pipe_codes([], []) :- !.
split_pipe_codes(Codes, [Item|Rest]) :-
    ( append(Before, [0'||After], Codes) ->
        atom_codes(Item, Before),
        split_pipe_codes(After, Rest)
    ; atom_codes(Item, Codes),
      Rest = []
    ).

% Extract DROP and FROM from a list of control attrs
extract_list_attrs(AllAttrs, Drop, Items, RestAttrs) :-
    ( select(drop(Drop), AllAttrs, A1) -> true ; Drop = 1, A1 = AllAttrs ),
    ( select(from(Items), A1, RestAttrs) -> true ; Items = [], RestAttrs = A1 ).

use_ref(equate(Name)) --> "?", callable_name(Name).
use_ref(var(Name)) --> ident(Name).

partition_decls([], [], [], []).
partition_decls([include_skipped|Is], Fs, Gs, Vs) :- !,
    partition_decls(Is, Fs, Gs, Vs).
partition_decls([file(N,P,A,F)|Is], [file(N,P,A,F)|Fs], Gs, Vs) :-
    partition_decls(Is, Fs, Gs, Vs).
partition_decls([group(N,P,F)|Is], Fs, [group(N,P,F)|Gs], Vs) :-
    partition_decls(Is, Fs, Gs, Vs).
partition_decls([global(N,T,I)|Is], Fs, Gs, [global(N,T,I)|Vs]) :-
    partition_decls(Is, Fs, Gs, Vs).
partition_decls([array(N,T,S)|Is], Fs, Gs, [array(N,T,S)|Vs]) :-
    partition_decls(Is, Fs, Gs, Vs).
partition_decls([over_array(N,T,S,O)|Is], Fs, Gs, [over_array(N,T,S,O)|Vs]) :-
    partition_decls(Is, Fs, Gs, Vs).
partition_decls([window(N,T,A,C)|Is], Fs, Gs, [window(N,T,A,C)|Vs]) :-
    partition_decls(Is, Fs, Gs, Vs).
partition_decls([window(N,T)|Is], Fs, Gs, [window(N,T)|Vs]) :-
    partition_decls(Is, Fs, Gs, Vs).
partition_decls([queue(N,F)|Is], Fs, Gs, [queue(N,F)|Vs]) :-
    partition_decls(Is, Fs, Gs, Vs).
partition_decls([queue(N,P,F)|Is], Fs, Gs, [queue(N,P,F)|Vs]) :-
    partition_decls(Is, Fs, Gs, Vs).
partition_decls([global_instance(N,C)|Is], Fs, Gs, [global_instance(N,C)|Vs]) :-
    partition_decls(Is, Fs, Gs, Vs).
partition_decls([class(N,P,A,M)|Is], Fs, Gs, [class(N,P,A,M)|Vs]) :-
    partition_decls(Is, Fs, Gs, Vs).
partition_decls([equate(N,V)|Is], Fs, Gs, [equate(N,V)|Vs]) :-
    partition_decls(Is, Fs, Gs, Vs).
partition_decls([include_skipped|Is], Fs, Gs, Vs) :-
    partition_decls(Is, Fs, Gs, Vs).
partition_decls([itemize(Eqs)|Is], Fs, Gs, Vs) :-
    partition_decls(Is, Fs, Gs, Vs0),
    append(Eqs, Vs0, Vs).

%% --- FILE attributes ---

file_attrs([A|As], Pre) -->
    ",", ws, file_attr(A, Pre0), ws,
    file_attrs_rest(As, Pre0, Pre).
file_attrs([], none) --> [].

file_attrs_rest([A|As], PreAcc, Pre) -->
    ",", ws, file_attr(A, Pre0), ws,
    { merge_pre(PreAcc, Pre0, PreAcc1) },
    file_attrs_rest(As, PreAcc1, Pre).
file_attrs_rest([], Pre, Pre) --> [].

file_attr(driver(Driver), none) -->
    kw("DRIVER"), ws, "(", ws, "'", qchars(Cs), "'", ws, ")",
    { atom_codes(Driver, Cs) }.
file_attr(name(FName), none) -->
    kw("NAME"), ws, "(", ws, "'", qchars(Cs), "'", ws, ")",
    { atom_codes(FName, Cs) }.
file_attr(create, none) --> kw("CREATE").
file_attr(flag(F), none) -->
    word(W), { upcase_atom(W, F), memberchk(F, ['THREAD','BINDABLE','ENCRYPT','OEM','RECLAIM','EXTERNAL','DLL']) },
    opt_paren_args.
file_attr(owner(Owner), none) -->
    kw("OWNER"), ws, "(", ws, "'", qchars(Cs), "'", ws, ")",
    { atom_codes(Owner, Cs) }.
file_attr(owner(var(Owner)), none) -->          % OWNER(variable): connection set at run time
    kw("OWNER"), ws, "(", ws, ident(Owner), ws, ")".
file_attr(pre(Pre), Pre) --> kw("PRE"), ws, "(", ws, ident(Pre), ws, ")".

merge_pre(none, none, none) :- !.
merge_pre(none, P, P) :- !.
merge_pre(P, none, P) :- !.
merge_pre(_, P, P).

exclude_pre([], []).
exclude_pre([pre(_)|As], Bs) :- !, exclude_pre(As, Bs).
exclude_pre([A|As], [A|Bs]) :- exclude_pre(As, Bs).

% KEY declarations (optional, between FILE attrs and RECORD)
key_decls(Keys) --> star(key_decl, Keys).

key_decl(key(Name, Fields, Attrs)) -->
    word(Name), ws, kw("KEY"), ws, "(", ws, comma_list(ident, Fields), ws, ")", ws,
    comma_attrs(key_attr, Attrs).

key_attr(primary) --> kw("PRIMARY").
key_attr(nocase) --> kw("NOCASE").
key_attr(opt) --> kw("OPT").
key_attr(dup) --> kw("DUP").
key_attr(name(N)) --> kw("NAME"), ws, "(", ws, "'", qchars(Cs), "'", ws, ")", { atom_codes(N, Cs) }.

% RECORD block
record_block(Fields) -->
    word(_), ws, kw("RECORD"), comma_attrs(record_attr, _), ws,
    field_list(Fields), ws,
    end_or_dot.

% Optional "(...)" after a flag attribute, e.g. DLL(dll_mode); contents ignored.
opt_paren_args --> "(", paren_body, ")", !.
opt_paren_args --> [].
paren_body --> [C], { C \== 0') }, !, paren_body.
paren_body --> [].

record_attr(pre) --> kw("PRE"), ws, "(", ws, ( ident(_) ; [] ), ws, ")".
record_attr(name) --> kw("NAME"), ws, "(", ws, "'", qchars(_), "'", ws, ")".

picture_rest([C|Cs]) --> [C], { \+ memberchk(C, [44, 41, 32, 9, 13, 10, 124]) }, !, picture_rest(Cs).  % , ) space tab CR LF |
picture_rest([]) --> [].

% Optional .Field.Field after a name: LIKE(PRE:Group.Field)
dot_path(Acc, Name) --> ".", word(W), !, { atomic_list_concat([Acc, '.', W], Acc1) }, dot_path(Acc1, Name).
dot_path(Name, Name) --> [].

%% --- GROUP attributes ---

group_attrs(Prefix) --> ",", ws, kw("PRE"), ws, "(", ws, ident(Prefix), ws, ")".
group_attrs(none) --> [].

%% --- Field list (shared by RECORD, GROUP, QUEUE) ---

% ; separates declarations on one line, as it separates statements (G GROUP;STRING(4).)
field_list(Fields) --> semis, star(field_decl_semi, Fields).
field_decl_semi(F) --> field_decl(F), ws_nonnl, semis.
semis --> ";", !, ws, semis.
semis --> [].

% Inline GROUP inside RECORD: Name GROUP[,OVER(x)][,PRE(x)] ... END
% With both DIM(n) and OVER(x) it is an overlay: n elements laid over the bytes of x
% (overlay_group/4, see resolve_overlays/2). Otherwise its fields are flattened.
% GROUP(TypeName). with no label: as LIKE(TypeName) with no label
field_decl(type_base(Base)) --> kw("GROUP"), ws, "(", ws, callable_name(Base), ws, ")", ws, end_or_dot, !.
% A reference field (Name &Type): NULL until assigned with &=
field_decl(field(Name, reference(Type))) -->
    field_name(Name), ws, "&", ws, callable_name(Type), comma_attrs(field_attr, _).
% Name GROUP(TypeName). inside a structure: the fields of a GROUP,TYPE, as LIKE(TypeName)
field_decl(field(Name, like(Base, []))) -->
    field_name(Name), ws, kw("GROUP"), ws, "(", ws, callable_name(Base), ws, ")", ws, end_or_dot, !.
field_decl(Group) -->
    field_name(Name), ws, kw("GROUP"), ws, !,
    comma_attrs(inline_group_attr, As), ws,
    field_list(SubFields), ws,
    end_or_dot,
    { ( memberchk(over(O), As), memberchk(dim(D), As)
      -> Group = overlay_group(Name, O, D, SubFields)
      ;  ( memberchk(pre(P), As) -> Prefix = P ; Prefix = none ),
         Group = group(Name, Prefix, SubFields) ) }.

% Unnamed field holding a control equate: short(?Control) (popup-menu item tables).
% Named after the control, since the group is only ever read through an OVER array.
% An offset may follow the control (short(?Reports+POPUP:SUBSTART)); it is not kept.
field_decl(field(Name, Type)) -->
    type(Type), ws, "(", ws, "?", callable_name(Eq), ws,
    ( "+", ws, ( number(_) ; callable_name(_) ), ws ; [] ), ")", !,
    { atom_concat('Unnamed_', Eq, Name) }.
% LIKE(Type) with no label: the type's fields are members of this structure
field_decl(type_base(Base)) --> kw("LIKE"), ws, "(", ws, callable_name(Base), ws, ")", !.
field_decl(field(Name, like(Ref, Attrs))) --> field_name(Name), ws, like_decl(Ref, Attrs), !.
field_decl(field_init(Name, string(Len), Init)) --> field_name(Name), ws, string_init(Len, Init), !, comma_attrs(field_attr, _).
% Initial values (GROUP fields): field_init(Name, Type, Value)
field_decl(field_init(Name, Type, Init)) -->
    field_name(Name), ws, type(Type), { \+ takes_length(Type) },
    ws_nonnl, "(", ws, const_num(Init), ws, ")", !, comma_attrs(field_attr, _).
field_decl(F) --> field_name(Name), ws, type(Type), comma_attrs(field_attr, As),
    {   memberchk(dim(D), As)
    ->  ( memberchk(over(O), As) -> true ; O = none ), F = dim_field(Name, Type, D, O)
    ;   memberchk(name(Col), As) -> F = named(field(Name, Type), Col)
    ;   F = field(Name, Type) }.

% A field whose type is a label: a type alias (HANDLE EQUATE(UNSIGNED)), resolved after
% parsing by resolve_type_aliases/2. On the same line, so END is never read as a field.
field_decl(field(Name, alias_ref(T))) -->
    field_name(Name), ws_nonnl, callable_name(T), { \+ is_keyword(T), \+ is_builtin_type(T) },
    comma_attrs(field_attr, _).

% A field without a label (STRING(10), BYTE,DIM(4)): storage only, reached through the
% structure or an overlay. Named $unnamedN.
field_decl(F) -->
    type(Type), comma_attrs(field_attr, As), \+ ( ws_nonnl, [C], { ident_start(C) } ), !,
    { flag(clarion_unnamed_field, K, K + 1), atom_concat('$unnamed', K, Name),
      ( memberchk(dim(D), As) -> ( memberchk(over(O), As) -> true ; O = none ), F = dim_field(Name, Type, D, O)
      ; F = field(Name, Type) ) }.

% named(Field, Column): a field with NAME('Column'). In a FILE the names become the
% file's columns([Field-Column]) attribute, the column a SQL driver reads and writes;
% elsewhere they are dropped (see field_columns/3, strip_named/2).
field_columns(T, T, []) :- \+ compound(T), !.
field_columns(named(F, Col), F, [N-Col]) :- !, arg(1, F, N).
field_columns(T0, T, Cols) :-
    T0 =.. [Fn|As0], foldl([A0, A, C0, C]>>( field_columns(A0, A, C1), append(C0, C1, C) ), As0, As, [], Cols),
    T =.. [Fn|As].
strip_named(T0, T) :- field_columns(T0, T, _).

% In STRING(10) the parentheses hold the length, not an initial value
takes_length(T) :- memberchk(T, [string, cstring, pstring, decimal, pdecimal]).

% Attributes after a field's type. NAME, a FILE field's SQL column, is kept (see
% named/2); the rest do not change simulation (|NULLABLE is a driver hint) and are dropped.
field_attr(name(N)) --> kw("NAME"), ws, "(", ws, "'", qchars(Cs), "'", ws, ")", { atom_codes(N, Cs) }.
field_attr(over(N)) --> kw("OVER"), ws, "(", ws, ident(N), ws, ")".
field_attr(dim(N)) --> kw("DIM"), ws, "(", ws, const_num(N), ws, ")".
field_attr(binary) --> kw("BINARY").

%% --- LIKE(Ref) and STRING('init') declarations ---

% LIKE(Ref) followed by optional attributes (PRE, DIM, OVER, TYPE, ...)
like_decl(Ref, Attrs) -->
    kw("LIKE"), ws, "(", ws, callable_name(Ref0), dot_path(Ref0, Ref), ws, ")",
    comma_attrs(like_attr, Attrs).

like_attr(pre(P)) --> kw("PRE"), ws, "(", ws, ( ident(P) ; { P = none } ), ws, ")".
like_attr(dim(N)) --> kw("DIM"), ws, "(", ws, const_num(N), ws, ")".
like_attr(over(N)) --> kw("OVER"), ws, "(", ws, callable_name(N), ws, ")".
like_attr(name(N)) --> kw("NAME"), ws, "(", ws, "'", qchars(Cs), "'", ws, ")", { atom_codes(N, Cs) }.
like_attr(attr(A)) --> word(A).

% STRING('text'): the declared length is the length of the initial value
string_init(Len, Init) -->
    kw("STRING"), ws, "(", ws, "'", qchars(Cs0), "'", ws, ")",
    { string_lit_codes(Cs0, Cs), atom_codes(Init, Cs), length(Cs, Len) }.

% Field name: like ident but allows keywords (fields can be named Record, Date, etc.)
% Supports colon-chains like Tag:Style, Dose_Ttl:Display:Style
field_name(Name) -->
    word(Part1),
    ( ident_colon_start(Part1, FullName) ->
        { Name = FullName }
    ; { Name = Part1 }
    ).

% Inline GROUP attributes, in any order: ,OVER(x) ,PRE(x) ,PRE() ,DIM(n)
inline_group_attrs(Prefix) -->
    comma_attrs(inline_group_attr, As),
    { ( memberchk(pre(P), As) -> Prefix = P ; Prefix = none ) }.

inline_group_attr(over(N)) --> kw("OVER"), ws, "(", ws, ident(N), ws, ")".
inline_group_attr(pre(P)) --> kw("PRE"), ws, "(", ws, ( ident(P) ; { P = none } ), ws, ")".
inline_group_attr(dim(N)) --> kw("DIM"), ws, "(", ws, const_num(N), ws, ")".

% Group/Queue local attrs: handles ,OVER, ,PRE, ,TYPE in any combination
group_local_attrs(Prefix) --> group_local_attrs(Prefix, _).
group_local_attrs(Prefix, IsType) --> ",", ws, group_local_attr_list(Attrs), !,
    { ( member(pre(P), Attrs) -> Prefix = P ; Prefix = none ),
      ( memberchk(type, Attrs) -> IsType = true ; IsType = false ) }.
group_local_attrs(none, false) --> [].

group_local_attr_list([A|As]) --> group_local_attr(A), ws,
    ( ",", ws, group_local_attr_list(As) ; { As = [] } ).

group_local_attr(type) --> kw("TYPE").
group_local_attr(pre(Pre)) --> kw("PRE"), ws, "(", ws, ( ident(Pre) ; { Pre = none } ), ws, ")".
group_local_attr(over(Name)) --> kw("OVER"), ws, "(", ws, ident(Name), ws, ")".
% DIM(n) on a GROUP: accepted, but only one element is simulated
group_local_attr(dim(N)) --> kw("DIM"), ws, "(", ws, const_num(N), ws, ")".

%% ==========================================================================
%% MAP block
%% ==========================================================================

map_block(Entries) -->
    kw("MAP"), ws,
    star(map_entry_or_module, Entries), ws,
    end_or_dot.

% Optional MAP block — MEMBER files may not have one
opt_map_block(Entries) --> map_block(Entries), !.
opt_map_block([]) --> [].

% MODULE('name') ... END
map_entry_or_module(module_entry(ModName, Entries)) -->
    kw("MODULE"), ws, "(", ws, "'", qchars(Cs), "'", ws, ")", ws,
    star(map_entry_or_module, Entries), ws,
    end_or_dot,
    { atom_codes(ModName, Cs) }.

% Regular map entry
% Name(params),RetType,Attrs  format
map_entry_or_module(map_entry(Name, Params, RetType, Attrs)) -->
    ident(Name), ws, "(", ws, comma_list(map_param, Params), ws, ")", ws,
    map_return_and_attrs(RetType, Attrs).

% Name PROCEDURE[(params)][,RetType][,Attrs] format
map_entry_or_module(map_entry(Name, Params, RetType, Attrs)) -->
    ident(Name), ws, kw("PROCEDURE"), ws,
    map_proc_params(Params), ws,
    map_return_and_attrs(RetType, Attrs).

map_proc_params(Params) --> "(", ws, comma_list(map_param, Params), ws, ")".
map_proc_params([]) --> [].

map_return_and_attrs(RetType, Attrs) -->
    ",", ws, map_ret_or_attr(RetType, Attrs).
map_return_and_attrs(void, []) --> [].

map_ret_or_attr(RetType, Attrs) -->
    type(RetType), !, ws, comma_attrs(map_attr, Attrs).
map_ret_or_attr(void, [Attr|Attrs]) -->
    map_attr(Attr), ws, comma_attrs(map_attr, Attrs).

map_attr(c) --> kw("C").
map_attr(raw) --> kw("RAW").
map_attr(pascal) --> kw("PASCAL").
map_attr(private) --> kw("PRIVATE").
map_attr(export) --> kw("EXPORT").
map_attr(proc) --> kw("PROC").      % the return value may be ignored
map_attr(name(N)) -->
    kw("NAME"), ws, "(", ws, "'", qchars(Cs), "'", ws, ")",
    { atom_codes(N, Cs) }.

% MAP parameter
map_param(param(Name, ref(Type), optional)) --> "<", ws, "*", ws, param_type(Type), ws, opt_ident(Name), ws, ">".
map_param(param(Name, any, optional)) --> "<", ws, "?", ws, opt_ident(Name), ws, ">".
map_param(param(Name, ref(Type))) --> "*", ws, param_only_type(Type), ws, opt_ident(Name).
map_param(param(Name, any)) --> "?", ws, opt_ident(Name).
map_param(param(Name, Type, optional)) --> "<", ws, type(Type), ws, opt_ident(Name), ws, ">".
map_param(param(Name, ref(file))) --> "*", ws, kw("FILE"), ws, opt_ident(Name).
map_param(param(Name, ref(Type))) --> "*", ws, type(Type), ws, array_suffix, opt_ident(Name).
map_param(param(Name, Type)) --> type(Type), ws, opt_ident(Name).
% CLASS-typed parameters, as in proc_param//1: taken as ?, by reference for *Class
map_param(param(Name, ref(any))) --> "*", ws, class_type_name, ws, opt_ident(Name).
map_param(param(Name, ref(any), optional)) --> "<", ws, "*", ws, class_type_name, ws, opt_ident(Name), ws, ">".
map_param(param(Name, any, optional)) --> "<", ws, class_type_name, ws, opt_ident(Name), ws, ">".
map_param(param(Name, any)) --> class_type_name, ws, opt_ident(Name).

opt_ident(Name) --> ident(Name), !.
opt_ident(anonymous) --> [].

%% ==========================================================================
%% Procedure definitions
%% ==========================================================================

procedures(Procs) --> star(proc_or_routine, Procs).

proc_or_routine(P) --> procedure(P).
proc_or_routine(P) --> routine(P).

procedure(procedure(Name, Params, RetType, Locals, Body)) -->
    proc_name(Name), ws,
    kw("PROCEDURE"), ws,
    proc_def_params(Params), ws,
    return_type(RetType), ws,
    local_vars(Locals), ws,
    kw("CODE"), ws,
    statements(Body).

proc_def_params(Params) --> "(", ws, proc_param_list(Params), ws, ")".
proc_def_params([]) --> [].

% routine(Name, Body), or routine(Name, Locals, Body) with a DATA section
routine(R) -->
    ident(Name), ws, kw("ROUTINE"), ws,
    ( kw("DATA"), ws, local_vars(Locals), ws, kw("CODE"), ws ; { Locals = [] } ),
    statements(Body),
    { Locals == [] -> R = routine(Name, Body) ; R = routine(Name, Locals, Body) }.

return_type(RetType) --> ",", ws, type(RetType), ws.
return_type(void) --> [].

% Local variables between PROCEDURE line and CODE
% INCLUDE('file'[,'section']) inside a procedure: the file is not available, skip it
local_vars(Ls) --> kw("INCLUDE"), ws, "(", star(include_arg_char, _), ")", !, ws, local_vars(Ls).
include_arg_char(C) --> [C], { C \== 41, C \== 10 }.
local_vars([L|Ls]) --> local_var(L), !, ws, local_vars(Ls).
local_vars([]) --> [].

% Local QUEUE declaration: Name QUEUE[(BaseType)][,PRE(x)][,TYPE]
local_var(Queue) -->
    ident(Name), ws, kw("QUEUE"), ws, !,
    type_base(Base), ws,
    queue_attrs(Prefix, IsType), ws,
    field_list(Fields0), ws,
    end_or_dot,
    { type_markers(Base, IsType, Fields0, Fields),
      queue_term(Name, Prefix, Fields, Queue) }.

% Local WINDOW declaration — parse title then skip body
% Use callable_name instead of ident because the variable name may match the WINDOW keyword
local_var(Window) -->
    callable_name(Name), ws, kw("WINDOW"), ws, !,
    "(", ws, "'", qchars(TCs), "'", ws, ")",
    skipped_window_equates(Equates),
    { atom_codes(Title, TCs), skipped_window(Name, Title, Equates, Window) }.

% Name GROUP(TypeName).  - a group with the fields of a GROUP,TYPE declaration and nothing
% of its own. Treated as LIKE(TypeName), which the simulator already resolves.
local_var(like(Name, Base, [])) -->
    ident(Name), ws, kw("GROUP"), ws, "(", ws, callable_name(Base), ws, ")", ws, end_or_dot, !.

% Local GROUP declaration: Name GROUP[(BaseType)][,OVER(x)][,PRE(x)][,TYPE]
local_var(group(Name, Prefix, Fields)) -->
    ident(Name), ws, kw("GROUP"), ws, !,
    type_base(Base), ws,
    group_local_attrs(Prefix, IsType), ws,
    field_list(Fields0), ws,
    end_or_dot,
    { type_markers(Base, IsType, Fields0, Fields) }.

% Local LIKE declaration: Name LIKE(Ref)[,PRE(p)][,DIM(n)]...
% Must precede instance_var, which would otherwise read LIKE as a class name.
local_var(like(Name, Ref, Attrs)) -->
    ident(Name), ws, like_decl(Ref, Attrs), !.

% Local reference variable: Name &Type  (e.g. objLog &LogClass, F &FILE)
local_var(ref_var(Name, Type)) -->
    ident(Name), ws_nonnl, "&", ws_nonnl, word(Type), !.

% Local string with initial value: Name STRING('text')
local_var(local(Name, string(Len), Init)) -->
    ident(Name), ws, string_init(Len, Init), !, comma_attrs(local_attr, _).

% Local EQUATE (Name EQUATE(5) / EQUATE('text')): kept as a local initialised to the
% value. It is not enforced as a constant.
local_var(local(Name, long, Value)) -->
    equate_label(Name), ws, kw("EQUATE"), ws, "(", ws, number(Value), ws, ")", !.
local_var(local(Name, string(Len), Value)) -->
    equate_label(Name), ws, kw("EQUATE"), ws, "(", ws, "'", qchars(Cs0), "'", ws, ")", !,
    { string_lit_codes(Cs0, Cs), atom_codes(Value, Cs), length(Cs, Len) }.

% Local DECIMAL/PDECIMAL with its initial value inside the type: Name PDECIMAL(3,1, 89.9)
local_var(local(Name, Type, Init)) -->
    ident(Name), ws, dec_kw(K), ws, "(", ws, number(Size), ws, ",", ws, number(Prec), ws, ",", ws, number(Init), ws, ")",
    { Type =.. [K, Size, Prec] }, !, comma_attrs(local_attr, _).
dec_kw(decimal) --> kw("DECIMAL").
dec_kw(pdecimal) --> kw("PDECIMAL").

% Local array: Name TYPE,DIM(Size). With OVER(x) it has no storage of its own.
local_var(Array) -->
    ident(Name), ws, type(Type), ws,
    ",", ws, kw("DIM"), ws, "(", ws, dim_sizes(Size), ws, ")", !, comma_attrs(local_attr, As),
    { memberchk(over(V), As) -> Array = over_array(Name, Type, Size, V) ; Array = array(Name, Type, Size) }.

local_var(local(Name, Type, Init)) -->
    ident(Name), ws, type(Type), ws,
    ( "(", ws, const_num(Init), ws, ")" ; { Init = 0 } ),
    comma_attrs(local_attr, _).


% Local instance variable: Name ClassName (where neither is a keyword or built-in type)
% The label may be colon-qualified (J:INPUT:ENTRY:Name).
% Both on one line, or `Code` / `WinMgr.Init(...)` on the next line reads as an instance.
local_var(instance_var(Name, ClassName)) -->
    callable_name(Name), ws_nonnl,
    callable_name(ClassName), { \+ is_keyword(ClassName), \+ is_builtin_type(ClassName) }.

% Storage attributes on a local (,AUTO ,STATIC ,THREAD ,NAME('x') ,OVER(v)).
% They do not change simulation: every call already gets fresh locals.
local_attr(auto) --> kw("AUTO").
local_attr(static) --> kw("STATIC").
local_attr(thread) --> kw("THREAD").
local_attr(name(N)) --> kw("NAME"), ws, "(", ws, "'", qchars(Cs), "'", ws, ")", { atom_codes(N, Cs) }.
local_attr(over(V)) --> kw("OVER"), ws, "(", ws, callable_name(V), ws, ")".

is_builtin_type(Name) :-
    upcase_atom(Name, U),
    member(U, ['LONG','ULONG','SHORT','USHORT','BYTE','REAL','SREAL','DATE','TIME',
               'DECIMAL','PDECIMAL','CSTRING','PSTRING','STRING','BSTRING']).

%% --- Procedure parameter list ---

proc_param_list(Params) --> comma_list(proc_param, Params).

proc_param(param(Name, ref(Type), optional)) --> "<", ws, "*", ws, param_type(Type), ws, ident(Name), ws, ">".
proc_param(param(Name, any, optional)) --> "<", ws, "?", ws, ident(Name), ws, ">".
proc_param(param(Name, ref(Type))) --> "*", ws, param_only_type(Type), ws, ident(Name).
proc_param(param(Name, any)) --> "?", ws, ident(Name).
proc_param(param(Name, Type, optional)) --> "<", ws, type(Type), ws, ident(Name), ws, ">".
% *FILE (a file passed by reference, e.g. DoAdd(*file P:File, ...)). Kept out
% of type//1 so a FILE declaration is never read as a plain local variable.
proc_param(param(Name, ref(file))) --> "*", ws, kw("FILE"), ws, ident(Name).
% *SHORT[] A: an array passed by reference. The element type is kept; the bound is not.
proc_param(param(Name, ref(Type))) --> "*", ws, type(Type), ws, array_suffix, ident(Name).
proc_param(param(Name, Type)) --> type(Type), ws, ident(Name).
% A parameter typed with a CLASS name (Payload p, *PatientSetup ps, <Payload p>): taken as an
% untyped ? parameter, by reference for *Class. Tried last so built-in types win.
proc_param(param(Name, ref(any))) --> "*", ws, class_type_name, ws, ident(Name).
proc_param(param(Name, ref(any), optional)) --> "<", ws, "*", ws, class_type_name, ws, ident(Name), ws, ">".
proc_param(param(Name, any, optional)) --> "<", ws, class_type_name, ws, ident(Name), ws, ">".
proc_param(param(Name, any)) --> class_type_name, ws, ident(Name).

class_type_name --> callable_name(W), { \+ is_keyword(W) }.   % a type name may have colons (A:BType)

% Optional [] after a by-reference array type (*SHORT[] A); the bound is not kept.
array_suffix --> "[", ws, "]", !, ws.
array_suffix --> [].


% Types that only appear as (reference) parameters: *KEY, *GROUP, *QUEUE,
% *? (any type). *FILE has its own rules above.
param_only_type(key) --> kw("KEY").
param_only_type(group) --> kw("GROUP").
param_only_type(queue) --> kw("QUEUE").
param_only_type(any) --> "?".
param_type(file) --> kw("FILE"), !.
param_type(T) --> param_only_type(T), !.
param_type(T) --> type(T).

%% --- Types ---

type(long) --> kw("LONG").
type(long) --> kw("BOOL").   % BOOL typedef (LONG)
type(ulong) --> kw("ULONG").
type(ushort) --> kw("USHORT").
type(short) --> kw("SHORT").
type(byte) --> kw("BYTE").
type(real) --> kw("REAL").
type(sreal) --> kw("SREAL").
type(date) --> kw("DATE").
type(time) --> kw("TIME").
% DECIMAL(Size, Prec, Init): the initial value is accepted but not applied
type(decimal(Size, Prec)) --> kw("DECIMAL"), ws, "(", ws, number(Size), ws, ",", ws, number(Prec), ws, ",", ws, number(_), ws, ")", !.
type(decimal(Size, Prec)) --> kw("DECIMAL"), ws, "(", ws, number(Size), ws, ",", ws, number(Prec), ws, ")".
type(decimal(Size)) --> kw("DECIMAL"), ws, "(", ws, number(Size), ws, ")".
type(decimal) --> kw("DECIMAL").
% PDECIMAL(Size, Prec, Init): the initial value is accepted but not applied
type(pdecimal(Size, Prec)) --> kw("PDECIMAL"), ws, "(", ws, number(Size), ws, ",", ws, number(Prec), ws, ",", ws, number(_), ws, ")", !.
type(pdecimal(Size, Prec)) --> kw("PDECIMAL"), ws, "(", ws, number(Size), ws, ",", ws, number(Prec), ws, ")".
type(pdecimal(Size)) --> kw("PDECIMAL"), ws, "(", ws, number(Size), ws, ")".
type(pdecimal) --> kw("PDECIMAL").
type(cstring(Size)) --> kw("CSTRING"), ws, "(", ws, const_num(Size), ws, ")".
type(cstring) --> kw("CSTRING").
type(pstring(Size)) --> kw("PSTRING"), ws, "(", ws, const_num(Size), ws, ")".
type(pstring) --> kw("PSTRING").
% STRING(SIZE(Record)) (a save/restore buffer) is sized by resolve_constants/2; see
% resolve_term/3 for a size it cannot tell.
type(string(Size)) --> kw("STRING"), ws, "(", ws, const_num(Size), ws, ")".
type(string) --> kw("STRING").
type(string) --> kw("BSTRING").   % OLE BSTR: a variable-length string

%% ==========================================================================
%% Statements
%% ==========================================================================

% Hand-rolled: supports optional semicolons between statements
statements(Ss) --> ";", !, ws, statements(Ss).         % OF 2; X = 1
statements([S|Ss]) --> statement(S), !, ws, ( ";", ws ; [] ), statements(Ss).
statements([]) --> [].

statement(if(Cond, [Then], [])) -->
    kw("IF"), ws, expr(Cond), ws, kw("THEN"), ws, statement(Then), ws, ".".

% IF expr [THEN] / stmts / [ELSIF ... / ELSE / stmts] / END
statement(if(Cond, Then, Else)) -->
    kw("IF"), ws, expr(Cond), ws,
    ( kw("THEN"), ws ; [] ),
    statements(Then), ws,
    elsif_else(Else), ws,
    end_or_dot.

% LOOP var = start TO end BY step / stmts / END
statement(loop_for(Var, Start, End, Step, Body)) -->
    kw("LOOP"), ws, ident(Var), ws, "=", ws, expr(Start), ws, kw("TO"), ws, expr(End), ws,
    kw("BY"), ws, expr(Step), ws,
    statements(Body), ws,
    end_or_dot.

% LOOP n TIMES / stmts / END
statement(loop_times(Count, Body)) -->
    kw("LOOP"), ws, expr(Count), ws, kw("TIMES"), ws,
    statements(Body), ws,
    end_or_dot.

% LOOP var = start TO end / stmts / END
statement(loop_for(Var, Start, End, Body)) -->
    kw("LOOP"), ws, ident(Var), ws, "=", ws, expr(Start), ws, kw("TO"), ws, expr(End), ws,
    statements(Body), ws,
    end_or_dot.

% LOOP WHILE cond / stmts / END
statement(loop_while(Cond, Body)) -->
    kw("LOOP"), ws, kw("WHILE"), ws, expr(Cond), ws,
    statements(Body), ws,
    end_or_dot.

% LOOP UNTIL cond / stmts / END
statement(loop_until(Cond, Body)) -->
    kw("LOOP"), ws, kw("UNTIL"), ws, expr(Cond), ws,
    statements(Body), ws,
    end_or_dot.

% LOOP / stmts / END
statement(loop(Body)) -->
    kw("LOOP"), ws,
    statements(Body), ws,
    end_or_dot.

% CASE expr / OF val / stmts / ... / ELSE / stmts / END
statement(case(Expr, Ofs, Else)) -->
    kw("CASE"), ws, expr(Expr), ws,
    star(of_block, Ofs), ws,
    case_else(Else), ws,
    end_or_dot.

% EXECUTE expr / stmt1 / stmt2 ... [ELSE stmt] / END: statement number expr is run.
% Desugared to CASE expr OF 1 stmt1 OF 2 stmt2 ... ELSE stmt.
statement(case(Expr, Ofs, Else)) -->
    kw("EXECUTE"), ws, expr(Expr), ws,
    statements(Stmts), ws,
    case_else(Else), ws,
    end_or_dot,
    { numbered_ofs(Stmts, 1, Ofs) }.

numbered_ofs([], _, []).
numbered_ofs([S|Ss], N, [of(single(lit(N)), [S])|Ofs]) :- N1 is N + 1, numbered_ofs(Ss, N1, Ofs).

% ACCEPT / stmts / END (GUI event loop)
statement(accept(Body)) -->
    kw("ACCEPT"), ws,
    statements(Body), ws,
    end_or_dot.

% DISPLAY, DISPLAY(), DISPLAY(?c), DISPLAY(?first, ?last): the controls are ignored
statement(display) -->
    kw("DISPLAY"), ( ws, "(", ws, ( ")" ; expr_list(_), ws, ")" ) ; [] ).

statement(break) -->
    kw("BREAK").

statement(cycle) -->
    kw("CYCLE").

statement(exit) -->
    kw("EXIT").

statement(do(Name)) -->
    kw("DO"), ws, ident(Name).

% RETURN expr - expression on same line (handles both RETURN(expr) and RETURN expr)
statement(return(Expr)) -->
    kw("RETURN"), ws_nonnl, expr(Expr).

% Bare RETURN (no expression)
statement(return) -->
    kw("RETURN").

% SELF.Prop = Expr (self property assignment)
statement(self_assign(Prop, Expr)) -->
    kw("SELF"), ws, ".", ws, word(P1), self_member_rest(P1, Prop), ws, "=", ws, expr(Expr).

% Target :=: Source (assign a group/queue buffer field by field, matching names)
statement(assign_by_name(Target, Source)) -->
    ident_or_self(Target), ws, ":=:", ws, ident_or_self(Source).

ident_or_self(Name) --> kw("SELF"), ws, ".", ws, word(P1), self_member_rest(P1, P), { atom_concat('SELF.', P, Name) }, !.
ident_or_self(Name) --> ident(Name).

% SELF.Method(Args) (self method call)
statement(self_call(Method, Args)) -->
    kw("SELF"), ws, ".", ws, word(Method), ws, "(", ws, expr_list(Args), ws, ")".

% PARENT.Method(Args) (parent method call)
statement(parent_call(Method, Args)) -->
    kw("PARENT"), ws, ".", ws, method_name(Method), ws, "(", ws, comma_list(expr, Args), ws, ")".

% Obj.Method(Args) (method call on instance variable)
% No whitespace before "." — prevents consuming a dot-terminator across lines
statement(method_call(Obj, Method, Args)) -->
    word(Obj), ".", method_name(Method), ws, "(", ws, expr_list(Args), ws, ")",
    { \+ is_keyword(Obj) }.

% Procedure name; a method implementation may end in :Suffix (Cls.TakeEvents:Top)
proc_name(Name) -->
    ident(N0), ( ":", word(W) -> { atomic_list_concat([N0, ':', W], Name) } ; { Name = N0 } ).

% Method name, optionally with a :Suffix (WinMgr.TakeEvents:Top)
method_name(Name) -->
    word(W), ( ":", word(W2) -> { atomic_list_concat([W, ':', W2], Name) } ; { Name = W } ).


% Prefix:Name.Method(Args): method call on a colon-named instance (J:INPUT:LIST:Source.Init(...))
statement(method_call(Obj, Method, Args)) -->
    proc_name(Full), { sub_atom(Full, _, _, _, ':'), split_last_dot(Full, Obj, Method) },
    ws, "(", ws, expr_list(Args), ws, ")".

split_last_dot(Full, Obj, Method) :-
    sub_atom(Full, B, 1, A, '.'), A > 0, \+ ( sub_atom(Full, B2, 1, _, '.'), B2 > B ), !,
    sub_atom(Full, 0, B, _, Obj), B1 is B + 1, sub_atom(Full, B1, _, 0, Method).

% File{PROP:Name} = Expr (property assignment)
statement(prop_assign(File, Prop, Expr)) -->
    prop_target(File), ws, "{", ws, prop_ref(Prop), ws, "}", ws, "=", ws, expr(Expr).

prop_target(equate(Name)) --> "?", callable_name(Name).
prop_target(Name) --> "0", \+ ( [C], { ident_cont(C) } ), { Name = '0' }.   % 0{PROP:x}: the current window
prop_target(Name) --> ident(Name).
prop_target(Name) --> word(Name).

statement(assign(array_field(Name, Index, Field), Expr)) -->
    ident(Name), ws, "[", ws, expr(Index), ws, "]", ".", word(Field), ws, "=", ws, expr(Expr).

statement(assign(array_ref(Name, multi([I|Is])), Expr)) -->
    ident(Name), ws, "[", ws, expr(I), ws, ",", ws, index_rest(Is), ws, "]", ws, "=", ws, expr(Expr).
statement(assign(array_ref(Name, Index), Expr)) -->
    ident(Name), ws, "[", ws, expr(Index), ws, "]", ws, "=", ws, expr(Expr).

% S[a : b] = Expr
statement(assign(slice(Name, From, To), Expr)) -->
    ident(Name), ws, "[", ws, expr(From), ws, ":", ws, expr(To), ws, "]", ws, "=", ws, expr(Expr).

% A[i] op= Expr, A[i].Field op= Expr. Not rewritten to A[i] = A[i] op Expr:
% the index is evaluated only once.
statement(array_update(Name, Index, Field, Op, Expr)) -->
    ident(Name), ws, "[", ws, expr(Index), ws, "]",
    ( ".", word(Field) ; { Field = none } ), ws,
    compound_op(Op), ws, expr(Expr).

% Reference assignment: Ref &= Target  (Target: a name, NEW(Class), NULL, a call)
statement(ref_assign(Var, Expr)) -->
    proc_name(Var), ws, "&=", ws, ref_target(Expr).   % proc_name also takes Obj.R:Member

statement(assign(Var, Expr)) -->
    ident(Var), ws, "=", ws, expr(Expr).

statement(assign(Var, E)) -->
    ident(Var), ws, compound_op(Op), ws, expr(Expr),
    { E =.. [Op, var(Var), Expr] }.

% SELF.Prop op= Expr
statement(self_assign(Prop, E)) -->
    kw("SELF"), ws, ".", ws, word(Prop), ws, compound_op(Op), ws, expr(Expr),
    { E =.. [Op, self_access(Prop), Expr] }.

compound_op(add) --> "+=".
compound_op(sub) --> "-=".
compound_op(mul) --> "*=".
compound_op(div) --> "/=".

statement(call('DELETE', [var(Name)])) -->
    kw("DELETE"), ws, "(", ws, name_arg(Name), ws, ")".

% Right-hand side of &=: NULL, or any expression (a keyword-named table such
% as Prompt/Queue is accepted by primary//1 when it stands alone).
ref_target(null) --> kw("NULL"), !.
ref_target(E) --> expr(E).
ref_target(var(Name)) --> word(Name).

% A name in argument position: an identifier, or a keyword used as a table /
% queue name (Prompt, Queue, ...) when it is the whole argument.
name_arg(Name) --> ident(Name), !.
name_arg(Name) --> kw_name_arg(Name).

kw_name_arg(Name) -->
    word(Name), { is_keyword(Name), \+ non_name_keyword(Name) },
    arg_end_ahead.

% Keywords that can never be a table name in argument position
non_name_keyword(Name) :-
    upcase_atom(Name, U), memberchk(U, ['NOT', 'AND', 'OR', 'TO', 'OF', 'OROF']).

% Lookahead: optional blanks, then ',' or ')' (nothing consumed)
arg_end_ahead(S, S) :- skip_blanks(S, R), R = [C|_], ( C == 0', ; C == 0') ).
skip_blanks([C|Cs], R) :- ( C =:= 32 ; C =:= 9 ), !, skip_blanks(Cs, R).
skip_blanks(R, R).

statement(call(Name, Args)) -->
    callable_name(Name), { \+ control_word(Name) }, ws, "(", ws, expr_list(Args), ws, ")".

% Structure keywords are never procedure names: 'elsif (A + B) and ...' is not a call to elsif
control_word(Name) :-
    upcase_atom(Name, U),
    memberchk(U, ['ELSIF','ELSE','OF','OROF','END','IF','CASE','LOOP','ACCEPT','EXECUTE','WHILE','UNTIL']).


% Procedure called without parentheses: a name that is the whole statement.
statement(call(Name, [])) -->
    ident(Name), statement_end_ahead.

% Lookahead: end of line, comment, ';', '.' or a word that ends the clause
statement_end_ahead(S, S) :-
    skip_blanks(S, R),
    ( R = [] -> true
    ; R = [C|_], memberchk(C, [10, 13, 0'!, 0';, 0'.]) -> true
    ; phrase(clause_word, R, _)
    ), !.

clause_word --> kw("ELSE").
clause_word --> kw("ELSIF").
clause_word --> kw("END").

% ELSIF chain: wraps nested if() in a statement list
elsif_else([if(Cond, Then, Rest)]) -->
    kw("ELSIF"), ws, expr(Cond), ws,
    statements(Then), ws,
    elsif_else(Rest).
elsif_else(Else) --> kw("ELSE"), ws, statements(Else).
elsif_else([]) --> [].

if_else(Stmts) --> kw("ELSE"), ws, statements(Stmts).
if_else([]) --> [].

% OF v1 [OROF v2 ...] stmts — with OROF the range is any([R1, R2, ...])
of_block(of(Range, Stmts)) -->
    kw("OF"), ws, range(Range0), ws,
    orof_ranges(More), ws,
    statements(Stmts),
    { More == [] -> Range = Range0 ; Range = any([Range0|More]) }.

orof_ranges([R|Rs]) --> kw("OROF"), !, ws, range(R), ws, orof_ranges(Rs).
orof_ranges([]) --> [].

range(range(Start, End)) --> expr(Start), ws, kw("TO"), ws, expr(End).
range(single(Val)) --> expr(Val).

case_else(Stmts) --> kw("ELSE"), ws, statements(Stmts).
case_else([]) --> [].

%% ==========================================================================
%% Expressions
%% ==========================================================================

expr(E) --> or_expr(E).

or_expr(E) --> and_expr(L), ws, or_rest(L, E).
or_rest(L, E) --> kw("OR"), ws, and_expr(R), ws, or_rest(or(L, R), E).
or_rest(L, E) --> kw("XOR"), ws, and_expr(R), ws, or_rest(xor(L, R), E).
or_rest(E, E) --> [].

and_expr(E) --> compare_expr(L), ws, and_rest(L, E).
and_rest(L, E) --> kw("AND"), ws, compare_expr(R), ws, and_rest(and(L, R), E).
and_rest(E, E) --> [].

compare_expr(E) --> add_expr(L), ws, compare_rest(L, E).
compare_rest(L, ref_eq(L, R)) --> "&=", ws, ref_target(R).   % reference identity
compare_rest(L, eq(L, R)) --> "=", ws, add_expr(R).
compare_rest(L, neq(L, R)) --> "<>", ws, add_expr(R).
compare_rest(L, lt(L, R)) --> "<", ws, add_expr(R).
compare_rest(L, lte(L, R)) --> "<=", ws, add_expr(R).
compare_rest(L, gt(L, R)) --> ">", ws, add_expr(R).
compare_rest(L, gte(L, R)) --> ">=", ws, add_expr(R).
compare_rest(E, E) --> [].

add_expr(E) --> mul_expr(L), ws, add_rest(L, E).
add_rest(L, E) --> "+", ws, mul_expr(R), ws, add_rest(add(L, R), E).
add_rest(L, E) --> "-", ws, mul_expr(R), ws, add_rest(sub(L, R), E).
add_rest(L, E) --> "&", ws, mul_expr(R), ws, add_rest(concat(L, R), E).
add_rest(E, E) --> [].

mul_expr(E) --> primary(L), ws, mul_rest(L, E).
mul_rest(L, E) --> "*", ws, primary(R), ws, mul_rest(mul(L, R), E).
mul_rest(L, E) --> "/", ws, primary(R), ws, mul_rest(div(L, R), E).
mul_rest(L, E) --> "%", ws, primary(R), ws, mul_rest(modulo(L, R), E).
mul_rest(E, E) --> [].

% 0{PROP:x}: property of the current window (before the number literal)
primary(prop_access('0', Prop)) -->
    "0", ws, "{", ws, prop_ref(Prop), ws, "}", !.
primary(lit(N))    --> number(N), !.
% Unary plus: +Expr (sort keys: SORT(Q, +Q:F, -Q:G))
primary(E) --> "+", ws, primary(E), !.
% Unary minus on a non-literal: -Expr
primary(sub(lit(0), E)) --> "-", ws, primary(E), !.
primary(lit(S))    --> "'", qchars(Cs0), "'", { string_lit_codes(Cs0, Cs), atom_codes(S, Cs) }, !.
% Picture token (@n02, @d17, @t3, @s20, @P.###P): kept as text, e.g. FORMAT(X, @n02)
primary(lit(P))    --> "@", [C], { code_type(C, alpha) }, picture_rest(Cs), !,
    { atom_codes(P, [0'@, C|Cs]) }.
% ?Control{PROP:x} (before the plain equate, which would leave the {..} behind)
primary(prop_access(equate(Name), Prop)) -->
    "?", callable_name(Name), ws, "{", ws, prop_ref(Prop), ws, "}", !.
primary(equate(Name)) --> "?", callable_name(Name), !.
% A bare ? is the control that has focus (SELECT(?), DISPLAY(?))
primary(equate('?')) --> "?", ws, arg_end_ahead, !.
% Unary minus and plus
primary(sub(lit(0), E)) --> "-", ws, primary(E), !.
primary(E) --> "+", ws, primary(E), !.

% ~Expr (NOT / bitwise complement)
primary(not(E))    --> "~", ws, primary(E), !.
% NOT Expr
primary(not(E))    --> kw("NOT"), ws, primary(E), !.

% File{PROP:Name} (property access in expressions)
primary(prop_access(File, Prop)) -->
    prop_target(File), ws, "{", ws, prop_ref(Prop), ws, "}", !.

% SELF.Method(Args) (self method call in expressions)
primary(self_call(Method, Args)) -->
    kw("SELF"), ws, ".", ws, word(Method), ws, "(", ws, expr_list(Args), ws, ")", !.

% SELF.Prop (self property access in expressions)
primary(self_access(Prop)) -->
    kw("SELF"), ws, ".", ws, word(P1), self_member_rest(P1, Prop), !.


% PARENT.Method(Args) (parent method call in expressions)
primary(parent_call(Method, Args)) -->
    kw("PARENT"), ws, ".", ws, method_name(Method), ws, "(", ws, comma_list(expr, Args), ws, ")", !.

% Obj.Method(Args) (method call on instance variable in expressions)
% No whitespace before "." — prevents consuming a dot-terminator across lines
primary(method_call(Obj, Method, Args)) -->
    word(Obj), { \+ is_keyword(Obj) },
    ".", method_name(Method), ws, "(", ws, expr_list(Args), ws, ")", !.

% Prefix:Name.Method(Args) in an expression: method call on a colon-named instance (L:Cmd.Execute(...))
primary(method_call(Obj, Method, Args)) -->
    ident(Full), { sub_atom(Full, _, _, _, ':'), split_last_dot(Full, Obj, Method) },
    ws, "(", ws, expr_list(Args), ws, ")", !.

primary(call(Name, Args)) -->
    callable_name(Name), ws, "(", ws, expr_list(Args), ws, ")", !.
% A[i].Field — field of an array element (array of GROUP)
primary(array_field(Name, Index, Field)) -->
    ident(Name), ws, "[", ws, expr(Index), ws, "]", ".", word(Field), !.
primary(slice(Name, From, To)) -->
    ident(Name), ws, "[", ws, expr(From), ws, ":", ws, expr(To), ws, "]", !.
primary(array_ref(Name, multi([I|Is]))) -->
    ident(Name), ws, "[", ws, expr(I), ws, ",", ws, index_rest(Is), ws, "]", !.
primary(array_ref(Name, Index)) -->
    ident(Name), ws, "[", ws, expr(Index), ws, "]", !.
% An EQUATE label ending in $ or colons (RPT:SUM$, NEXT_BIT:::); colons count only when no
% name or number follows them, so a slice A[I:J] is unchanged
primary(var(Name)) -->
    ident(N0), expr_label_tail(Cs), { Cs \== [], atom_codes(T, Cs), atom_concat(N0, T, Name) }, !.
primary(var(Name)) --> ident(Name), !.
primary(var(Name)) --> kw_name_arg(Name), !.   % add(Prompt), Lookup(Queue, ...)
primary(E)         --> "(", ws, expr(E), ws, ")".

% Further .Member parts of SELF.Queue.Field (no whitespace before the dot, so a
% dot terminator on the next line is not consumed). Joined as 'Queue.Field'.
self_member_rest(Acc, Prop) -->
    ".", word(Next), !,
    { atomic_list_concat([Acc, '.', Next], Acc2) },
    self_member_rest(Acc2, Prop).
self_member_rest(Prop, Prop) --> [].

% Hand-rolled expr_list: supports expr_or_omit for omitted args
expr_list([E|Es]) --> expr(E), ws, expr_list_rest(Es).
expr_list([omitted|Es]) --> at_comma, expr_list_rest(Es).   % f(, a, b)
expr_list([]) --> [].

at_comma(S, S) :- S = [0',|_].

expr_list_rest([E|Es]) --> ",", ws, expr_or_omit(E), ws, expr_list_rest(Es).
expr_list_rest([]) --> [].

% After a comma: expression or omitted argument (empty before next , or ))
expr_or_omit(E) --> expr(E), !.
expr_or_omit(omitted) --> [].  % empty — followed by , or )

%% --- Property references (PROP:Name) ---

% A property reference: PROP:Name, PROPLIST:Name or PROPSTYLE:Name, or a sum of
% them (PROPLIST:Width + PROPLIST:Group), with optional indexes (column, style).
prop_ref(Ref) -->
    prop_name(First), prop_sum(Rest), prop_indexes(Indexes),
    { prop_term([First|Rest], Indexes, Ref) }.

prop_name(Name) --> kw("PROP"), ws, ":", ws, word(Name), !.
prop_name(Name) --> kw("PROPLIST"), ws, ":", ws, word(W), !, { atom_concat('PROPLIST:', W, Name) }.
prop_name(Name) --> kw("PROPSTYLE"), ws, ":", ws, word(W), { atom_concat('PROPSTYLE:', W, Name) }.

prop_sum([Name|Names]) --> ws, "+", ws, prop_name(Name), !, prop_sum(Names).
prop_sum([]) --> [].

prop_indexes(Indexes) --> ws, ",", ws, !, expr_list(Indexes).
prop_indexes([]) --> [].

% A lone name stays an atom. Addition does not depend on order, so a sum's
% names are sorted.
prop_term([Name], [], Name) :- !.
prop_term(Names, Indexes, indexed(Name, Indexes)) :-
    maplist(upcase_atom, Names, Upper), msort(Upper, Sorted),
    atomic_list_concat(Sorted, '+', Name).

%% --- Structure terminator: END or . ---

end_or_dot --> kw("END"), !.
end_or_dot --> ".".

%% ==========================================================================
%% Lexical rules
%% ==========================================================================

% Case-insensitive keyword (must not be followed by ident char)
kw([]) --> \+ ( [C], { ident_cont(C) ; C =:= 0'# } ).   % return# is a variable, not RETURN
kw([K|Ks]) --> [C], { to_upper(C, U), to_upper(K, U) }, kw(Ks).

to_upper(C, U) :- C >= 0'a, C =< 0'z, !, U is C - 32.
to_upper(C, C).

% Word: any identifier-shaped token (including keywords)
word(Name) -->
    [C], { ident_start(C) },
    ident_rest(Cs),
    { atom_codes(Name, [C|Cs]) }.

% Identifier: word that is not a keyword
% Handles colon-chains like O:R:OrigITMRecord, SAV::ITM:Record, and dot-notation
% Also handles dot-member after colon chain: QQ:Record.ITM_ID
% Implicit LONG variables: a trailing '#' (e.g. SAV:ITM:EDIT_DATE#, i#) is kept
% in the name so the simulator can recognise an undeclared implicit variable.
ident(Name) -->
    word(Part1),
    ( ident_colon_start(Part1, ColonName) ->
        ( ".", word(Member) ->
            { atomic_list_concat([ColonName, '.', Member], Name0) }
        ; { Name0 = ColonName }
        )
    ; ".", word(Part2) -> { atomic_list_concat([Part1, '.', Part2], Name0) }
    ; { Name0 = Part1 }
    ),
    % a keyword followed by # is an implicit variable (return#), not the keyword
    ( "#" -> { atom_concat(Name0, '#', Name) }
    ; { \+ is_keyword(Name0), Name = Name0 } ).


% Start a colon chain: at least one ":" after the first word
ident_colon_start(Part1, Name) -->
    ":", ( ":" -> { Sep = '::' } ; { Sep = ':' } ),
    colon_seg(Part2), !,
    { atomic_list_concat([Part1, Sep, Part2], Acc) },
    ident_colon_rest(Acc, Name).

ident_colon_rest(Acc, Result) -->
    ":", ( ":" -> { Sep = '::' } ; { Sep = ':' } ),
    colon_seg(Next), !,
    { atomic_list_concat([Acc, Sep, Next], Acc2) },
    ident_colon_rest(Acc2, Result).
ident_colon_rest(Acc, Acc) --> [].

% A colon-chain segment: a word, or digits-first (?StringUnit:2)
colon_seg(Name) --> word(Name).
colon_seg(Name) --> [C], { C >= 0'0, C =< 0'9 }, ident_rest(Cs), { atom_codes(Name, [C|Cs]) }.

% An EQUATE's label may end in $ (the implicit-variable suffix of a REAL), e.g. RPT:CHGSUM$,
% or in colons (NEXT_BIT:::), which the compiler also accepts
equate_label(Name) --> callable_name(N0), label_tail(Cs), { atom_codes(T, Cs), atom_concat(N0, T, Name) }.
label_tail([0'$]) --> "$", !.
label_tail([0':|Cs]) --> ":", !, label_tail(Cs).
label_tail([]) --> [].
expr_label_tail([0'$]) --> "$", !.
expr_label_tail(Cs) --> colons(Cs), \+ ( ws_nonnl, [C], { ident_cont(C) } ), !.
expr_label_tail([]) --> [].
colons([0':|Cs]) --> ":", ( colons(Cs) -> [] ; { Cs = [] } ).

% Callable name: like ident but allows keywords (for built-in functions like CLIP, MESSAGE, etc.)
% Also allows colon-chains like FooIO:Core
callable_name(Name) -->
    word(Part1),
    ( ident_colon_start(Part1, FullName) ->
        { Name = FullName }
    ; { Name = Part1 }
    ).

ident_start(C) :- C >= 0'a, C =< 0'z.
ident_start(C) :- C >= 0'A, C =< 0'Z.
ident_start(0'_).

ident_rest([C|Cs]) --> [C], { ident_cont(C) }, !, ident_rest(Cs).
ident_rest([]) --> [].

ident_cont(C) :- ident_start(C).
ident_cont(C) :- C >= 0'0, C =< 0'9.

is_keyword(Name) :-
    upcase_atom(Name, U),
    member(U, ['MEMBER','PROGRAM','MAP','END','PROCEDURE','CODE','RETURN',
               'LONG','CSTRING','EXPORT','FILE',
               'PRE','RECORD','GROUP','MODULE',
               'IF','THEN','ELSE','LOOP','BREAK','SET','DATA',
               'NEXT','OPEN','CLOSE','CLEAR',
               'ERRORCODE','TODAY',
               'TO','CASE','OF','DIM','AND','OR',
               'DELETE',
               'ACCEPT','DISPLAY','ACCEPTED',
               'PROMPT','ENTRY','BUTTON','STRING','LIST','AT','USE',
               'CENTER','DROP','FROM','SELECT',
               'WHILE','UNTIL','ELSIF','CYCLE','DO','ROUTINE','EXIT',
               'SHORT','REAL','SREAL','BYTE','DATE','TIME',
               'DECIMAL','PDECIMAL','PSTRING','MESSAGE',
               'QUEUE','FREE','SORT','RECORDS','NOT',
               'CLASS','TYPE','VIRTUAL','SELF','PARENT',
               'OROF','LIKE','EQUATE']).

% Numeric literal: integer (decimal/hex) or float (with decimal point)
number(N) -->
    ( "-", { Sign = -1 } ; { Sign = 1 } ),
    ( hex_number(V), ! ; radix_number(V), ! ; float_number(V), ! ; decimal_number(V) ),
    { N is Sign * V }.

% Float literal: digits.digits (e.g. 10000.0, 3.14159)
float_number(N) -->
    digit(D), digits(Ds), ".", digit(F), digits(Fs), exponent(Es),
    { append([[D|Ds], [0'.,F|Fs], Es], AllCodes),
      number_codes(N, AllCodes) }.
% .5: no digit before the point
float_number(N) -->
    ".", digit(F), digits(Fs), exponent(Es),
    { append([[0'0, 0'., F|Fs], Es], AllCodes), number_codes(N, AllCodes) }.
% 1E3: no decimal point
float_number(N) -->
    digit(D), digits(Ds), exponent(Es), { Es \== [] },
    { append([[D|Ds], ".0", Es], AllCodes),
      number_codes(N, AllCodes) }.

exponent([0'e|Es]) --> ( "e" ; "E" ), exp_sign(Sign), digit(D), digits(Ds), !, { append(Sign, [D|Ds], Es) }.
exponent([]) --> [].
exp_sign([0'-]) --> "-", !.
exp_sign([]) --> "+", !.
exp_sign([]) --> [].

decimal_number(N) --> digit(D), digits(Ds), { number_codes(N, [D|Ds]) }.

% Binary (00000101b) and octal (17o, 17q) literals
radix_number(N) -->
    digits1(Ds), ( ( "b" ; "B" ), { Base = 2 } ; ( "o" ; "O" ; "q" ; "Q" ), { Base = 8 } ),
    \+ ( [C], { ident_cont(C) } ),
    { Max is 0'0 + Base - 1, forall(member(D, Ds), D =< Max),
      foldl(radix_digit(Base), Ds, 0, N) }.
radix_digit(Base, D, A0, A) :- A is A0 * Base + D - 0'0.
digits1([D|Ds]) --> digit(D), digits(Ds).

% Hex literal: must start with decimal digit (0-9), then hex digits, ending with h/H
hex_number(N) -->
    digit(D), hex_digits_rest(Ds), ( "h" ; "H" ),
    { hex_digits_value([D|Ds], 0, N) }.

hex_digit(C) --> [C], { C >= 0'0, C =< 0'9 ; C >= 0'a, C =< 0'f ; C >= 0'A, C =< 0'F }.
hex_digits_rest([D|Ds]) --> hex_digit(D), !, hex_digits_rest(Ds).
hex_digits_rest([]) --> [].

hex_digits_value([], Acc, Acc).
hex_digits_value([C|Cs], Acc, V) :-
    hex_digit_val(C, DV),
    Acc1 is Acc * 16 + DV,
    hex_digits_value(Cs, Acc1, V).

hex_digit_val(C, V) :- C >= 0'0, C =< 0'9, !, V is C - 0'0.
hex_digit_val(C, V) :- C >= 0'a, C =< 0'f, !, V is C - 0'a + 10.
hex_digit_val(C, V) :- C >= 0'A, C =< 0'F, V is C - 0'A + 10.

digit(D) --> [D], { D >= 0'0, D =< 0'9 }.
digits([D|Ds]) --> digit(D), !, digits(Ds).
digits([]) --> [].

% Quoted characters (returns code list)
%% string_lit_codes(+Raw, -Codes): a string literal's characters, as the compiler reads them.
%  <n> or <n,n,...> is characters by code (decimal, or hexadecimal with a trailing h,
%  e.g. <13,10>, <0FFh>), << is <; X{n} is X repeated n times, {{ is {. A < or { that
%  does not start one of these is kept as it is.
string_lit_codes(Raw, Codes) :- lit_codes(Raw, [], Rev), reverse(Rev, Codes).
lit_codes([], Acc, Acc).
lit_codes([0'<, 0'<|R], Acc, Out) :- !, lit_codes(R, [0'<|Acc], Out).
lit_codes([0'<|R], Acc, Out) :-
    append(Inside, [0'>|Rest], R), \+ memberchk(0'>, Inside),
    split_on_comma(Inside, Parts), Parts \== [], maplist(code_number, Parts, Ns), !,
    reverse(Ns, RN), append(RN, Acc, Acc1), lit_codes(Rest, Acc1, Out).
lit_codes([0'{, 0'{|R], Acc, Out) :- !, lit_codes(R, [0'{|Acc], Out).
lit_codes([0'{|R], [C|Acc], Out) :-
    append(Ds, [0'}|Rest], R), Ds \== [], maplist([D]>>code_type(D, digit), Ds), !,
    number_codes(N, Ds), N1 is N - 1, length(More, N1), maplist(=(C), More),
    append(More, [C|Acc], Acc1), lit_codes(Rest, Acc1, Out).
lit_codes([C|R], Acc, Out) :- lit_codes(R, [C|Acc], Out).
split_on_comma(Cs, Parts) :- split_on_comma_(Cs, [], Parts).
split_on_comma_([], Cur, [P]) :- reverse(Cur, P0), trim_codes(P0, P).
split_on_comma_([0',|R], Cur, [P|Ps]) :- !, reverse(Cur, P0), trim_codes(P0, P), split_on_comma_(R, [], Ps).
split_on_comma_([C|R], Cur, Ps) :- split_on_comma_(R, [C|Cur], Ps).
trim_codes(Cs, T) :- atom_codes(A, Cs), normalize_space(codes(T), A).
code_number(Cs, N) :- Cs \== [], maplist([D]>>code_type(D, digit), Cs), !, number_codes(N, Cs).
code_number(Cs, N) :-
    append(H, [Hc], Cs), memberchk(Hc, [0'h, 0'H]), H = [F|_], code_type(F, digit),
    maplist([D]>>code_type(D, xdigit(_)), H), atom_codes(A, H), atom_concat('0x', A, X), atom_number(X, N).

qchars([0''|Cs]) --> "'", "'", !, qchars(Cs).  % '' escaped quote
qchars([C|Cs]) --> [C], { C \= 0'' }, !, qchars(Cs).
qchars([]) --> [].

% Whitespace and comments
ws --> [C], { C =< 32 }, !, ws.
ws --> "!", comment_body, !, ws.
ws --> "|", line_continuation, !, ws.
ws --> [].

% Whitespace that doesn't cross newlines (for same-line constructs)
ws_nonnl --> [C], { C =< 32, C \= 10, C \= 13 }, !, ws_nonnl.
ws_nonnl --> [].

line_continuation --> "\n", !.
line_continuation --> [C], { C \= 0'\n }, !, line_continuation.

comment_body --> "\n", !.
comment_body --> [_], !, comment_body.
comment_body --> [].
