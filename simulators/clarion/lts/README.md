# Clarion programs as labeled transition systems

Examples of legacy Clarion GUI and business logic translated to labeled transition systems (LTS):
states, labels, and a rule for each label that says when it can happen and what it changes.
Each model is checked against the original `.clw`, which runs in the
[unified simulator](../unified/).

| Model | Source | Kind | Labels |
|---|---|---|---|
| [third_party_offset](third_party_offset.md) | `treatment-offset/ThirdPartyOffset.clw` (medical) | GUI: `ACCEPT` loop, routines | User actions |
| [modem](modem.md) | `radar-modem/ModemLib.clw` (RADAR) | Business logic: DLL exports | Calls with results |

## Run

```bash
cd simulators/clarion/lts
swipl -g "main,halt" -t "halt(1)" test_lts.pl     # about a minute
```

To try a trace:

```prolog
?- use_module(lts), use_module(modem, []).
?- lts:run(modem, [set_response(5)/0, dial/R], S).
```

## How a model is written

Each model has one DCG `step//2` rule per label over a state dict and one predicate per Clarion
`ROUTINE`. The Clarion code is quoted next to the rule that translates it. Source bugs are reproduced
and marked `QUIRK`, not fixed.

```prolog
% Clarion: OF ?OkButton ... BREAK
step(S0, S) --> [ok],
    { open(S0), S0.ok_enabled == true,
      S = S0.put(_{win: closed, focus: none}) }.
```

The header of [`lts.pl`](lts.pl) lists the predicates a model provides. To add one:

1. List the labels. For a form, these are the `EVENT:Accepted`, `EVENT:Selected` and similar handlers,
   plus any control the user can change that has no handler. For a DLL, they are the exports that use
   the module's state.
2. Write the state, with a field for everything a guard needs, including what only the window remembers
   (enabled controls, focus).
3. Write `step//2`, then `observe/2` and `clarion/2` so the model can be compared.
4. Choose the `label/1` sample: different values for similar fields, and both sides of each limit.
5. Add the model to `test_lts.pl`, with its properties and a planted bug.

## What is checked

`conforms/3` explores every state reachable with the sampled labels while the Clarion program runs in
lock-step, and compares the observed variables after every transition. On those labels and variables,
this is the bisimulation described in [`bisimulation.pl`](../unified/bisimulation.pl), over the whole
explored graph instead of one trace.

Its limits:

- It covers the sampled values only, not every `LONG`.
- It compares with the simulator, not with the compiled program.
- One simulator state stands for each model state, so a variable that is neither observed nor listed as
  left out could hide a difference.
- Guards are not compared. The simulator accepts events for disabled controls.

The tests also plant bugs in the Clarion source and require the check to find them.
