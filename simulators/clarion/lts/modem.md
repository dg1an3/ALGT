# ModemLib line control

- **Source:** [`ModemLib.clw`](../../../clarion_projects/radar-modem/ModemLib.clw)
- **Model:** [`modem.pl`](modem.pl)
- **Kind:** business logic. A label is an exported procedure call and its result, `Action/Result`.

## States

The state is four of the module's variables. All are finite, so the exploration covers every
reachable state: 484 states and 10,164 transitions for the sampled labels.

| Field | Clarion variable | Values |
|---|---|---|
| `connected` | `Connected` | 0, 1 |
| `baud` | `BaudRate` | 0, 300, 1200, 2400 |
| `last_result` | `lastResult` | the 11 Hayes result codes |
| `next_response` | `NextResponse` | the 11 Hayes result codes |

```mermaid
stateDiagram-v2
    [*] --> idle
    connected --> idle : command ATH, dial / other, hang up, init, redial / answered, redial / gave up
    idle --> connected : dial / CONNECT, redial / answered
    note right of connected
        stays on
        dial / CONNECT
        other command
        redial / answered
        redial / no tries
        set response
        transfer time
    end note
    note right of idle
        stays on
        command ATH
        dial / other
        hang up
        init
        other command
        redial / answered
        redial / gave up
        redial / no tries
        set response
        transfer time
    end note
```

## Labels

| Label | Clarion procedure | Effect |
|---|---|---|
| `init/0` | `MLInit` | Everything back to 0 |
| `set_response(C)/R` | `MLSetResponse` | Stores `C` and returns 0; an unknown code returns -1 and changes nothing |
| `dial/R` | `MLCall` | `R` is the stored response. 1, 5 and 10 connect at 300, 1200 and 2400; any other result disconnects |
| `hang_up/0` | `MLHangUp` | Disconnects; last result 0 |
| `command(ath)/0` | `MLCommand('ATH...')` | Same as `hang_up` |
| `command(other)/R` | `MLCommand` | `R` is the stored response; only `lastResult` changes |
| `dial_with_retry(N)/R` | `MLDialWithRetry` | `R` is the number of tries, negative when it gave up |
| `transfer_ms(B)/R` | `MLTransferMs` | Reads the baud rate; -1 when not connected |

## What the model shows

Each is the shortest trace that breaks the property, and the simulator agrees with each step.

- **`lastResult` does not tell whether the line is connected.** `MLCommand` changes it without
  touching the connection, so it can be wrong in both directions:
  - connected, last result 0: `set_response(1)/0, dial/1, set_response(0)/0, command(other)/0`
  - not connected, last result CONNECT 300: `set_response(1)/0, command(other)/1`
- **Dialing does not check that the line is free.** A failed second call drops the first one:
  `set_response(5)/0, dial/5, set_response(7)/0, dial/7`.
- **A positive result from `MLDialWithRetry` does not mean connected.** Any final answer other than
  BUSY and NO CARRIER returns the number of tries, as the comment in the source says.

`Connected` and `BaudRate` do always agree: there is a baud rate exactly when the line is connected.

## Not checked or left out

- `command(ath)` is in the model but is not compared with the simulator, which does not copy the
  command text through its address.
- `RedialResults` is not in the state. `MLDialWithRetry` writes it, and only `MLGetRedialResult` reads it.
- `MLParity`, `MLChecksum`, `MLIsDialCommand`, `MLTransferMsAt` and `MLResultToText` do not use the
  line state.
