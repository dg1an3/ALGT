%============================================================
% test_ado.pl - clarion_ado: the ADO command class stand-in.
%
% Included by test_unified.pl. No database is needed: the table's columns are
% stubbed, and the cases run no query.
%============================================================

:- use_module(clarion_ado).

test_ado :-
    format("~nclarion_ado (ADO command class stand-in):~n"),
    ado_register_class('AdoTestClass'),
    ado_reset,
    ok('a text value is quoted and its quotes doubled', ( ado_sql_lit('it\'s', L1), L1 == '\'it\'\'s\'' )),
    ok('NULL and numbers', ( ado_sql_lit('$null$', 'NULL'), ado_sql_lit(7, '7') )),
    ok('a binary value is hex', ( ado_sql_lit(bytes('AB'), L2), L2 == '0x4142' )),
    ok('a datetime is a SQL literal', ( ado_sql_lit(timestamp(2026,1,2,3,4,5,0), L3), L3 == '\'2026-01-02 03:04:05\'' )),
    ok('NULL equals 0 and blank', ( ado_same_value('$null$', 0), ado_same_value('$null$', '') )),
    ok('trailing blanks and number spelling do not differ', ( ado_same_value('ab  ', ab), ado_same_value('12', 12) )),
    ok('different values differ', \+ ado_same_value(1, 2)),
    nb_setval(cols_AdoT, ['Id'-int, 'Name'-varchar]),
    ado_insert('AdoT', ['Id'=2, 'Name'=bob]),
    ado_update('AdoT', 'Id', 1, 'Name', ann),
    clarion_ado:with_memory_tables('select Name from dbo.AdoT a where a.Id = 1', Sql),
    ok('a query on a table with in-memory writes reads a derived table', sub_atom(Sql, _, _, _, 'union all select 2, \'bob\'')),
    ok('a changed column is a CASE on its row key', sub_atom(Sql, _, _, _, 'case when Id = 1 then \'ann\' else [Name] end as [Name]')),
    ok('the table alias is kept', sub_atom(Sql, _, _, _, ') a where')),
    ok('a query on another table is left alone', ( clarion_ado:with_memory_tables('select 1 from Other', S2), S2 == 'select 1 from Other' )),
    ado_reset,
    ado_src(Src),
    init_session(Src, S0),
    call_procedure(S0, 'Cmd', [], R, _),
    check('a command is not run; the method returns 0', R, 0),
    nb_getval(ado_log, Log),
    check('and the command is logged', Log, [not_run-'delete from AdoT']).

ado_src("  MEMBER()
AdoTestClass CLASS,TYPE
ExecCommand PROCEDURE(STRING s),LONG
  END
  MAP
    Cmd(),LONG
  END
Cmd PROCEDURE
c AdoTestClass
  CODE
  RETURN(c.ExecCommand('delete from AdoT'))
").

ok(Label, Goal) :- ( catch(Goal, _, fail) -> R = true ; R = false ), check(Label, R, true).
