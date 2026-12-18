%% clarion_ado.pl - a stand-in for a Clarion ADO command class (COM ADO), in Prolog.
%%
%% A real ADO class (e.g. IMSClass ADOClass) is COM and cannot run in the simulator.
%% This module implements its methods through the simulator's native_method/6 hook,
%% against a read-only ODBC connection, for every class registered with
%% ado_register_class/1:
%%   ExecQuery(SQL, *Group|*Queue)   result rows, mapped by column name
%%   ExecQuery(*Queue|*Group, From)  'select <the target's field names> ' & From
%%   ExecQuery(SQL)                  a command: logged, NOT run
%%   FetchNext()                     next row into the group/record; false at the end
%%   FetchAll()                      every row ADDed to the queue
%%   ExecScalarQuery(SQL)            first column of the first row, or 0
%%   ExecCommand(SQL)                logged, NOT run
%%   ClearQuery()
%%   GetRowCount(From)               select count(*) From
%%
%% Read only: the connection only ever runs SELECTs and sp_describe_first_result_set. Writes a
%% harness wants to see are kept in memory (ado_insert/2, ado_update/5) and applied to every
%% query that names the table, as a derived table
%%   (select <columns, changed ones as CASE> from T union all select <added rows>).
%% The database is never written to.
%%
%% Mapping a column to the target: a field with the column's name (or declared NAME('col'));
%% else a group with that name (a FILE record's datetime GROUP, or a queue field declared
%% LIKE one), whose DATE and TIME fields get the datetime's parts. NULL leaves the field cleared.
%%
%% Setup:  ado_set_connector(Goal)    Goal called as call(Goal, Conn) opens the ODBC connection;
%%                                    default: the ODBC connection string in $CLARION_ADO_CONNECTION
%%         ado_register_class(Name)   Clarion class whose methods this module implements
%% Also exported: the record/row helpers a harness class needs for its own methods.

:- module(clarion_ado,
          [ ado_set_connector/1, ado_register_class/1, ado_conn/1,
            ado_reset/0, ado_insert/2, ado_update/5, ado_log/2,
            ado_run/3, ado_table_columns/2, ado_identity_column/2, ado_sql_lit/2,
            ado_store_row/5, ado_record_values/4, ado_put_fields/4,
            ado_same_value/2, ado_conv/4, ado_text/2,
            ado_ref_target/3, ado_file_named/3, ado_file_table/3, ado_last_part/2
          ]).

:- use_module(library(odbc)).
:- use_module(library(pcre)).
:- use_module(library(http/json)).
:- use_module(library(apply)).
:- use_module(library(lists)).
:- use_module(simulator_state).
:- use_module(clarion_types, [coerce/4, type_default/3]).
:- use_module(clarion_dates, [date_days/2, time_centis/2, days_date/2, centis_time/2]).

:- multifile simulator:native_method/6.
:- dynamic ado_class/1, ado_connector/1.

%!  ado_register_class(+Name) is det.
%   The Clarion class Name (spelled as in the source, matched ignoring case) is implemented here.
ado_register_class(Name) :- upcase_atom(Name, U), ( ado_class(U) -> true ; assertz(ado_class(U)) ).

%!  ado_set_connector(:Goal) is det.
%   call(Goal, -Conn) opens the ODBC connection, the first time one is needed.
ado_set_connector(Goal) :- retractall(ado_connector(_)), assertz(ado_connector(Goal)), nb_setval(ado_conn, none).

:- nb_setval(ado_conn, none).

ado_conn(C) :- nb_current(ado_conn, C), C \== none, !.
ado_conn(C) :-
    (   ado_connector(G) -> call(G, C)
    ;   getenv('CLARION_ADO_CONNECTION', CS), odbc_driver_connect(CS, C, [silent(true)])
    ),
    nb_setval(ado_conn, C).

%% --- in-memory writes ---
%% ado_ins: Table-[Row] rows added (Row: list of Column=Value; Value a number, text,
%%          timestamp/7, or bytes(Atom) for a binary column).
%% ado_upd: Table-[upd(KeyCol, KeyVal, Column, Value)] columns changed in existing rows.
%% Every query that names the table reads it through a derived table with both applied.
ado_reset :- nb_setval(ado_ins, []), nb_setval(ado_upd, []), nb_setval(ado_cursor, none), nb_setval(ado_log, []).
:- initialization(ado_reset).
ado_insert(T, Row) :- nb_getval(ado_ins, A0), ( selectchk(T-Rs, A0, A1) -> true ; Rs = [], A1 = A0 ),
    append(Rs, [Row], Rs1), nb_setval(ado_ins, [T-Rs1|A1]).
ado_update(T, KC, KV, C, V) :- nb_getval(ado_upd, A0), ( selectchk(T-Us, A0, A1) -> true ; Us = [], A1 = A0 ),
    exclude([upd(KC1, KV1, C1, _)]>>(KC1 == KC, KV1 == KV, C1 == C), Us, Us0),
    append(Us0, [upd(KC, KV, C, V)], Us1), nb_setval(ado_upd, [T-Us1|A1]).
ado_log(Kind, Text) :- nb_getval(ado_log, L), append(L, [Kind-Text], L1), nb_setval(ado_log, L1),
    ( getenv('ADO_TRACE', _) -> get_time(T), sub_atom(Text, 0, _, _, T80) -> true ; true ),
    ( var(T80) -> true ; ( atom_length(Text, Len), Len > 160 -> sub_atom(Text, 0, 160, _, Sh) ; Sh = Text ), format(user_error, "[ado ~3f] ~w ~w~n", [T, Kind, Sh]) ).

%% ado_table_columns(+T, -Cols): [Name-Type] in column order (Type: the SQL data_type)
ado_table_columns(T, Cols) :- atom_concat(cols_, T, K), nb_current(K, Cols), !.
ado_table_columns(T, Cols) :-
    ado_conn(C), atom_concat(cols_, T, K),
    format(atom(Q), "select column_name, data_type from information_schema.columns where table_name = '~w' order by ordinal_position", [T]),
    findall(N-Ty, odbc_query(C, Q, row(N, Ty)), Cols), nb_setval(K, Cols).
ado_identity_column(T, Col) :-
    ado_conn(C), format(atom(Q), "select name from sys.columns where object_id = object_id('~w') and is_identity = 1", [T]),
    odbc_query(C, Q, row(Col)), !.

ado_sql_lit(V, 'NULL') :- var(V), !.
ado_sql_lit('$null$', 'NULL') :- !.
ado_sql_lit(bytes(B), L) :- !, atom_codes(B, Cs), maplist([C, H]>>format(atom(H), '~|~`0t~16r~2+', [C]), Cs, Hs),
    atomic_list_concat(['0x'|Hs], L0), ( L0 == '0x' -> L = 'NULL' ; L = L0 ).
ado_sql_lit(V, L) :- number(V), !, format(atom(L), '~w', [V]).
ado_sql_lit(timestamp(Y,Mo,D,H,Mi,S,_), L) :- !, format(atom(L), "'~|~`0t~d~4+-~|~`0t~d~2+-~|~`0t~d~2+ ~|~`0t~d~2+:~|~`0t~d~2+:~|~`0t~d~2+'", [Y,Mo,D,H,Mi,S]).
ado_sql_lit(V, L) :- format(atom(A), '~w', [V]), atomic_list_concat(Ps, '\'', A), atomic_list_concat(Ps, '\'\'', E), format(atom(L), "'~w'", [E]).

memory_tables(Ts) :- nb_getval(ado_ins, I), nb_getval(ado_upd, U),
    findall(T, ( member(T-L, I), L \== [] ; member(T-L, U), L \== [] ), Ts0), sort(Ts0, Ts).

%% derived(+T, -Sql): (select <columns, each changed one as a CASE on its row's key> from T
%%                     union all select <each added row>)
derived(T, Sql) :-
    ado_table_columns(T, Cols),
    ( nb_getval(ado_upd, U), memberchk(T-Us, U) -> true ; Us = [] ),
    ( nb_getval(ado_ins, I), memberchk(T-Rs, I) -> true ; Rs = [] ),
    findall(Sel, ( member(Col-_, Cols), col_select(Col, Us, Sel) ), Sels), atomic_list_concat(Sels, ', ', SelList),
    findall(Ins, ( member(R, Rs),
                   findall(L, ( member(Col-_, Cols), ( memberchk(Col=V, R) -> true ; V = '$null$' ), ado_sql_lit(V, L) ), Ls),
                   atomic_list_concat(Ls, ', ', VL), format(atom(Ins), 'select ~w', [VL]) ), Inss),
    format(atom(Base), 'select ~w from ~w', [SelList, T]),
    atomic_list_concat([Base|Inss], ' union all ', Body),
    format(atom(Sql), '(~w)', [Body]).
col_select(Col, Us, Sel) :-
    findall(W, ( member(upd(KC, KV, C, V), Us), C == Col, ado_sql_lit(KV, KL), ado_sql_lit(V, VL),
                 format(atom(W), 'when ~w = ~w then ~w', [KC, KL, VL]) ), Ws),
    (   Ws == [] -> format(atom(Sel), '[~w]', [Col])
    ;   atomic_list_concat(Ws, ' ', WL), format(atom(Sel), 'case ~w else [~w] end as [~w]', [WL, Col, Col])
    ).

%% with_memory_tables(+SQL, -SQL1): each "from|join T [alias]" of a table with in-memory
%% writes reads the derived table
with_memory_tables(SQL, SQL1) :- memory_tables(Ts), foldl(with_memory_table, Ts, SQL, SQL1).
with_memory_table(T, SQL, SQL1) :-
    derived(T, D),
    format(string(Re), "(?i)\\b(from|join)\\s+(?:dbo\\.)?\\[?~w\\]?(?![\\w.])(?:\\s+(?:as\\s+)?(?!(?:where|order|left|right|inner|outer|join|on|group|cross|full|union|having)\\b)([A-Za-z_]\\w*))?", [T]),
    rewrite(SQL, Re, T, D, Parts), atomic_list_concat(Parts, SQL1).
rewrite(S, Re, T, D, [Pre, Rep|Rest]) :-
    re_matchsub(Re, S, M, [capture_type(range)]), !,
    get_dict(0, M, St-Len), sub_atom(S, 0, St, _, Pre),
    get_dict(1, M, KS-KL), sub_atom(S, KS, KL, _, Kw),
    ( get_dict(2, M, AS-AL), AL > 0 -> sub_atom(S, AS, AL, _, Alias) ; Alias = T ),
    format(atom(Rep), '~w ~w ~w', [Kw, D, Alias]),
    End is St + Len, sub_atom(S, End, _, 0, After),
    rewrite(After, Re, T, D, Rest).
rewrite(S, _, _, _, [S]).

is_select(SQL) :- re_match("(?i)^\\s*select\\b", SQL).

%% ado_run(+SQL, -Cols, -Rows): Rows are row(V1, ..., Vn) in the order of Cols.
%% The query runs as select (<SQL> for json path, include_null_values): one long text value
%% with the column names, so no column-order rules of the ODBC driver apply. Datetimes come
%% back as ISO text and become timestamp/7; bits become 0/1; NULL is '$null$'.
ado_run(SQL0, Cols, Rows) :-
    with_memory_tables(SQL0, SQL),
    ado_conn(C),
    format(atom(Q), 'select (~w for json path, include_null_values) as J', [SQL]),
    catch(findall(Part, odbc_query(C, Q, row(Part)), Parts0), E,
          ( format(user_error, "[ado] failed: ~w~n", [SQL0]), throw(E) )),
    exclude(==('$null$'), Parts0, Parts), atomic_list_concat(Parts, Json),
    (   Json == ''
    ->  Objs = []
    ;   setup_call_cleanup(open_string(Json, In), json_read(In, Objs), close(In))
    ),
    (   Objs = [json(KVs)|_] -> findall(K, member(K=_, KVs), Cols) ; Cols = [] ),
    ( Objs == [] -> Bin = [] ; binary_cols(SQL, Bin) ),
    findall(Row, ( member(json(KV), Objs),
                   findall(V, ( member(K=J, KV), ( memberchk(K, Bin), J \= @(_) -> base64(V, J) ; json_val(J, V) ) ), Vs),
                   Row =.. [row|Vs] ), Rows),
    length(Rows, NR), format(atom(T), '~w rows: ~w', [NR, SQL0]), ado_log(query, T).

%% FOR JSON gives binary columns as base64. The columns of that type come from the server's
%  description of the query; their values are decoded back to bytes, which Clarion reads
%  through the STRING the column fills (e.g. a GROUP,DIM OVER it).
binary_cols(SQL, Cols) :-
    atomic_list_concat(Ps, '\'', SQL), atomic_list_concat(Ps, '\'\'', Esc),
    format(atom(Q), 'select name from sys.dm_exec_describe_first_result_set(N\'~w\', null, 0) where system_type_name like \'%binary%\' or system_type_name in (\'image\', \'timestamp\', \'rowversion\')', [Esc]),
    ado_conn(C), findall(N, odbc_query(C, Q, row(N)), Cols).

json_val(@(null), '$null$') :- !.
json_val(@(true), 1) :- !.
json_val(@(false), 0) :- !.
json_val(N, N) :- number(N), !.
json_val(S, timestamp(Y,Mo,D,H,Mi,Se,0)) :-
    re_matchsub("^(?<y>\\d{4})-(?<mo>\\d\\d)-(?<d>\\d\\d)(T(?<h>\\d\\d):(?<mi>\\d\\d):(?<s>\\d\\d)(\\.\\d+)?)?$", S, M, []), !,
    maplist(M/[K, V]>>( get_dict(K, M, X), X \== "" -> number_string(V, X) ; V = 0 ), [y,mo,d,h,mi,s], [Y,Mo,D,H,Mi,Se]).
json_val(S, A) :- atom_string(A, S).

%% --- the methods ---
target(var(N), S, N) :- catch(struct_values(N, S, _, _), _, fail).

simulator:native_method(Class, M, Args, S0, S, R) :-
    upcase_atom(Class, UC), ado_class(UC),
    upcase_atom(M, U), ado_method(U, Args, S0, S, R).

ado_method('EXECQUERY', [A1, A2|_], S0, S, 1) :-
    target(A1, S0, T), !,                               % ExecQuery(Target, FromSQLSource)
    simulator:eval_expr_st(A2, S0, S, From0), ado_text(From0, From),
    struct_values(T, S, Fields, _),
    findall(F, member(field(F, _, _), Fields), Names0), select_names(T, S, Names0, Names),
    atomic_list_concat(Names, ', ', NL),
    format(atom(SQL), 'select ~w ~w', [NL, From]),
    query_into(T, SQL).
ado_method('EXECQUERY', [A1|Rest], S0, S, Ok) :-
    simulator:eval_expr_st(A1, S0, S, SQL0), ado_text(SQL0, SQL),
    (   is_select(SQL)
    ->  ( Rest = [A2|_], target(A2, S, T) -> true ; T = none ),
        query_into(T, SQL), Ok = 1
    ;   ado_log(not_run, SQL), nb_setval(ado_cursor, none), Ok = 1
    ).
ado_method('FETCHNEXT', _, S0, S, R) :-
    nb_getval(ado_cursor, Cur),
    (   Cur = cursor(T, Cols, [Row|Rows]), T \== none
    ->  ado_store_row(T, Cols, Row, S0, S), nb_setval(ado_cursor, cursor(T, Cols, Rows)), R = 1
    ;   S = S0, R = 0
    ).
ado_method('FETCHALL', _, S0, S, 1) :-
    nb_getval(ado_cursor, Cur),
    (   Cur = cursor(T, Cols, Rows), T \== none
    ->  foldl(add_row(T, Cols), Rows, S0, S), nb_setval(ado_cursor, cursor(T, Cols, []))
    ;   S = S0
    ).
ado_method('EXECSCALARQUERY', [A|_], S0, S, V) :-
    simulator:eval_expr_st(A, S0, S, Q0), ado_text(Q0, Q),
    ( is_select(Q), ado_run(Q, _, [Row|_]), arg(1, Row, V0), V0 \== '$null$' -> ( atom(V0), atom_number(V0, V) -> true ; V = V0 ) ; V = 0 ).
ado_method('EXECCOMMAND', [A|_], S0, S, 0) :-
    simulator:eval_expr_st(A, S0, S, Q0), ado_text(Q0, Q), ado_log(not_run, Q).
ado_method('CLEARQUERY', _, S, S, 0) :- nb_setval(ado_cursor, none).
ado_method('GETROWCOUNT', [A], S0, S, N) :-
    simulator:eval_expr_st(A, S0, S, Q0), ado_text(Q0, Q),
    ( is_select(Q) -> format(atom(SQL), 'select count(*) as N from (~w) as Counted', [Q]) ; format(atom(SQL), 'select count(*) as N ~w', [Q]) ),
    ado_run(SQL, _, [Row|_]), arg(1, Row, N).

ado_text(V, A) :- ( string(V) -> atom_string(A, V) ; atom(V) -> A = V ; format(atom(A), '~w', [V]) ).

%% A queue field that a LIKE(PRE:Group) expanded is selected by the group's name.
select_names(T, S, Names0, Names) :-
    ( group_of(T, S, Groups) -> true ; Groups = [] ),
    foldl(sel_name(Groups), Names0, [], Rev), reverse(Rev, Names).
sel_name(Groups, F, Acc, Acc1) :-
    (   member(G-Leaves, Groups), memberchk(F, Leaves)
    ->  ( memberchk(G, Acc) -> Acc1 = Acc ; Acc1 = [G|Acc] )
    ;   Acc1 = [F|Acc]
    ).

query_into(T, SQL) :- ado_run(SQL, Cols, Rows), nb_setval(ado_cursor, cursor(T, Cols, Rows)).

group_of(T, S, Groups) :- file_info(T, S, file_groups, Groups).

% A column is the field declared with NAME('column'), else the field of that label.
column_field(Named, Col, F) :- ( member(F0-C, Named), same_name(C, Col) -> F = F0 ; F = Col ).

file_info(T, S, Kind, Info) :-
    get_vars(S, Vars),
    (   parse_prefixed_name(T, P, F), same_name(F, 'Record'), find_file_by_prefix(P, S, file_state(FN, _, _, _, _, _, _, _))
    ->  true
    ;   FN = T
    ),
    K =.. [Kind, FN], memberchk(var(K, Info), Vars).

add_row(T, Cols, Row, S0, S) :-
    ado_store_row(T, Cols, Row, S0, S1),
    simulator_builtins:builtin_call('ADD', [var(T)], S1, S, _).

ado_store_row(T, Cols, Row, S0, S) :-
    struct_values(T, S0, Fields, _),
    findall(V, ( member(field(_, Ty, Sz), Fields), type_default(Ty, Sz, V) ), Vals0),
    ( group_of(T, S0, Groups) -> true ; Groups = [] ),
    ( file_info(T, S0, file_columns, Named) -> true ; Named = [] ),
    Row =.. [_|Vs],
    maplist(column_field(Named), Cols, Fs),
    foldl(put_col(Fields, Groups), Fs, Vs, Vals0, Vals),
    struct_store(T, Vals, S0, S).

put_col(_, _, _, '$null$', Vals, Vals) :- !.
put_col(Fields, Groups, Col, V, Vals0, Vals) :-
    (   field_index(Col, Fields, I)
    ->  nth0(I, Fields, field(_, Ty, Sz)), ado_conv(Ty, Sz, V, X), replace_nth0(I, Vals0, X, Vals)
    ;   member(G-Leaves, Groups), same_name(G, Col)
    ->  foldl(put_leaf(Fields, V), Leaves, Vals0, Vals)
    ;   Vals = Vals0                                  % no such field: ignored, as by name
    ).
put_leaf(Fields, V, Leaf, Vals0, Vals) :-
    field_index(Leaf, Fields, I), nth0(I, Fields, field(_, Ty, Sz)),
    ado_conv(Ty, Sz, V, X), replace_nth0(I, Vals0, X, Vals).

ado_conv(Ty, _, timestamp(Y,Mo,D,_,_,_,_), X) :- upcase_atom(Ty, 'DATE'), !, date_days(date(Y,Mo,D), X).
ado_conv(Ty, _, timestamp(_,_,_,H,Mi,Se,_), X) :- upcase_atom(Ty, 'TIME'), !, time_centis(time(H,Mi,Se), X).
ado_conv(Ty, _, date(Y,Mo,D), X) :- upcase_atom(Ty, 'DATE'), !, date_days(date(Y,Mo,D), X).
ado_conv(Ty, Sz, V0, X) :-
    ( atom(V0), atom_number(V0, N), numeric_type(Ty) -> V = N ; V = V0 ),
    coerce(Ty, Sz, V, X).
numeric_type(Ty) :- upcase_atom(Ty, U), \+ memberchk(U, ['STRING', 'CSTRING', 'PSTRING', 'BSTRING', 'ASTRING']).


%% --- record <-> row helpers, for harness classes ---
ado_ref_target(var(N), S, T) :- !, get_vars(S, Vars),
    (   alias_of(N, Vars, T1) -> ado_ref_target(var(T1), S, T)
    ;   memberchk(var(N, ref(file(F))), Vars) -> T = F
    ;   T = N
    ).
ado_ref_target(string(N), _, N) :- !.
ado_ref_target(X, _, X).
ado_file_named(N, S, N) :- get_file_state(N, S, _), !.
ado_file_named(N, S, F) :- get_files(S, Fs), member(file_state(F, _, _, _, _, _, _, _), Fs), same_name(F, N), !.
ado_last_part(N, L) :- ado_text(N, A), atomic_list_concat(Ps, ':', A), last(Ps, L).
% The table of a FILE: its NAME without a schema (dbo.T is T), as the queries name it
ado_file_table(File, S, Table) :- get_vars(S, Vars), memberchk(var(file_name(File), T0), Vars), ado_text(T0, T1),
    atomic_list_concat(Parts, '.', T1), last(Parts, Table).

%% ado_record_values(+File, +S, +Table, -Row): the record buffer as Column=Value, per the table's
%% columns: the field with NAME(column) or that label; a datetime column from its GROUP's
%% DATE and TIME fields (0 is NULL); a binary column as bytes(...). Others are NULL.
ado_record_values(File, S, Table, Row) :-
    get_file_state(File, S, file_state(_, _, _, Fields, _, Buf, _, _)),
    ( file_info(File, S, file_columns, Named) -> true ; Named = [] ),
    ( file_info(File, S, file_groups, Groups) -> true ; Groups = [] ),
    ado_table_columns(Table, Cols),
    findall(C=V, ( member(C-Ty, Cols), column_value(C, Ty, Fields, Buf, Named, Groups, V) ), Row).
column_value(C, Ty, Fields, Buf, Named, _, V) :-
    column_field(Named, C, F), field_index(F, Fields, I), !, nth0(I, Buf, X),
    (   memberchk(Ty, [binary, varbinary, image]) -> ado_text(X, B), V = bytes(B)
    ;   memberchk(Ty, [timestamp, rowversion]) -> V = '$null$'
    ;   atom(X) -> atom_codes(X, Cs), trim_right(Cs, Ts), atom_codes(V, Ts)
    ;   string(X) -> string_codes(X, Cs), trim_right(Cs, Ts), atom_codes(V, Ts)
    ;   V = X
    ).
column_value(C, _, Fields, Buf, _, Groups, V) :-
    member(G-Leaves, Groups), same_name(G, C), !,
    findall(Tf-X, ( member(L, Leaves), field_index(L, Fields, I), nth0(I, Fields, field(_, Tf0, _)), upcase_atom(Tf0, Tf), nth0(I, Buf, X) ), LVs),
    ( memberchk('DATE'-D, LVs) -> true ; D = 0 ), ( memberchk('TIME'-Tm, LVs) -> true ; Tm = 0 ),
    (   D =:= 0 -> V = '$null$'
    ;   days_date(D, date(Y, Mo, Dd)), ( Tm > 0, centis_time(Tm, time(H, Mi, Se)) -> true ; H = 0, Mi = 0, Se = 0 ),
        V = timestamp(Y, Mo, Dd, H, Mi, Se, 0)
    ).
column_value(_, _, _, _, _, _, '$null$').
trim_right(Cs, Ts) :- reverse(Cs, R), drop_spaces(R, R1), reverse(R1, Ts).
drop_spaces([0' |R], R1) :- !, drop_spaces(R, R1).
drop_spaces(R, R).

%% A value as read from the DB and as the record holds it: NULL is 0 or blank; numbers by value;
%% datetimes to the second; text without trailing blanks.
ado_same_value(A, B) :- A == B, !.
ado_same_value('$null$', B) :- !, ( B == '' ; number(B), B =:= 0 ; B == bytes('') ).
ado_same_value(A, '$null$') :- !, ado_same_value('$null$', A).
ado_same_value(timestamp(Y,Mo,D,H,Mi,S,_), timestamp(Y,Mo,D,H,Mi,S,_)) :- !.
ado_same_value(A, B) :- num(A, NA), num(B, NB), !, NA =:= NB.
ado_same_value(A, B) :- atomic(A), atomic(B), ado_text(A, TA), ado_text(B, TB), atom_codes(TA, CA), atom_codes(TB, CB),
    trim_right(CA, X), trim_right(CB, X).
num(X, X) :- number(X), !.
num(X, N) :- atom(X), atom_number(X, N).

%% ado_put_fields(+Rec, +[Field=Value], +S0, -S): set fields of a record, keeping the others
ado_put_fields(Rec, FVs, S0, S) :-
    struct_values(Rec, S0, Fields, Vals0),
    foldl([F=V, A0, A]>>( field_index(F, Fields, I), nth0(I, Fields, field(_, Ty, Sz)), ado_conv(Ty, Sz, V, X), replace_nth0(I, A0, X, A) ), FVs, Vals0, Vals),
    struct_store(Rec, Vals, S0, S).
