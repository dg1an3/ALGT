# Unified Clarion Simulator

SWI-Prolog simulator that parses and executes Clarion 4GL source files. Combines a proven DCG parser with a modular execution engine.

## Install

```prolog
?- pack_install(clarion_sim).
```

Requires SWI-Prolog 9 or later and the `logtalk` pack.

## Quick Start

```prolog
?- use_module(library(clarion_sim)).

?- Source = "  MEMBER()
  MAP
    MathAdd(LONG a, LONG b),LONG
  END

MathAdd PROCEDURE(LONG a, LONG b)
  CODE
  RETURN(a + b)
",
   exec_procedure(Source, 'MathAdd', [2, 3], Result).
% Result = 5
```

The pack is installed as plain source, so every module listed below can be read
directly. To find the directory:

```prolog
?- clarion_sim_source_dir(Dir).
```

The entry point is `clarion_sim.pl` in the prolog directory. It re-exports `clarion.pl`.

## Using it with a coding agent

The pack includes `AGENTS.md`, a guide to the source, the API and the known limits. Agents
do not look inside installed packs by themselves, so add this to the `AGENTS.md` or
`CLAUDE.md` of your own project:

```text
This project uses the clarion_sim SWI-Prolog pack. Before using it, run
  swipl -g "use_module(library(clarion_sim)),clarion_sim_source_dir(D),writeln(D)" -t halt
and read AGENTS.md in that directory. The Prolog source there is the reference.
```

## Module Overview

### Core Pipeline

| Module | Role |
|--------|------|
| `clarion_preproc.pl` | COMPILE/OMIT conditional-compile pre-pass (line-preserving) |
| `clarion_parser.pl` | DCG parser: tokenizes and parses Clarion source files into a simple AST |
| `ast_bridge.pl` | Translates simple parser AST into the modular engine's AST format |
| `clarion.pl` | Unified API (`parse_clarion`, `exec_procedure`, `init_session`, `call_procedure`, `exec_program`) |

### Execution Engine

| Module | Role |
|--------|------|
| `simulator.pl` | Main executor: statement dispatch, procedure calls, ACCEPT loop |
| `simulator_eval.pl` | Expression evaluator (arithmetic, comparisons, logical ops) |
| `simulator_builtins.pl` | Built-in functions (SIZE, ERRORCODE, CLIP, LEFT, UPPER, etc.) |
| `simulator_state.pl` | Variable state management (get/set, scoping) |
| `simulator_control.pl` | Control flow (BREAK, CYCLE, EXIT, RETURN) via exceptions |
| `simulator_classes.pl` | OOP support (class instances, method dispatch) |
| `clarion_types.pl` | Value conversion and comparison for declared types |
| `clarion_arrays.pl` | Arrays (DIM) |
| `clarion_dates.pl` | Standard dates and times |
| `clarion_ado.pl` | Stand-in for an ADO command class: read-only ODBC queries, in-memory writes, `native_method/6` methods (`ado_register_class/1`) |
| `clarion_overlay.pl` | Variables laid over the bytes of a STRING (OVER) |

### Storage Backends

| Module | Role |
|--------|------|
| `storage_backend.pl` | Storage dispatch: routes file ops to the appropriate backend |
| `storage_protocol.lgt` | Interface that every storage backend implements |
| `storage_dispatcher.lgt` | Chooses the backend from the file's DRIVER attribute |
| `storage_memory.lgt` | In-memory record storage (default for testing) |
| `storage_csv.lgt` | CSV file-backed storage |
| `storage_odbc.lgt` | ODBC/SQL database storage |
| `loader.lgt` | Loads the Logtalk storage and UI backends |

### UI Simulation

| Module | Role |
|--------|------|
| `ui_backend.pl` | UI backend abstraction |
| `ui_protocol.lgt` | Interface that every UI backend implements |
| `ui_dispatcher.lgt` | Routes UI operations to the backend, and holds the event queue |
| `ui_simulation.lgt` | Headless backend for WINDOW/ACCEPT loops |

### Tracing & Analysis

| Module | Role |
|--------|------|
| `execution_tracer.pl` | Execution trace capture, DAG construction, ML exports (PyTorch Geometric, PGM, PyMC, Stan, GNN-VAE) |
| `templates` | Directory of Python templates loaded by `execution_tracer.pl` (`analyze_paths.py`, `gnn_vae.py`) |
| `traces` | Directory of scripts that trace sample programs for comparison with the compiled DLLs |
| `compare_cdb_unified.py` | Three-way trace comparison: CDB debugger vs unified simulator vs original simulator |

### Diagrams and Web UI

| Module | Role |
|--------|------|
| `ast_mermaid.pl` | Mermaid sequence diagrams from the parsed AST |
| `clarion_html.pl` | HTML rendering of a WINDOW |
| `web_server.pl` | Web pages showing sample source and its parsed AST |

### Bisimulation

| Module | Role |
|--------|------|
| `bisimulation.pl` | Framework relating simulator states to compiled DLL states |
| `state_graph_lemmas.pl` | Checkable lemmas for the state change under each event |

### Scenario DSL

| Module | Role |
|--------|------|
| `scenario_dsl.pl` | YAML-like scenario definitions for automated testing |
| `scenario_ahk.pl` | AutoHotKey script generation from scenarios |

### Tests

The main test suite is `test_unified.pl`. It reads sample Clarion projects that are
not part of the pack, so run it from a clone of the ALGT repository, as with the
trace and comparison scripts. From the simulators/clarion/unified directory:

```bash
swipl -g "main,halt" -t "halt(1)" test_unified.pl
```

## API

```prolog
% One-shot procedure execution
exec_procedure(Source, ProcName, Args, Result).

% Stateful session (DLL simulation)
init_session(Source, Session).
call_procedure(Session, ProcName, Args, Result, Session2).

% Full program execution (GUI/event simulation)
exec_program(Source, Events, Result).
```

## Execution Tracing

Tracing is built into the simulator. Wrap any execution with `start_trace`/`stop_trace` to capture a detailed event log and execution DAG.

### Basic usage

```prolog
% Load the simulator, then the tracer from its source directory
:- use_module(library(clarion_sim)).
:- clarion_sim_source_dir(Dir),
   directory_file_path(Dir, execution_tracer, Tracer),
   use_module(Tracer).

% Wrap any execution
?- start_trace,
   exec_procedure(Source, 'MyProc', [1, 2], Result),
   stop_trace(Trace).

% Trace is a dict: trace{events, duration, summary}

% Or run a PROGRAM from a file. This trace also has the graph, as Trace.graph
?- clarion_sim_source_dir(Dir),
   directory_file_path(Dir, simulator, Simulator),
   use_module(Simulator, [run_file_traced/2]).
?- run_file_traced('example.clw', Trace).
```

### Inspecting the trace

Call these, and the exports below, before `stop_trace`, which clears the recorded data.

```prolog
% After start_trace + some execution...

% Get the execution path (sequence of statements and branches)
?- get_execution_path(Path).

% Get all branch decisions (IF/CASE conditions and which way they went)
?- get_branch_decisions(Decisions).

% Get the history of a specific variable
?- get_variable_history('Counter', History).

% Get the full execution DAG (nodes = operations, edges = control + data flow)
?- get_execution_graph(Graph).

% Export the DAG as GraphViz DOT
?- get_execution_graph(Graph), graph_to_dot(Graph, DotString).
```

### What gets traced automatically

The simulator emits trace events during execution, with no source modification needed:

- **Assignments**: variable name, old value, new value, plus data-dependency edges
- **Branches**: IF/CASE conditions, the evaluated value, which branch was taken
- **Loops**: start/end, iteration count, condition values
- **Procedure calls**: name, arguments, return value

### ML exports

The execution DAG can be exported for machine learning pipelines:

```prolog
% PyTorch Geometric COO format
?- get_execution_graph(G), graph_to_edge_index(G, EdgeIndex, EdgeTypes).

% Probabilistic graphical model (Bayesian network over branches)
?- get_execution_graph(G), graph_to_pgm(G, PGM).

% Generate a complete PyMC + Stan package
?- get_execution_graph(G), graph_to_pgm(G, PGM),
   pgm_to_python_package(PGM, G, Files).
% Files = ['model_pymc.py'-Code, 'model.stan'-Code, 'graph.json'-Json, 'analyze_paths.py'-Script]

% Generate a GNN-VAE training package (for latent space learning over traces)
?- generate_gnn_vae_package([Graph1, Graph2, ...], Files).
% Files = ['traces.json'-DatasetJson, 'gnn_vae.py'-VAECode]
```

## License

This directory, published as the SWI-Prolog pack `clarion_sim`, is released
under the MIT License: see the LICENSE file. The rest of the ALGT repository
keeps the license in the repository root.
