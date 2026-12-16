%============================================================
% lts.pl - Labeled transition systems for Clarion programs
%
% A model is a Prolog module that describes one Clarion form or
% library as a labeled transition system (S, L, -->):
%
%   initial(-S)            the state when the window opens / DLL loads
%   step(S0, S) --> [L]    one DCG rule per label: guard, then transform
%   label(?L)              the finite sample of labels to explore (a label
%                          may hold an unbound result that step//2 binds)
%   observe(+S, -Pairs)    the Clarion variables a state stands for
%   clarion(+L, -How)      how to make the Clarion program do L:
%                            events(Evs)      ACCEPT-loop events
%                            call(P, As, R)   procedure call returning R
%                            unchecked(Why)   the simulator cannot do it
%   mode(+S, -Mode)        the control state S belongs to (for diagrams)
%   edge(+L, -Text)        the text for L in a diagram
%
% The states reached from initial/1 by label/1 are explored breadth
% first. Given the Clarion source, the program runs in the simulator in
% lock-step with the model, and after every transition the observed
% variables must agree.
%============================================================

:- module(lts, [
    transition/4,        % transition(+Model, +S0, ?Label, -S)
    run/3,               % run(+Model, ?Labels, -S)
    explore/2,           % explore(+Model, -Graph)
    explore/3,           % explore(+Model, :LabelFilter, -Graph)
    graph_size/3,        % graph_size(+Graph, -States, -Transitions)
    nondeterministic/3,  % nondeterministic(+Graph, -S, -Label)
    counterexample/3,    % counterexample(+Graph, :Property, -Labels)
    conforms/3,          % conforms(+Model, +ClarionSource, -Report)
    conforms/4,          % conforms(+Model, :LabelFilter, +ClarionSource, -Report)
    mermaid/3            % mermaid(+Model, +Graph, -String)
]).

:- use_module(library(assoc)).
:- use_module(library(aggregate)).
:- use_module('../unified/clarion', [parse_clarion/2, bridge/2, init_session/2, call_procedure/5]).
:- use_module('../unified/simulator_state', [get_var/3, set_var/4, empty_state/1]).

:- meta_predicate explore(+, 1, -), counterexample(+, 1, -), conforms(+, 1, +, -).

%------------------------------------------------------------
% The transition relation
%------------------------------------------------------------

transition(M, S0, Label, S) :-
    phrase(M:step(S0, S), [Label]).

% run/3 accepts exactly the label sequences that are traces of the model.
run(M, Labels, S) :-
    M:initial(S0),
    run_(Labels, M, S0, S).

run_([], _, S, S).
run_([L|Ls], M, S0, S) :-
    transition(M, S0, L, S1),
    run_(Ls, M, S1, S).

%------------------------------------------------------------
% Exploration
%
% Graph = graph(States, Transitions):
%   States       list of Id-S, in breadth-first order
%   Transitions  list of t(Id0, Label, Id)
% The search is breadth first, so the first transition into a state
% lies on a shortest trace to it.
%------------------------------------------------------------

explore(M, Graph) :-
    explore(M, any_label, Graph).

any_label(_).

explore(M, Filter, graph(States, Trans)) :-
    search(M, Filter, none, States, Trans, _).

% Sim is none, or the simulator state paired with the model state. One
% simulator state is kept per model state: the first one that reached it.
search(M, Filter, Sim0, States, Trans, Findings) :-
    M:initial(S0),
    list_to_assoc([S0-0], Seen),
    search_([node(0, S0, Sim0)|Q], Q, 1, Seen, M, Filter, States, Trans, Findings).

search_(Front, Back, _, _, _, _, [], [], []) :-
    Front == Back, !.
search_([node(Id, S, Sim)|Front], Back, N0, Seen0, M, Filter, [Id-S|States], Trans, Findings) :-
    findall(L-S1, ( M:label(L), call(Filter, L), transition(M, S, L, S1) ), Succs),
    successors(Succs, Id, Sim, M, Back, Back1, N0, N, Seen0, Seen,
               Trans, Trans1, Findings, Findings1),
    search_(Front, Back1, N, Seen, M, Filter, States, Trans1, Findings1).

successors([], _, _, _, B, B, N, N, Seen, Seen, T, T, F, F).
successors([L-S1|Rest], Id, Sim, M, B0, B, N0, N, Seen0, Seen,
           [t(Id, L, Id1)|T0], T, F0, F) :-
    lockstep(Sim, M, L, S1, Sim1, Verdict),
    ( Verdict == ok -> F0 = F1 ; F0 = [finding(Id, L, Verdict)|F1] ),
    (   get_assoc(S1, Seen0, Id1)
    ->  B1 = B0, N1 = N0, Seen1 = Seen0
    ;   Id1 = N0, N1 is N0 + 1,
        put_assoc(S1, Seen0, Id1, Seen1),
        B0 = [node(Id1, S1, Sim1)|B1]
    ),
    successors(Rest, Id, Sim, M, B1, B, N1, N, Seen1, Seen, T0, T, F1, F).

graph_size(graph(States, Trans), NS, NT) :-
    length(States, NS),
    length(Trans, NT).

% Two different results of the same label in the same state.
nondeterministic(graph(States, Trans), S, L) :-
    sort(Trans, Sorted),
    append(_, [t(Id, L, A), t(Id, L, B)|_], Sorted),
    A \== B,
    memberchk(Id-S, States).

% The labels of a shortest trace to a reachable state without Property.
% Fails when every explored state has it.
counterexample(graph(States, Trans), Property, Labels) :-
    member(Id-S, States),
    \+ call(Property, S), !,
    trace_to(Id, Trans, Labels).

trace_to(Id, Trans, Labels) :- trace_to(Id, Trans, [], Labels).

trace_to(0, _, Ls, Ls) :- !.
trace_to(Id, Trans, Ls0, Ls) :-
    memberchk(t(From, L, Id), Trans),
    trace_to(From, Trans, [L|Ls0], Ls).

%------------------------------------------------------------
% Conformance with the Clarion source
%
% conforms(+M, +Source, -Report):
%   report{states, transitions, checked, unchecked, divergences}
%   checked      how many transitions ran in the simulator and were compared
%   unchecked    sorted Label-Why pairs the simulator did not run
%   divergences  divergence(Trace, Expected, Got), shortest trace first
%
% This checks both directions on the explored labels: the simulator is
% deterministic, so agreeing after each transition means each side
% matches the other's step. It does not check the guards: the simulator
% accepts an event for a disabled control, which real Clarion never sends.
%------------------------------------------------------------

conforms(M, Source, Report) :-
    conforms(M, any_label, Source, Report).

conforms(M, Filter, Source, report{states: NS, transitions: NT, checked: NC,
                                   unchecked: Unchecked, divergences: Divs}) :-
    sim_start(Source, Sim),
    M:initial(S0),
    M:observe(S0, Expected0),
    sim_observe(Sim, Expected0, Got0),
    ( Got0 == Expected0 -> Divs = Divs1 ; Divs = [divergence([], Expected0, Got0)|Divs1] ),
    search(M, Filter, Sim, States, Trans, Findings),
    graph_size(graph(States, Trans), NS, NT),
    aggregate_all(count, ( member(finding(_, _, V), Findings), V \= differs(_, _) ), NotRun),
    NC is NT - NotRun,
    findall(L-Why, member(finding(_, L, unchecked(Why)), Findings), Us),
    sort(Us, Unchecked),
    findall(divergence(Labels, Exp, Got),
            ( member(finding(Id, L, differs(Exp, Got)), Findings),
              trace_to(Id, Trans, Prefix),
              append(Prefix, [L], Labels) ),
            Divs1).

lockstep(none, _, _, _, none, ok) :- !.
lockstep(lost, _, _, _, lost, lost) :- !.    % this state was first reached by an unchecked label
lockstep(Sim, M, L, S1, Sim1, Verdict) :-
    M:clarion(L, How),
    M:observe(S1, Expected),
    (   How = unchecked(_)
    ->  Sim1 = lost, Verdict = How
    ;   sim_do(How, Sim, Sim1, Result),
        sim_observe(Sim1, Expected, Got),
        (   Result == ok, Got == Expected
        ->  Verdict = ok
        ;   Verdict = differs(Expected, Result-Got)
        )
    ).

% sim(Kind, State): Kind is form(AcceptBody) for a PROGRAM, dll for a MEMBER.
sim_start(Source, sim(Kind, State)) :-
    parse_clarion(Source, AST), !,
    bridge(AST, program(map(Map), Globals, code(Main), Procs)), !,
    (   append(Before, [accept(Body)|_], Main)
    ->  Kind = form(Body),
        empty_state(E0),
        simulator:init_map_protos(Map, E0, E1),
        simulator:init_procedures(Procs, E1, E2),
        simulator:init_globals(Globals, E2, E3),
        clarion:init_event_constants(E3, E4),
        simulator:exec_statements(Before, E4, E5, normal),
        set_var('__LTS_OPEN__', 1, E5, State)
    ;   Kind = dll,
        init_session(Source, State)
    ).

% The ACCEPT loop returns when its events run out and also on BREAK. A last
% event that sets __LTS_OPEN__ tells the two apart: after BREAK it is not read.
sim_do(events(Events), sim(form(Body), S0), sim(form(Body), S), ok) :-
    append(Events, [set('__LTS_OPEN__', 1)], Queue),
    set_var('__LTS_OPEN__', 0, S0, S1),
    clarion:set_event_queue(Queue, S1, S2),
    simulator:exec_statements([accept(Body)], S2, S, _), !.
sim_do(call(Proc, Args, R), sim(dll, S0), sim(dll, S), Result) :-
    call_procedure(S0, Proc, Args, R1, S), !,
    ( R1 == R -> Result = ok ; Result = returned(R1) ).

% Pairs are Variable-Value; the variable window_open is the ACCEPT loop itself.
sim_observe(sim(_, State), Expected, Got) :-
    findall(Name-V, ( member(Name-_, Expected), sim_value(Name, State, V) ), Got).

sim_value(window_open, State, V) :- !, get_var('__LTS_OPEN__', State, V).
sim_value(Name, State, V) :- ( get_var(Name, State, V0) -> V = V0 ; V = undefined ).

%------------------------------------------------------------
% Mode diagram: the graph with the states of one mode merged
%
% An edge means some state of the mode has that transition. Labels that
% never leave a mode go in a note, to keep the drawing readable.
%------------------------------------------------------------

mermaid(M, graph(States, Trans), String) :-
    States = [_-S0|_],
    M:mode(S0, Mode0),
    findall(Id-Mode, ( member(Id-S, States), M:mode(S, Mode) ), IdModes),
    list_to_assoc(IdModes, ModeOf),
    findall(e(A, B, Text),
            ( member(t(I, L, J), Trans),
              get_assoc(I, ModeOf, A), get_assoc(J, ModeOf, B),
              M:edge(L, Text) ),
            Es0),
    sort(Es0, Es),
    with_output_to(string(String),
        ( format("stateDiagram-v2~n"),
          format("    [*] --> ~w~n", [Mode0]),
          forall(( bagof(T, member(e(A, B, T), Es), Ts), A \== B ),
                 ( atomic_list_concat(Ts, ', ', Line),
                   format("    ~w --> ~w : ~w~n", [A, B, Line]) )),
          forall(bagof(T, member(e(A, A, T), Es), Ts),
                 ( format("    note right of ~w~n        stays on~n", [A]),
                   forall(member(T, Ts), format("        ~w~n", [T])),
                   format("    end note~n") ))
        )).
