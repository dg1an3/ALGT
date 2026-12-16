%============================================================
% modem.pl - ModemLib's line control as an LTS
%
% Source: clarion_projects/radar-modem/ModemLib.clw
%
% A business-logic example: there is no window, so a label is an exported
% procedure call with its result, Action/Result. The state is the module's
% own variables, and it is finite, so the exploration is exhaustive.
%
% Left out: MLParity, MLChecksum, MLIsDialCommand, MLTransferMsAt and
% MLResultToText do not read or change the line state; RedialResults
% (MLGetRedialResult) is written by MLDialWithRetry but read by no
% other transition.
%============================================================

:- module(modem, [
    initial/1, step//2, label/1, observe/2, clarion/2, mode/2, edge/2,
    baud_iff_connected/1, connected_implies_connect_result/1,
    connect_result_implies_connected/1
]).

% Clarion: CASE resultCode
%          OF 0 OROF 1 OROF 2 ... OROF 8 OROF 10 OROF 99
result_code(C) :- member(C, [0, 1, 2, 3, 4, 5, 6, 7, 8, 10, 99]).

% Clarion: CASE result OF 1 ... BaudRate = 300  OF 5 ... 1200  OF 10 ... 2400
connect_baud(1, 300).
connect_baud(5, 1200).
connect_baud(10, 2400).

redial_code(3).   % NoCarrier
redial_code(7).   % Busy

% Clarion: MAX_RETRIES  EQUATE(9)
max_retries(9).

initial(line{connected: 0, baud: 0, last_result: 0, next_response: 0}).

%------------------------------------------------------------
% Transitions
%------------------------------------------------------------

% Clarion: MLInit PROCEDURE()
step(_, S) --> [init/0],
    { initial(S) }.

% Clarion: NextResponse = resultCode
%          RETURN 0
%        ELSE
%          RETURN -1
step(S0, S) --> [set_response(C)/R],
    { ( result_code(C) -> S = S0.put(next_response, C), R = 0 ; S = S0, R = -1 ) }.

% Clarion: MlCall PROCEDURE(LONG phonePtr, LONG phoneLen)
% QUIRK: no check that the line is free. Dialing while connected drops the
% connection when the new call fails.
step(S0, S) --> [dial/R],
    { dial(S0, S), R = S.last_result }.

% Clarion: MLHangUp PROCEDURE()
step(S0, S) --> [hang_up/0],
    { hang_up(S0, S) }.

% Clarion: IF cmdLen >= 3 AND UPPER(CmdBuf[1:3]) = 'ATH'
step(S0, S) --> [command(ath)/0],
    { hang_up(S0, S) }.

% Clarion: result = NextResponse
%          LastResult = result
%          RETURN result
% QUIRK: a CONNECT result sets LastResult but not Connected or BaudRate.
step(S0, S) --> [command(other)/R],
    { R = S0.next_response,
      S = S0.put(last_result, R) }.

% Clarion: MLDialWithRetry PROCEDURE(LONG maxTries)
step(S0, S) --> [dial_with_retry(Max)/R],
    { dial_with_retry(Max, S0, S, R) }.

% Clarion: IF Rate <= 0 OR bytes < 0 THEN RETURN -1.
step(S, S) --> [transfer_ms(Bytes)/R],
    { ( S.baud =< 0 -> R = -1 ; R is Bytes * 10000 // S.baud ) }.

%------------------------------------------------------------
% Transforms
%------------------------------------------------------------

dial(S0, S) :-
    R = S0.next_response,
    (   connect_baud(R, Baud)
    ->  S = S0.put(_{last_result: R, connected: 1, baud: Baud})
    ;   S = S0.put(_{last_result: R, connected: 0, baud: 0})
    ).

hang_up(S0, S) :-
    S = S0.put(_{connected: 0, baud: 0, last_result: 0}).

% The next response does not change between attempts, so a line that is busy
% once is busy on every attempt.
% Clarion: IF maxTries < 1 THEN RETURN 0.
%          IF maxTries > MAX_RETRIES THEN maxTries = MAX_RETRIES.
%          ...
%          IF lastResult = 3 OR lastResult = 7 THEN RETURN -Tries.
%          RETURN Tries
% A final answer that is not a connection (4, ModemError) also returns Tries.
dial_with_retry(Max, S, S, 0) :- Max < 1, !.
dial_with_retry(Max, S0, S, R) :-
    dial(S0, S),
    (   redial_code(S.last_result)
    ->  max_retries(Limit),
        R is -min(Max, Limit)
    ;   R = 1
    ).

%------------------------------------------------------------
% Label sample
%------------------------------------------------------------

label(init/_).
label(set_response(C)/_) :- result_code(C).
label(set_response(9)/_).
label(dial/_).
label(hang_up/_).
label(command(ath)/_).
label(command(other)/_).
label(dial_with_retry(N)/_) :- member(N, [0, 3, 12]).
label(transfer_ms(240)/_).

%------------------------------------------------------------
% The Clarion side
%------------------------------------------------------------

observe(S, ['Connected'-S.connected, 'BaudRate'-S.baud,
            lastResult-S.last_result, 'NextResponse'-S.next_response]).

clarion(init/R,               call('MLInit', [], R)).
clarion(set_response(C)/R,    call('MLSetResponse', [C], R)).
clarion(dial/R,               call('MLCall', [0, 0], R)).
clarion(hang_up/R,            call('MLHangUp', [], R)).
clarion(command(ath)/_,       unchecked('the simulator does not copy the command text through its address')).
clarion(command(other)/R,     call('MLCommand', [0, 0], R)).
clarion(dial_with_retry(N)/R, call('MLDialWithRetry', [N], R)).
clarion(transfer_ms(B)/R,     call('MLTransferMs', [B], R)).

%------------------------------------------------------------
% Diagram
%------------------------------------------------------------

mode(S, Mode) :- ( S.connected =:= 1 -> Mode = connected ; Mode = idle ).

edge(init/_, init).
edge(set_response(_)/_, 'set response').
edge(dial/R, T)                  :- ( connect_baud(R, _) -> T = 'dial / CONNECT' ; T = 'dial / other' ).
edge(hang_up/_, 'hang up').
edge(command(ath)/_, 'command ATH').
edge(command(other)/_, 'other command').
edge(dial_with_retry(_)/R, T)    :- ( R > 0 -> T = 'redial / answered'
                                    ; R < 0 -> T = 'redial / gave up'
                                    ; T = 'redial / no tries' ).
edge(transfer_ms(_)/_, 'transfer time').

%------------------------------------------------------------
% Properties of a state
%------------------------------------------------------------

baud_iff_connected(S) :-
    ( S.connected =:= 1 -> S.baud > 0 ; S.baud =:= 0 ).

connected_implies_connect_result(S) :-
    ( S.connected =:= 1 -> connect_baud(S.last_result, _) ; true ).

connect_result_implies_connected(S) :-
    ( connect_baud(S.last_result, _) -> S.connected =:= 1 ; true ).
