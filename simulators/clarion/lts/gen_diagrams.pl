%============================================================
% gen_diagrams.pl - Print a model's mode diagram (Mermaid)
%
% Run: swipl -g "main,halt" -t "halt(1)" gen_diagrams.pl -- modem
% Paste the output into the mermaid block of <model>.md; test_lts.pl
% fails while the two differ.
%============================================================

:- use_module(lts).
:- use_module(third_party_offset, []).
:- use_module(modem, []).

main :-
    current_prolog_flag(argv, Argv),
    last(Argv, M),
    explore(M, G),
    mermaid(M, G, Diagram),
    write(Diagram).
