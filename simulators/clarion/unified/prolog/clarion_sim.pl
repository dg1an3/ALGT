% clarion_sim.pl - pack entry point.
%
% The simulator's modules live in the pack root (one directory up) so that
% the repository's existing tests and scripts keep working. All sources are
% plain, readable .pl/.lgt files: see README.md for the module map.
%
% Usage:  ?- use_module(library(clarion_sim)).
%         ?- clarion_sim_source_dir(D).     % where to read the Prolog source

:- module(clarion_sim, [clarion_sim_source_dir/1]).
:- reexport('../clarion').

%!  clarion_sim_source_dir(-Dir) is det.
%   Directory containing the simulator's .pl and .lgt sources.
clarion_sim_source_dir(Dir) :-
    source_file(clarion_sim:clarion_sim_source_dir(_), File),
    file_directory_name(File, PrologDir),
    file_directory_name(PrologDir, Dir).
