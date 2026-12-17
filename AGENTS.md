# ALGT

Guidance for AI coding agents working in this repository. `CLAUDE.md` and `GEMINI.md`
import this file, so shared guidance goes here, not in them.

ALGT combines formal verification of medical imaging algorithms with simulators for
legacy languages, mainly Clarion (a 4GL for database applications): Prolog programs
parse Clarion source, run it, and compare the results with the compiled DLLs.

Before changing the Clarion simulator, read `simulators/clarion/unified/CLAUDE.md`. It
holds the architecture notes, AST translation rules, language semantics and fix history.

## Development Environment Check

`algt-devenv.dsc.yaml` (DSC v3) defines the required development environment on Windows.
**On every session start**, check it:

```bash
bash check_devenv.sh     # summary of: dsc config test --file algt-devenv.dsc.yaml
```

Tell the user about any resource not in the desired state before proceeding with other
work. On macOS and Linux the script reports that `dsc` is missing. That is expected: only
the Clarion builds, the DLL tests and the CDB traces need Windows.

## Technology Stack

- **Clarion 11.1**: 4GL language, compiles to 32-bit Windows DLLs/EXEs
- **SWI-Prolog**: Algorithm verification, model checker and simulators
- **Logtalk**: Object-oriented Prolog extension (domain models, simulator storage and UI backends)
- **Python 3.11 (32-bit)**: ctypes interop with Clarion DLLs
- **MSBuild**: Clarion project builds (.cwproj)

## Repository Structure

- **Main modules:** `algt_tests/`, `library/`, `model_checker/`, `simulators/`
- **Test inputs for the simulators:** `samples/` (Clarion, Pascal, Lazarus, F#, LLVM IR and Logtalk sources)
- **Experimental:** `experimental/` (MCP servers)
- **Utilities:** `tools/`

### ALGT Verification
- `algt_tests/` — Formal verification of geometric algorithms (beam volume, mesh, margins)
- `library/` — Reusable vector, coordinate-system and DICOM predicates, copied from `algt_tests/pl/`
- `model_checker/` — Concurrent operation verification

### Simulators — `simulators/`
- `clarion/` — Clarion simulator (below)
- `pascal/`, `fsharp/`, `llvm/`, `c34gl/` — Object Pascal/Lazarus, F#, LLVM IR and C3/4GL simulators

### Clarion Simulator (Prolog) — `simulators/clarion/`
- `unified/` — Unified simulator combining DCG parser + modular execution engine (storage dispatch, scenario DSL, execution tracer with ML exports)
- `lts/` — Clarion GUI and business logic as labeled transition systems, compared with the simulator on every explored transition (`test_lts.pl`)

### Clarion Projects (compiled, tested) — `samples/clarion/`
- `hello-world/` — Simple PROGRAM exe
- `python-dll/` — DLL with exported functions callable from Python
- `diagnosis-store/` — DOS flat-file CRUD DLL with Python wrapper
- `sensor-data/` — Sensor readings DLL, primary trace comparison test case
- `stats-calc/` — Statistical calculations DLL
- `odbc-store/` — ODBC DLL with SQL Server LocalDB
- `clarion_examples/` — Reference .clw files (syntax documentation)

### Clarion GUI Projects — `samples/clarion/`
- `form-demo/` — GUI form with WINDOW/ACCEPT event loop + FormLib DLL for CDB tracing
- `form-cli/` — CLI form with EventReader, .evt file format
- `treatment-offset/` — Treatment offset entry with direction dropdowns, sign-flip, ISqrt magnitude

### Other Samples — `samples/`
- `pascal/` — Pascal/Modula-2 corpus and the HelloMUZAQ form
- `lazarus/` — Treatment-management app (Lazarus + PostgreSQL)
- `llvm/` — LLVM IR files and the sources they were compiled from
- `fsharp/` — F# language and domain demos
- `domain_models/` — Logtalk domain models and workflows
  - `imaging_services/` — Image import manager, protocol definitions
  - `subject_image_domain_model/` — Subject image domain
  - `treatment_image_domain_model/` — Treatment image domain
  - `appointment_domain_model/` — Appointment domain

### Experimental — `experimental/`
- `mcp_servers/` — MCP server implementations
  - `prolog/` — Prolog MCP server
  - `erlang/` — Erlang MCP server
  - `elixir/` — Elixir MCP server
  - `python_dll/` — Python MCP server wrapping Clarion DLLs via ctypes

### Supporting
- `docs/` — Documentation, published to GitHub Pages by `.github/workflows/pages.yml`. A page needs Jekyll front matter to appear on the site
- `tools/dcg_ebnf.pl` — Converts a DCG grammar to Mermaid railroad diagrams

### File types
- `.clw` — Clarion source; `.inc` — Clarion include files; `.cwproj` — Clarion project; `.exp` — DLL export definitions
- `.pl` — Prolog; `.lgt` — Logtalk
- `.evt` — GUI events for `form-cli`

## Clarion Basics

- A source file starts with `PROGRAM` (an EXE) or `MEMBER` (a module or DLL). Data declarations follow, then a `MAP` of procedure prototypes, then `CODE`
- `PROCEDURE` defines a procedure, with its own data before its `CODE`. `ROUTINE` is a local block run with `DO`
- Types include `STRING`, `CSTRING`, `LONG`, `SHORT` and `DECIMAL`. `GROUP`, `QUEUE`, `FILE` and `WINDOW` are structures, each closed by `END` or a period
- Control structures are `IF`, `LOOP` and `CASE`. An `ACCEPT` loop handles window events
- Names are case-insensitive. Fields are often written with a prefix, as in `Cust:CustomerID`

## Execution Trace Comparison

Strategy for verifying the Prolog interpreter produces the same behavior as compiled Clarion DLLs.

### Level 1: Procedure-level traces (implemented)

Both sides emit `CALL ProcName(args) -> result` lines and are compared with `diff`.

**Prolog side** (`simulators/clarion/unified/traces/trace_sensorlib.pl`):
- Uses `init_session`/`call_procedure` from unified `clarion.pl` module
- Outputs `CALL ProcName(args) -> result` format lines

**Python side** (`samples/clarion/sensor-data/trace_sensorlib.py`):
- `trace_call(lib, name, *args)` wraps each `ctypes` DLL call with logging
- Outputs the same `CALL name(args) -> result` format

**Comparison**:
```bash
diff <(cd samples/clarion/sensor-data && python trace_sensorlib.py | grep "^CALL") \
     <(cd simulators/clarion/unified && swipl -g "main,halt" traces/trace_sensorlib.pl | grep "^CALL.*->")
```

### Level 1b: CDB debugger traces (implemented)

Uses the Windows CDB debugger (from Windows SDK Debugging Tools) to set hardware breakpoints on the compiled DLL's exported functions, capturing arguments from the x86 stack and return values from `eax`. This provides ground-truth traces directly from the compiled binary — no Python wrapper instrumentation involved.

**Prerequisites**:
- CDB (x86): `C:\Program Files (x86)\Windows Kits\10\Debuggers\x86\cdb.exe`
- 32-bit Python (host process for loading the DLL via ctypes)

**How it works**:

1. CDB launches 32-bit Python as the debuggee
2. `sxe ld:SensorLib` breaks when the DLL is loaded by ctypes
3. Deferred breakpoints (`bu`) are set on each export symbol (e.g., `SensorLib!SSOpen`)
4. At each breakpoint, CDB reads arguments from the stack (`dd esp+4 L1` for first arg, `esp+8` for second, etc.) — this is the C calling convention where args are pushed right-to-left
5. `gu` (Go Up) executes the function to completion, then CDB reads the return value from `eax`
6. The trace is normalized to `CALL ProcName(args) -> result` and compared with the Prolog interpreter

**Key files** (`samples/clarion/sensor-data/`):
- `cdb_breakpoints.txt` — CDB command script with breakpoint definitions
- `cdb_trace_target.py` — Python script that loads the DLL (debuggee)
- `compare_cdb_prolog.py` — Automated comparison: runs both CDB and Prolog, parses traces, diffs

**Run the comparison**:
```bash
cd samples/clarion/sensor-data
python compare_cdb_prolog.py
```

**Example output**:
```
--- Comparison ---
  OK: CALL SSOpen() -> 0
  OK: CALL SSAddReading(1, 100, 50) -> 0
  OK: CALL SSAddReading(2, 200, 25) -> 0
  OK: CALL SSAddReading(3, 300, 10) -> 0
  OK: CALL SSCalculateWeightedAverage() -> 152
  OK: CALL SSCleanupLowReadings(150) -> 1
  OK: CALL SSCalculateWeightedAverage() -> 228
  OK: CALL SSClose() -> 0

RESULT: All 8 trace entries match!
```

**Adding breakpoints for new procedures**: In `cdb_breakpoints.txt`, add a line:
```
bu SensorLib!NewProc ".echo TRACE_ENTER NewProc; .echo   arg1(name)=; dd esp+4 L1; gu; .echo TRACE_EXIT NewProc eax=; r eax; gc"
```
For each `LONG` argument, read from `esp+4`, `esp+8`, `esp+c`, etc. (4 bytes per arg in C calling convention).

### Level 1c: CDB variable-level comparison (implemented)

Uses headless DLLs (FormLib, OffsetLib) that expose get/set operations on internal variables as named exports. CDB traces each function call with arguments and return values, then compares against a standalone Prolog trace that implements the same logic.

**Pattern**: Extract form logic into a DLL with exports like `Init`, `SetField(id, val)`, `CalcBtn`, `GetVar(id)`. CDB breaks on each export, reads args from the stack, captures return from `eax`.

**Key projects**:
- `samples/clarion/form-demo/` — FormLib with 5 variables (SensorID, Reading, Weight, Result, SensorType)
- `samples/clarion/treatment-offset/` — OffsetLib with 10 variables including direction sign-flip and ISqrt magnitude

**GUI-in-DLL pattern** (`OffsetForm.clw`): The WINDOW/ACCEPT loop runs inside a DLL procedure. Exported button handlers (OFDoCalc, OFDoClear) are called from the ACCEPT loop, so CDB traces each button click live during GUI interaction.

### Level 2: Statement-level traces (Prolog interpreter only)

The Prolog interpreter traces every statement: `assign`, `call`, `if` (with condition value and branch taken), `loop` enter/exit, `break`, and `return`. Enabled via `set_trace(on)`.

### Level 3: Instrumented Clarion source (future)

Insert `TraceLog('label')` calls at key points in `.clw` source, compare trace point sequences with `diff`.

## Clarion Projects Detail

### hello-world/ (`samples/clarion/`)
Simple Clarion EXE that displays a message box. Uses `PROGRAM` keyword.

### python-dll/ (`samples/clarion/`)
Clarion DLL with exported functions called from Python via `ctypes`.

**Key files:** `MathLib.clw`, `MathLib.cwproj`, `test_mathlib.py`

**Build & test:**
```bash
cd samples/clarion/python-dll
/c/Windows/Microsoft.NET/Framework/v4.0.30319/MSBuild.exe MathLib.cwproj
cp ../hello-world/bin/ClaRUN.dll bin/
~/.pyenv/pyenv-win/versions/3.11.9-win32/python.exe test_mathlib.py
```

**Important:** Clarion 11 produces 32-bit DLLs, so a 32-bit Python is required (`3.11.9-win32`).

### diagnosis-store/ (`samples/clarion/`)
Clarion DLL with DOS flat-file storage for cancer diagnosis records.

**Key files:** `DiagnosisStore.clw`, `diagnosis_store.py`, `test_diagnosis_store.py`

**Key lessons learned:**
- `*CSTRING` params with `C` calling convention pass a hidden `LONG length` before each string pointer on the stack
- File drivers need `<Library>` (not `<FileDriver>`) in `.cwproj`
- Struct passing: `LONG` pointer param + `MemCopy` via `RtlMoveMemory`

### sensor-data/ (`samples/clarion/`)
Clarion DLL with DOS flat-file sensor readings, weighted average calculations, and record cleanup.

**Key files:** `SensorLib.clw`, `test_sensorlib.py`, `trace_sensorlib.py`, `compare_cdb_prolog.py`, `cdb_breakpoints.txt`, `cdb_trace_target.py`

### form-demo/ (`samples/clarion/`)
Clarion EXE with a GUI form for sensor data entry. WINDOW/ACCEPT event loop.
Also includes FormLib DLL for CDB variable-level tracing (Level 1c).

**Key files:** `FormDemo.clw`, `FormDemo.cwproj`, `test_formdemo_gui.py`, `compare_traces.py`
**FormLib files:** `FormLib.clw`, `FormLib.cwproj`, `cdb_breakpoints.txt`, `cdb_trace_target.py`, `compare_cdb_prolog.py`, `trace_formlib.pl`

### form-cli/ (`samples/clarion/`)
CLI version of FormDemo using EventReader.clw and .evt event files.

**Key files:** `FormDemo_CLI.clw`, `EventReader.clw`, `FormDemo_CLI.cwproj`, `gui-to-cli.md`

### treatment-offset/ (`samples/clarion/`)
Treatment offset entry form with anterior/superior/lateral patient shifts, direction dropdowns with sign-flip normalization, and ISqrt magnitude calculation.

**Key files:**
- `TreatmentOffset.clw` — GUI PROGRAM with WINDOW/ACCEPT, direction dropdowns, sign-flip
- `OffsetLib.clw` — Headless DLL for CDB tracing (OLInit, OLSetField, OLCalcBtn, OLClearBtn, OLGetVar)
- `OffsetForm.clw` — GUI form hosted in DLL with exported button handlers (OFRunForm, OFDoCalc, OFDoClear, OFGetVar)
- `trace_offsetlib.pl` — Prolog trace with sign-flip and ISqrt
- `compare_cdb_prolog.py` — Automated CDB vs Prolog comparison
- `run_form_dll.py` — Launch GUI form from DLL (standalone or under CDB)

### odbc-store/ (`samples/clarion/`)
Clarion DLL with ODBC-based sensor reading storage using SQL Server.

**Key files:** `OdbcStore.clw`, `setup_db.py`, `test_odbcstore.py`

### unified/ (`simulators/clarion/`)
Unified SWI-Prolog/Logtalk Clarion simulator. DCG parser + AST bridge + modular execution engine with Logtalk-based pluggable storage backends (memory/CSV/ODBC via protocol dispatch), Logtalk UI backends, scenario DSL, and execution tracer with ML exports (PGM, PyMC, Stan, GNN-VAE).

**Key files:** `clarion.pl` (API), `clarion_parser.pl`, `ast_bridge.pl`, `simulator.pl`, `simulator_builtins.pl`, `simulator_eval.pl`, `simulator_control.pl`, `simulator_state.pl`, `simulator_classes.pl`, `execution_tracer.pl`, `scenario_dsl.pl`, `scenario_ahk.pl`, `storage_backend.pl` (Logtalk bridge), `ui_backend.pl` (Logtalk bridge), `storage_protocol.lgt`, `storage_memory.lgt`, `storage_csv.lgt`, `storage_odbc.lgt`, `storage_dispatcher.lgt`, `ui_protocol.lgt`, `ui_simulation.lgt`, `ui_dispatcher.lgt`, `loader.lgt`, `web_server.pl`, `test_unified.pl`

**Run tests:**
```bash
cd simulators/clarion/unified
swipl -g "main,halt" -t "halt(1)" test_unified.pl
```

**Call a procedure:**
```prolog
?- use_module(clarion).
?- read_file_to_string('../../../samples/clarion/python-dll/MathLib.clw', Src, []),
   init_session(Src, S0),
   call_procedure(S0, 'MathAdd', [2, 3], Result, S1).
```

**Add a Clarion construct:**
1. Extend the DCG in `clarion_parser.pl`
2. Translate it in `ast_bridge.pl`
3. Execute it in the matching `simulator*.pl` module
4. Add tests to `test_unified.pl`
5. Use it in the example projects (see "Examples follow the simulator")

## ALGT Components

### Algorithm Verification Tests (`algt_tests/`)
Formal verification of geometric algorithms for medical imaging:
- Beam Volume, Mesh Generation, Isodensity, Structure Projection, Margins, SSD

Run one with `swipl -s algt_tests/ALGT_BEAM_VOLUME.pl`.

### Model Checker (`model_checker/`)
Verifies interleaved concurrent operations to identify race conditions.

```bash
cd model_checker
swipl -g "run_tests,halt" -t "halt(1)" model_checker.pl
```

### MCP Servers (`experimental/mcp_servers/`)
Model Context Protocol server implementations for AI assistants (Prolog, Erlang, Elixir, Python).

### Python DLL MCP Server (`experimental/mcp_servers/python_dll/`)
Python-based MCP server that wraps a Clarion DLL, exposing its exported functions as MCP tools. Uses ctypes for DLL interop and PE parsing for export discovery. No external dependencies beyond the Python standard library.

**Key files:**
- `server.py` — MCP server implementing JSON-RPC 2.0 over stdio (newline-delimited JSON)
- `dll_wrapper.py` — Generic Clarion DLL wrapper with PE export parsing and ctypes call interface
- `test_client.py` — End-to-end test client (launches server, validates all tools)
- `start_server.sh` — Launch script (uses 32-bit Python)

**MCP Tools exposed:**
- `list_exports` — List all exported functions from the DLL
- `call_function` — Call an exported function by name with integer arguments
- `get_dll_info` — Get metadata about the loaded DLL

**Configuration:** `.mcp.json` in project root configures the server for Claude Code. Requires 32-bit Python (`3.11.9-win32`) since Clarion 11 produces 32-bit DLLs.

**Default DLL:** MathLib.dll from `samples/clarion/python-dll/bin/`. Pass a different DLL path as `argv[1]` to wrap any Clarion DLL.

**Run tests:**
```bash
cd experimental/mcp_servers/python_dll
~/.pyenv/pyenv-win/versions/3.11.9-win32/python.exe test_client.py
```

## Clarion DLL Conventions

- Use `MEMBER()` (no args) at top of `.clw` — not `PROGRAM`
- No standalone `CODE` section in MEMBER files — procedures follow directly after `MAP...END`
- Add `EXPORT` attribute to each procedure in the MAP for DLL exports
- Use `C` attribute for C calling convention (ctypes compatible)
- Use `NAME('...')` for clean export names
- Avoid naming procedures `Add` — conflicts with Clarion system intrinsic
- `.clw` files require CRLF line endings
- `ClaRUN.dll` must be alongside the built DLL at runtime

## Build System

- Clarion 11.1 installed at `C:\Clarion11.1\`
- MSBuild targets: `C:\Clarion11.1\bin\SoftVelocity.Build.Clarion.targets`
- Build with: `/c/Windows/Microsoft.NET/Framework/v4.0.30319/MSBuild.exe <project>.cwproj`

## Development Guidelines

### Prolog/Logtalk
- Use descriptive predicate names with underscores, and a comment saying what each is for
- Use DCG for parsing when appropriate
- Prefix Logtalk protocols with `i` (e.g., `iimage_import_manager`)

### Medical Software (ALGT)
- Correctness is critical for patient safety
- Geometric calculations must be precise
- Always maintain test coverage
- Don't weaken assertions without justification

### Examples follow the simulator
Every Clarion simulator enhancement ships with its use in the example projects,
so the simulator is only trusted on features that real-shaped code exercises:
- Use the new feature idiomatically in a **medical** example (the dH ports
  `dh-*` first, then `brimstone-*`, `penbeam-*`, `treatment-offset`,
  `diagnosis-store`, `bisim-template`) **and** a **RADAR** example
  (`radar-term`, `radar-modem`, `radar-picdb`).
- Add the export to the project's `.exp`, a check to its Python ctypes test,
  and the same scenario to `simulators/clarion/unified/test_examples.pl`.
- Add the feature to `FEATURES` in
  `simulators/clarion/unified/check_example_coverage.py`. CI runs it and fails
  on a feature no medical or RADAR example uses, and on a simulator builtin
  that no entry names. Waive a group only with the reason no idiomatic use
  exists there (for example, keyed files need a driver the DOS-driver DLLs
  don't link).
- The Windows build and ctypes tests can't run in CI; note in the PR whether
  you built the changed DLLs.
