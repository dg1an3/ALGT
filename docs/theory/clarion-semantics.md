---
title: Semantics of the Clarion Simulator
layout: default
parent: Theory
nav_order: 2
permalink: /theory/clarion-semantics.html
---

# Structural Operational Semantics of the Clarion Simulator

This document gives a Plotkin-style SOS description of the unified Clarion simulator
in [`simulators/clarion/unified/`](https://github.com/dg1an3/ALGT/tree/main/simulators/clarion/unified). The goal is not to
*specify* a semantics that the simulator must conform to — the simulator is the
specification — but to make the rule structure already implicit in the Prolog code
explicit, and to call out the places where the implementation departs from a clean
declarative reading.

The simulator is written in SWI-Prolog. SOS inference rules and Horn clauses share
the same shape (head ⇐ premises), so each `exec_statement/4` clause is essentially
an SOS rule with the turnstile rotated. The value of writing the rules out
separately is that it surfaces the operational concessions — cuts, clause ordering,
meta-level state operations — that the executable form has to make.

Rules are matched to the code by predicate name. Last checked against the code on
2026-12-16.

---

## 1. Configurations

### State

A simulator state σ is a 9-tuple (see `empty_state/1` in [simulator_state.pl](https://github.com/dg1an3/ALGT/blob/main/simulators/clarion/unified/simulator_state.pl)):

```
σ = ⟨V, P, O, F, ε, C, self, U, k⟩
```

| Component | Domain | Role |
|---|---|---|
| V | Var ⇀ Val | variable bindings |
| P | list of Procedure | procedure definitions (fixed after init) |
| O | list of String | accumulated output |
| F | list of FileState | file/queue contents and buffers |
| ε | ℤ | last error code |
| C | list of ClassDef | class definitions |
| self | none ∣ self_context(obj, cls, parent) | active method receiver |
| U | UIState | window stack, event queue, mode |
| k | none ∣ Continuation | for pausable ACCEPT |

### Control flag

```
κ ::= normal ∣ break ∣ cycle ∣ return ∣ return(v) ∣ exit
```

The control flag is threaded as the fourth argument to `exec_statement/4`. In a
textbook SOS this would appear as separate rule schemas per construct
(`⟨break; S⃗, σ⟩ ⇓ ⟨σ, break⟩`, etc.); the simulator uses a single judgment with κ
as data. The two formulations are equivalent.

### Values

```
v ::= n ∈ ℤ ∣ r ∈ ℝ ∣ s ∈ String
   ∣ null
   ∣ array(…)
   ∣ group_val(prefix, fields, vs)
   ∣ instance(class, props)
   ∣ ref(file(f))              -- a FILE or QUEUE reference
   ∣ alias(x)                  -- a by-reference parameter, standing for x
   ∣ picture(p)
```

### UI events

```
ev ::= set(x, v)              -- field entry, updates state without running body
     ∣ choice(name, i)         -- list-control selection
     ∣ accepted(name)          -- button-style commit, sets __EVENT__ = 1
     ∣ selected(name)          -- focus event, __EVENT__ = 2
     ∣ new_selection(name)     -- list re-selection, __EVENT__ = 17
     ∣ event(code, name)       -- any event, with its real Clarion code
     ∣ n ∈ ℤ                   -- legacy bare integer = button equate
     ∣ exec(S⃗)                 -- run statements in the procedure's scope, not the body
     ∣ probe(names)            -- print variables (inspection aid)
```

---

## 2. Judgments

| Judgment | Form | Meaning | Source |
|---|---|---|---|
| Expression eval (pure) | ⟨e, σ⟩ ⇓ v | side-effect-free | `eval_expr/3` in [simulator_eval.pl](https://github.com/dg1an3/ALGT/blob/main/simulators/clarion/unified/simulator_eval.pl) |
| Expression eval (effectful) | ⟨e, σ⟩ ⇓ ⟨v, σ'⟩ | subexpressions may contain calls | `eval_full_expr/4` in [simulator.pl](https://github.com/dg1an3/ALGT/blob/main/simulators/clarion/unified/simulator.pl) |
| Statement exec | ⟨S, σ⟩ ⇓ ⟨σ', κ⟩ | natural / big-step | `exec_statement/4` in [simulator.pl](https://github.com/dg1an3/ALGT/blob/main/simulators/clarion/unified/simulator.pl) |
| ACCEPT step | ⟨body, σ⟩ →ₐ ⟨body, σ'⟩ | small-step over event queue | `exec_accept_loop/5` in [simulator.pl](https://github.com/dg1an3/ALGT/blob/main/simulators/clarion/unified/simulator.pl) |

The `⇓` for statements is natural-style (no intermediate configurations); the only
small-step layer in the simulator is the ACCEPT loop, because it consumes UI events
one at a time from a queue that lives inside σ.U.

---

## 3. Expression rules

### Pure subset

```
─────────────────────────  E-Num         ─────────────────────────  E-Var
⟨number(n), σ⟩ ⇓ n                       ⟨var(x), σ⟩ ⇓ σ.V(x)


⟨e₁, σ⟩ ⇓ v₁    ⟨e₂, σ⟩ ⇓ v₂    v₂ ≠ 0
─────────────────────────────────────────  E-Div
⟨binop('/', e₁, e₂), σ⟩ ⇓ v₁ / v₂


⟨e₁, σ⟩ ⇓ v₁    ¬truthy(v₁)
────────────────────────────────────  E-And-Short
⟨binop('AND', e₁, e₂), σ⟩ ⇓ 0


⟨e₁, σ⟩ ⇓ v₁    truthy(v₁)
────────────────────────────────────  E-Or-Short
⟨binop('OR', e₁, e₂), σ⟩ ⇓ 1


⟨e, σ⟩ ⇓ v    truthy(v)
──────────────────────────  E-Not-False
⟨not(e), σ⟩ ⇓ 0
```

E-Div is Clarion-specific: division is decimal even between `LONG`s, so `7 / 2` is
3.5, and it is truncated only when the result is stored in an integer variable. When
the quotient of two integers is exact it stays an integer. Division by zero has no
rule, so the statement containing it fails (see Sequencing).

`AND` and `OR` do not evaluate their right operand when the left one decides the
result (`short_circuit/3`); `XOR` always evaluates both. truthy: a nonzero number, or
text that is not blank (`is_truthy/1`). All of these are in
[simulator_eval.pl](https://github.com/dg1an3/ALGT/blob/main/simulators/clarion/unified/simulator_eval.pl).

### Effectful subset

When a binop's operand contains a procedure call, evaluation threads σ from left to
right:

```
⟨e₁, σ⟩ ⇓ ⟨v₁, σ₁⟩    ⟨e₂, σ₁⟩ ⇓ ⟨v₂, σ₂⟩    eval_binop(op, v₁, v₂) = v
─────────────────────────────────────────────────────────────────────────  E-Binop-Effectful
⟨binop(op, e₁, e₂), σ⟩ ⇓ ⟨v, σ₂⟩
```

The short-circuit rules carry over: when v₁ decides an `AND` or `OR`, e₂ is not run,
its side effects do not happen, and the result state is σ₁.

This is precisely why `eval_full_expr` exists alongside `eval_expr`
(both are described in the simulator's [CLAUDE.md](https://github.com/dg1an3/ALGT/blob/main/simulators/clarion/unified/CLAUDE.md), "eval_full_expr for binop").
In the statement rules below, premises are written ⟨e, σ⟩ ⇓ v to keep them short; the
implementation uses the effectful judgment and passes the resulting state on.

---

## 4. Statement rules

### Sequencing

```
⟨S, σ⟩ ⇓ ⟨σ', normal⟩    ⟨S⃗, σ'⟩ ⇓ ⟨σ'', κ⟩
─────────────────────────────────────────────  Seq-Continue
⟨S; S⃗, σ⟩ ⇓ ⟨σ'', κ⟩


⟨S, σ⟩ ⇓ ⟨σ', κ⟩    κ ≠ normal
─────────────────────────────────  Seq-Abort
⟨S; S⃗, σ⟩ ⇓ ⟨σ', κ⟩
```

Direct counterpart of `exec_statements/4` in [simulator.pl](https://github.com/dg1an3/ALGT/blob/main/simulators/clarion/unified/simulator.pl).

Execution is deterministic: each statement commits to its first solution. A statement
with no applicable rule, such as one that reads an undefined variable, does not
backtrack. It throws `error(statement_failed(Summary), Stmt)` and the run stops.

### Assignment

```
⟨e, σ⟩ ⇓ v
─────────────────────────────────────────  Assign
⟨assign(x, e), σ⟩ ⇓ ⟨σ[x ↦ v], normal⟩
```

The substitution `σ[x ↦ v]` is *not* a simple variable update: it dispatches on the
form of `x` (by-reference parameter → the variable it stands for; prefix:field → file
buffer; prefix.field → group/instance; plain → variable map), and it converts `v` to
the declared type of `x`. See `get_var/3` and `set_var/4` in
[simulator_state.pl](https://github.com/dg1an3/ALGT/blob/main/simulators/clarion/unified/simulator_state.pl).

### Conditional

```
⟨c, σ⟩ ⇓ v    truthy(v)    ⟨S⃗ₜ, σ⟩ ⇓ ⟨σ', κ⟩
─────────────────────────────────────────────  If-Then
⟨if(c, S⃗ₜ, E⃗, S⃗ₑ), σ⟩ ⇓ ⟨σ', κ⟩


⟨c, σ⟩ ⇓ v    ¬truthy(v)    ⟨elsif(E⃗, S⃗ₑ), σ⟩ ⇓ ⟨σ', κ⟩
──────────────────────────────────────────────────────────  If-Else
⟨if(c, S⃗ₜ, E⃗, S⃗ₑ), σ⟩ ⇓ ⟨σ', κ⟩
```

with `elsif` recursing through the ELSIF chain — see
`exec_elsifs/5` in [simulator.pl](https://github.com/dg1an3/ALGT/blob/main/simulators/clarion/unified/simulator.pl).

### Loops

The five loop forms (`loop`, `loop_to`, `loop_times`, `loop_while`, `loop_until`)
share a control discipline: `break` becomes `normal` at the loop boundary, `cycle`
goes on to the next iteration, and `return`, `return(v)` and `exit` propagate outward.

```
⟨B⃗, σ⟩ ⇓ ⟨σ', break⟩
──────────────────────────────────  Loop-Break
⟨loop(B⃗), σ⟩ ⇓ ⟨σ', normal⟩


⟨B⃗, σ⟩ ⇓ ⟨σ', κ⟩    κ ∈ {return, return(v), exit}
──────────────────────────────────────────────────  Loop-Leave
⟨loop(B⃗), σ⟩ ⇓ ⟨σ', κ⟩


⟨B⃗, σ⟩ ⇓ ⟨σ', κ⟩    κ ∈ {normal, cycle}    ⟨loop(B⃗), σ'⟩ ⇓ ⟨σ'', κ'⟩
──────────────────────────────────────────────────────────────────────  Loop-Iter
⟨loop(B⃗), σ⟩ ⇓ ⟨σ'', κ'⟩
```

`loop_to` evaluates its from, to and step expressions once, then adds the step to the
loop variable between iterations; a negative step counts down, and a step of 0 is an
error. `loop_times` evaluates its count once. `loop_while` evaluates the condition
before each iteration; `loop_until` evaluates it after. See the `exec_loop_*`
predicates in [simulator.pl](https://github.com/dg1an3/ALGT/blob/main/simulators/clarion/unified/simulator.pl).

### CASE with range

```
⟨e, σ⟩ ⇓ v    ⟨e_lo, σ⟩ ⇓ lo    ⟨e_hi, σ⟩ ⇓ hi    lo ≤ v ≤ hi    ⟨S⃗, σ⟩ ⇓ ⟨σ', κ⟩
─────────────────────────────────────────────────────────────────────────────────────  Case-Range-Hit
⟨case(e, [case_of(range(e_lo, e_hi), S⃗) | rest], else), σ⟩ ⇓ ⟨σ', κ⟩
```

The non-range form requires `v = MatchVal` after evaluating each case label. Labels
are tried in order and the first match wins. The state changes of a call inside a
label are discarded. See `exec_case_traced/7` in [simulator.pl](https://github.com/dg1an3/ALGT/blob/main/simulators/clarion/unified/simulator.pl).

### Procedure call

This is the rule that requires the most care because the implementation has a
non-trivial scoping discipline. For a procedure `f` with a body in the program:

```
⟨args⃗, σ⟩ ⇓ ⟨vs⃗, σ₀⟩                        left to right; by-reference arguments give alias(x)
σ₁ = enter_frame(params, locals, σ₀)         the caller's own names are hidden
σ₂ = init_locals(locals, bind_params(params, vs⃗, σ₁))
⟨body, σ₂⟩ ⇓ ⟨σ₃, κ⟩
result = convert(return type of f, κ = return(v) ? v : none)
σ_out = copy_out(params, args⃗, leave_frame(σ₀, σ₃))
─────────────────────────────────────────────────────────────────────  Call
⟨call(f, args⃗), σ⟩ ⇓ ⟨σ_out, normal⟩  ⟹  result
```

The subtle piece is the frame. A procedure sees the globals and its own parameters
and locals, never its caller's. `enter_frame` records which names belong to the
callee and which globals they hide. `leave_frame` then builds the caller's variables
again: the callee's own names are dropped, the globals they hid get their old values
back, and writes to other globals *survive* (so a callee's `NextID += 1` persists in
the caller). Output, files, errcode and classes come from σ₃; self, U and k come from
σ₀.

A by-reference parameter is bound to `alias(x)`, so reads and writes go to `x`
directly. Where no alias is possible, for example when `x` is a local of the caller,
the parameter is bound by value and `copy_out` writes the final value back.

A procedure with a declared return type that returns nothing yields that type's empty
value. See `exec_call/5`, `exec_proc/9`, `enter_frame/4` and `leave_frame/3` in
[simulator.pl](https://github.com/dg1an3/ALGT/blob/main/simulators/clarion/unified/simulator.pl), and "Language Semantics" in [CLAUDE.md](https://github.com/dg1an3/ALGT/blob/main/simulators/clarion/unified/CLAUDE.md).

`DO routine` (`exec_routine/4`) runs in the scope of its procedure, plus the routine's
own `DATA` locals, which are removed when it ends. It rewrites `exit` to `normal` at
the routine boundary.

---

## 5. ACCEPT — the small-step layer

ACCEPT consumes events from σ.U.queue one at a time. Different event kinds have
different effects; we give the most representative ones.

### Field entry — body is *not* executed

```
σ.U.queue = set(x, v) :: q'    σ' = σ[x ↦ v, U.queue ↦ q']
─────────────────────────────────────────────────────────────  Accept-Field
⟨accept(body), σ⟩ →ₐ ⟨accept(body), σ'⟩
```

### Button press / accepted event — body runs with `__EVENT__ = 1`

```
σ.U.queue = accepted(n) :: q'
σ' = σ[U.queue ↦ q', __ACCEPTED__ ↦ σ.V(equate(n)), __EVENT__ ↦ 1]
⟨body, σ'⟩ ⇓ ⟨σ'', κ⟩    κ ∉ {break, return(_)}      (see the note below)
─────────────────────────────────────────────────────────────────────  Accept-Accepted
⟨accept(body), σ⟩ →ₐ ⟨accept(body), σ''⟩
```

`break` exits the ACCEPT (κ becomes `normal`); `return(v)` propagates through.

**Known gap.** The implementation checks only for `break` and `return(v)`. A bare
`RETURN` (κ = `return`) in the body does not leave the ACCEPT: the loop goes on to the
next event, and the statements after the ACCEPT still run. The same holds for `exit`.
The rule above describes the code as it is, not what Clarion should do.

### Empty queue — termination

```
σ.U.queue = []
─────────────────────────────────────────  Accept-Done
⟨accept(body), σ⟩ ⇓ ⟨σ, normal⟩
```

The `selected` and `new_selection` cases differ only in the `__EVENT__` value (2 and
17), and `event(code, name)` sets it to any code. See `exec_accept_loop/5` in
[simulator.pl](https://github.com/dg1an3/ALGT/blob/main/simulators/clarion/unified/simulator.pl).

---

## 6. SOS rules ↔ Horn clauses

Each rule above corresponds directly to one Prolog clause. As a worked example,
Loop-Iter:

```
⟨B⃗, σ⟩ ⇓ ⟨σ', κ⟩    κ ∈ {normal, cycle}    ⟨loop(B⃗), σ'⟩ ⇓ ⟨σ'', κ'⟩
──────────────────────────────────────────────────────────────────────
⟨loop(B⃗), σ⟩ ⇓ ⟨σ'', κ'⟩
```

…is, modulo the if-then-else that combines all the loop-control cases into one
clause:

```prolog
exec_loop_infinite(Body, StateIn, StateOut, Control) :-
    exec_statements(Body, StateIn, State1, BodyControl),
    ( BodyControl = break -> StateOut = State1, Control = normal
    ; BodyControl = exit -> StateOut = State1, Control = exit
    ; BodyControl = return -> StateOut = State1, Control = return
    ; BodyControl = return(V) -> StateOut = State1, Control = return(V)
    ; exec_loop_infinite(Body, State1, StateOut, Control)
    ).
```

(`exec_loop_infinite/4` in [simulator.pl](https://github.com/dg1an3/ALGT/blob/main/simulators/clarion/unified/simulator.pl))

The conclusion of the rule is the head; the premises are the body. The tail call
`exec_loop_infinite(Body, State1, ...)` is the recursive premise of Loop-Iter.

---

## 7. Where the implementation departs from declarative SOS

A faithful SOS reading of the Prolog requires acknowledging four operational
concessions:

**Cuts (`!`) in `exec_statement` clauses.** Each clause cuts once its head has
matched, and the sequencing rule commits to the first solution. In SOS terms this
means rules are tried in textual order with later rules silently overridden — not the
"any rule whose conclusion matches may fire" non-determinism a declarative reading
would expect.

**Clause ordering matters.** Same point from the other direction. The last
`exec_statement` clause matches any statement: it prints an "Unimplemented statement"
warning and continues. Were it moved up, it would shadow every rule below it.

**Procedure frames are meta-level.** The Call rule hides and restores variables, which
the implementation realizes by partitioning and rebuilding the variable list
(`enter_frame/4`, `leave_frame/3`). These are Horn clauses, but they are not naturally
rule-shaped — they operate on σ as data rather than treating σ as the conclusion's
environment.

**ACCEPT's small-step structure is implicit.** The ACCEPT rules above use →ₐ to
emphasize the small-step nature, but the implementation expresses this as
tail-recursive self-call to `exec_accept_loop/5`. The "transition relation" is
inlined into the Prolog control flow rather than being a visible relation.

These are not bugs; they are the price of having an executable specification.
Calling them out here is the point of writing the SOS separately from the code.

---

## 8. Extensions not covered

Three pieces of the simulator are deliberately omitted from the rules above:

1. **Storage and UI dispatch.** File operations resolve through Logtalk protocol
   dispatch ([storage_dispatcher.lgt](https://github.com/dg1an3/ALGT/blob/main/simulators/clarion/unified/storage_dispatcher.lgt),
   [ui_dispatcher.lgt](https://github.com/dg1an3/ALGT/blob/main/simulators/clarion/unified/ui_dispatcher.lgt)). A
   layered semantics would have one rule firing the dispatcher and dispatcher
   rules firing the backend. The shape is the same; the rules just multiply.

2. **The execution tracer.** Tracing
   ([execution_tracer.pl](https://github.com/dg1an3/ALGT/blob/main/simulators/clarion/unified/execution_tracer.pl)) is an
   *observational* semantics over the same transitions — easily modeled as a
   labeled transition system ⟨S, σ⟩ ─ℓ→ ⟨σ', κ⟩ where ℓ is the trace event. The
   underlying ⇓ is unchanged; ℓ is emitted as a side-channel.

3. **External MODULE procedures.** Calling a procedure that is declared but whose
   source is not loaded is an error (`unresolved_external`), unless the caller supplies
   its result with `with_external_stubs/2`. `MemCopy` is the exception: it evaluates
   its arguments and does nothing else. From an SOS standpoint a supplied result is an
   uninterpreted constant.

The bisimulation work in [bisimulation.pl](https://github.com/dg1an3/ALGT/blob/main/simulators/clarion/unified/bisimulation.pl) compares the simulator
with the compiled DLL through projections: σ and the DLL's observed variables are each
mapped to the same tuple of observable values, and the two are related when those
tuples are equal. It does not depend on the tracer.
