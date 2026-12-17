# clarion_sim: guide for coding agents

`clarion_sim` is a SWI-Prolog pack that parses and runs Clarion 4GL source. This file is
for agents using the pack in another project. `README.md` has the full module map.

If this directory is an installed pack, read the source here but do not edit it: an
upgrade replaces it. To change the simulator, work in https://github.com/dg1an3/ALGT,
where `simulators/clarion/AGENTS.md` has the maintainer notes.

## Finding the source

The Prolog and Logtalk source is the reference. Print its directory with:

```bash
swipl -g "use_module(library(clarion_sim)),clarion_sim_source_dir(D),writeln(D)" -t halt
```

| Question | Read |
|----------|------|
| What does the API export? | `clarion.pl` (module header) |
| Does this syntax parse, and to what? | `clarion_parser.pl`, `clarion_preproc.pl` |
| How does the parser's AST become the one that runs? | `ast_bridge.pl` |
| How does a statement or procedure call run? | `simulator.pl` |
| Which built-in functions exist? | `simulator_builtins.pl` |
| How are values converted and compared? | `clarion_types.pl` |
| How do files and ODBC tables behave? | `storage_backend.pl`, `storage_*.lgt` |
| How are windows and events simulated? | `ui_backend.pl`, `ui_*.lgt` |
| What do traces and exports contain? | `execution_tracer.pl` |

The `test_*.pl` files are the best source of examples. Many of them read sample projects
that are only in the ALGT repository, so they do not all pass in an installed pack.

## Using it

Run one procedure. `Source` is the text of the module, not a file name:

```prolog
:- use_module(library(clarion_sim)).

?- read_file_to_string('MathLib.clw', Source, []),
   exec_procedure(Source, 'MathAdd', [2, 3], Result).
```

Keep state between calls by passing each session on to the next call:

```prolog
?- init_session(Source, S0),
   call_procedure(S0, 'Open', [], _, S1),
   call_procedure(S1, 'AddReading', [1, 100], Result, S2).
```

`init_session(Source, S0, [include_dirs(Dirs), defines(Pairs)])` sets where `INCLUDE`
files are found and the `Name=Value` pairs that COMPILE and OMIT test.

Run a PROGRAM with simulated window events:

```prolog
?- exec_program(Source, [set('SensorID', 42), 5, 7], Result).
```

`set(Name, Value)` fills a field. A number is the window control that was pressed, counted
from 1 in the order the controls' `USE` attributes appear. `Result` is the final value of
the program's variable named `Result`, or 0 if there is none. Use `exec_program_state/3`
for the whole final state.

## What to expect

- Give procedure names to the API exactly as the source spells them.
- `parse_clarion/2` fails, without a message or position, on source it cannot parse. To
  find the cause, cut the source down until it parses.
- A procedure that does not exist throws `undefined_procedure(Name)`.
- A prototype in a `MODULE` whose source is not loaded throws
  `unresolved_external(Name, Module)`. Supply its result with
  `with_external_stubs(['Name' = Value], Goal)`.
- Strings come back as Prolog strings. Pass them in as atoms.
- Inspect a trace (`get_execution_path/1`, `get_execution_graph/1` and the rest) before
  `stop_trace/1`, which clears the recorded data.
- Both `library(clarion_sim)` and `simulator.pl` export `run_file/1`. Import only what you
  need from `simulator.pl`, for example `use_module(Path, [run_file_traced/2])`.

## Limits

The simulator follows its authors' understanding of Clarion. Parts were compared with
compiled DLLs, but much was not checked against the compiler. Do not present a simulator
result as proof of what a compiled program does, above all for medical software.

Known differences:

- `ROUND(x, order)` treats `order` as a number of decimals. In Clarion it is a power of ten.
- `a ^ b` does not parse.
- Integer division truncates inside expressions.
- COMPILE and OMIT conditions see only the `defines` option, not EQUATE values.
