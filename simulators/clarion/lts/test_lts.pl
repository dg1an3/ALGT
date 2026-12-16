%============================================================
% test_lts.pl - Tests for the Clarion LTS examples
%
% Run: swipl -g "main,halt" -t "halt(1)" test_lts.pl
%============================================================

:- use_module(lts).
:- use_module(third_party_offset, []).
:- use_module(modem, []).

:- dynamic failed/1.

source(third_party_offset, '../../../clarion_projects/treatment-offset/ThirdPartyOffset.clw').
source(modem,              '../../../clarion_projects/radar-modem/ModemLib.clw').

read_source(M, Src) :-
    source(M, Path),
    read_file_to_string(Path, Src, []).

check(Name, Goal) :-
    (   catch(Goal, E, ( print_message(error, E), fail ))
    ->  format("  ~w [PASS]~n", [Name])
    ;   format("  ~w [FAIL]~n", [Name]),
        assertz(failed(Name))
    ).

main :-
    test_offset,
    test_modem,
    test_planted_bugs,
    findall(F, failed(F), Fs),
    length(Fs, N),
    format("~n=== ~w failed ===~n", [N]),
    N =:= 0.

%------------------------------------------------------------
% Both models
%------------------------------------------------------------

test_model(M, G, Report) :-
    explore(M, G),
    graph_size(G, NS, NT),
    format("~n~w: ~w states, ~w transitions~n", [M, NS, NT]),
    check('each label has one result in each state', \+ nondeterministic(G, _, _)),
    read_source(M, Src),
    conforms(M, Src, Report),
    forall(( nth1(I, Report.divergences, D), I =< 3 ), format("  ~p~n", [D])),
    check('the Clarion source agrees after every checked transition', Report.divergences == []),
    check('the document has the current diagram', diagram_current(M, G)).

diagram_current(M, G) :-
    atom_concat(M, '.md', File),
    read_file_to_string(File, Doc, []),
    mermaid(M, G, Diagram),
    sub_string(Doc, _, _, _, Diagram), !.

% Labels is a trace of M, and Key is Value after it.
ends_with(M, Labels, Key, Value) :-
    run(M, Labels, S),
    get_dict(Key, S, Value).

% Property fails, and this is the shortest way to make it fail.
shortest_violation(G, Property, Labels) :-
    counterexample(G, Property, Found),
    ( Found == Labels -> true ; format("  found ~p~n", [Found]), fail ).

holds(G, Property) :-
    \+ ( counterexample(G, Property, Ls), format("  violated by ~p~n", [Ls]) ).

%------------------------------------------------------------
% GUI example: ThirdPartyOffset
%------------------------------------------------------------

test_offset :-
    M = third_party_offset,
    test_model(M, G, Report),
    check('every transition was checked', Report.checked =:= Report.transitions),

    check('a 3-4-5 shift',
          ends_with(M, [toggle(cm(x), 1), enter(cm(x), 30),
                        toggle(cm(y), 1), enter(cm(y), 40), ok], vector_length, 50)),
    check('OK is refused until an axis is known', \+ run(M, [ok], _)),
    check('a value is refused when its axis is not known',
          \+ run(M, [toggle(cm(x), 1), enter(cm(y), 40)], _)),
    check('a closed window accepts nothing', \+ run(M, [cancel, _], _)),
    check('a rejected rotation goes back to the prior value',
          ends_with(M, [toggle(deg(x), 1), select(deg(x)), enter(deg(x), -899),
                        select(deg(x)), enter(deg(x), 900)], angular_x, -899)),

    check('OK is enabled exactly when an axis is known', holds(G, M:ok_gate_correct)),
    check('rotations stay within the limit', holds(G, M:angles_in_range)),
    check('when OK is enabled, unknown axes are zero', holds(G, M:ok_implies_unknown_axes_zero)),

    % Source quirks
    check('an unknown axis can hold a value before the first checkbox',
          shortest_violation(G, M:unknown_axes_zero, [enter(cm(x), 30)])),
    check('the magnitude can be typed over',
          shortest_violation(G, M:magnitude_correct, [overtype_magnitude(7)])),
    explore(M, not_overtype, G1),
    check('without that, the magnitude is always right', holds(G1, M:magnitude_correct)),
    check('OK and Cancel end in the same state',
          ( run(M, [toggle(cm(x), 1), ok], S3), run(M, [toggle(cm(x), 1), cancel], S4), S3 == S4 )).

not_overtype(L) :- L \= overtype_magnitude(_).

%------------------------------------------------------------
% Business-logic example: ModemLib
%------------------------------------------------------------

test_modem :-
    M = modem,
    test_model(M, G, Report),
    G = graph(_, Trans),
    check('only ATH was not checked', Report.unchecked = [command(ath)/0-_]),
    check('every other transition was checked',
          ( aggregate_all(count, member(t(_, command(ath)/_, _), Trans), Ath),
            Report.checked =:= Report.transitions - Ath )),

    check('redialing a busy line gives up at the limit',
          run(M, [set_response(7)/0, dial_with_retry(12)/(-9)], _)),
    check('a wrong result is not a trace', \+ run(M, [set_response(7)/0, dial/5], _)),

    check('there is a baud rate exactly when connected', holds(G, M:baud_iff_connected)),

    % Source quirks
    check('a command result replaces the CONNECT result of a live line',
          shortest_violation(G, M:connected_implies_connect_result,
                             [set_response(1)/0, dial/1, set_response(0)/0, command(other)/0])),
    check('a CONNECT from a command does not connect',
          shortest_violation(G, M:connect_result_implies_connected,
                             [set_response(1)/0, command(other)/1])),
    check('a failed second call drops the line',
          ends_with(M, [set_response(5)/0, dial/5, set_response(7)/0, dial/7], connected, 0)).

%------------------------------------------------------------
% The conformance check finds bugs planted in the Clarion source
%------------------------------------------------------------

test_planted_bugs :-
    format("~nplanted bugs:~n"),
    check('copy-paste axis in the magnitude',
          caught(third_party_offset, shift_label,
                 "LinearZ * LinearZ", "LinearX * LinearX",
                 [toggle(cm(x), 1), enter(cm(x), 30)])),
    check('rotation limit off by one',
          caught(third_party_offset, x_rotation_label,
                 "LONG(899)", "LONG(900)",
                 [select(deg(x)), enter(deg(x), 900)])),
    check('wrong baud rate',
          caught(modem, modem_label, "BaudRate = 300", "BaudRate = 1200",
                 [set_response(1)/0, dial/1])).

% The first divergence reported is at the end of Labels.
caught(M, Filter, Old, New, Labels) :-
    read_source(M, Src),
    sub_string(Src, B, _, A, Old), !,
    sub_string(Src, 0, B, _, Head),
    sub_string(Src, _, A, 0, Tail),
    atomic_list_concat([Head, New, Tail], Bad0), atom_string(Bad0, Bad),
    conforms(M, Filter, Bad, Report),
    Report.divergences = [divergence(Found, _, _)|_],
    ( Found == Labels -> true ; format("  found ~p~n", [Found]), fail ).

shift_label(toggle(cm(_), _)).
shift_label(enter(cm(_), _)).

x_rotation_label(toggle(deg(x), _)).
x_rotation_label(select(deg(x))).
x_rotation_label(enter(deg(x), _)).

modem_label(_).
