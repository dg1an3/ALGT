# ThirdPartyOffset form

- **Source:** [`ThirdPartyOffset.clw`](../../../clarion_projects/treatment-offset/ThirdPartyOffset.clw)
- **Model:** [`third_party_offset.pl`](third_party_offset.pl)
- **Kind:** GUI. A label is something the user does to the window.

## States

The state holds the six checkboxes, the six shift and rotation values, `VectorLength`, `AngPrior`,
and four fields for what the window itself remembers:

| Field | Meaning |
|---|---|
| `win` | `open` or `closed` |
| `gated` | Whether `ProcessKnownComponent` has run. Until it has, all six entry fields are enabled |
| `ok_enabled` | Whether `?OkButton` is enabled |
| `focus` | The rotation field that has the focus, or `none` |

The diagram merges the 9,612 explored states (88,820 transitions) into four modes.

```mermaid
stateDiagram-v2
    [*] --> edit_ungated
    edit_no_axes --> closed : cancel
    edit_no_axes --> edit_with_axes : check
    edit_ungated --> closed : cancel
    edit_ungated --> edit_with_axes : check
    edit_with_axes --> closed : cancel, ok
    edit_with_axes --> edit_no_axes : uncheck
    note right of edit_no_axes
        stays on
        overtype magnitude
    end note
    note right of edit_ungated
        stays on
        enter rotation
        enter rotation (rejected)
        enter shift
        overtype magnitude
        select rotation
    end note
    note right of edit_with_axes
        stays on
        check
        enter rotation
        enter rotation (rejected)
        enter shift
        overtype magnitude
        select rotation
        uncheck
    end note
```

## Labels

| Label | Guard | Clarion handler |
|---|---|---|
| `toggle(cm(A), B)` | The box is not already `B` | `ProcessKnownComponent`, then `ChangeMagnitude` |
| `toggle(deg(A), B)` | The box is not already `B` | `ProcessKnownComponent` |
| `enter(cm(A), V)` | The field is enabled | `ChangeMagnitude` |
| `select(deg(A))` | The field is enabled and does not have the focus | `AngPrior` takes the current value |
| `enter(deg(A), V)` | The field has the focus | Above 89.9 degrees, back to `AngPrior`; otherwise `ChangeMagnitude` |
| `overtype_magnitude(V)` | None | None: the field has no handler |
| `ok` | `ok_enabled` | `BREAK` |
| `cancel` | None | `BREAK` |

Every label also needs the window to be open.

## What the model shows

These hold in every explored state:

- OK is enabled exactly when at least one axis is known.
- Rotations stay within 89.9 degrees.
- When OK is enabled, every unknown axis is zero.

These are quirks of the source, kept in the model:

- **The magnitude can be typed over.** `VectorLength` is an `ENTRY` without `READONLY`, so
  `overtype_magnitude(7)` leaves a magnitude that does not match the shifts, and OK still accepts it.
  Without that label the magnitude is always right.
- **The entry fields start enabled.** Only the OK button is disabled when the window opens, so
  `enter(cm(x), 30)` stores a value for an axis that is not known. The first checkbox click clears it,
  unless the click is on that axis.
- **OK and Cancel end in the same state.** Both are a plain `BREAK`, and nothing records which one it was.

## Not checked

The simulator treats `ENABLE`, `DISABLE` and `SELECT(?Control)` as doing nothing. The guards,
`ok_enabled` and `focus` therefore come from reading the source and are not compared. The values of
all the variables, and whether the window is open, are.
