%============================================================
% third_party_offset.pl - The ThirdPartyOffset form as an LTS
%
% Source: clarion_projects/treatment-offset/ThirdPartyOffset.clw
%
% A GUI example: the labels are what the user does to the window. Each
% ACCEPT-loop handler is one step//2 rule; each ROUTINE is one transform
% predicate of the same name. Source quirks are kept, marked QUIRK, and
% described in third_party_offset.md.
%
% Axes are cm(x|y|z) (shift) and deg(x|y|z) (rotation). Values are LONGs
% scaled by 10, as in the source.
%============================================================

:- module(third_party_offset, [
    initial/1, step//2, label/1, observe/2, clarion/2, mode/2, edge/2,
    unknown_axes_zero/1, magnitude_correct/1, angles_in_range/1,
    ok_gate_correct/1, ok_implies_unknown_axes_zero/1
]).

% axis(Axis, KnownKey, ClarionCheckbox, ValueKey, ClarionEntry)
axis(cm(x),  is_xcm_known,  'IsXcmKnown',  linear_x,  'LinearX').
axis(cm(y),  is_ycm_known,  'IsYcmKnown',  linear_y,  'LinearY').
axis(cm(z),  is_zcm_known,  'IsZcmKnown',  linear_z,  'LinearZ').
axis(deg(x), is_xdeg_known, 'IsXdegKnown', angular_x, 'AngularX').
axis(deg(y), is_ydeg_known, 'IsYdegKnown', angular_y, 'AngularY').
axis(deg(z), is_zdeg_known, 'IsZdegKnown', angular_z, 'AngularZ').

% Clarion: AngRangeLimit  LONG(899)
ang_range_limit(899).

%------------------------------------------------------------
% State
%
%   win         open | closed
%   gated       has ProcessKnownComponent run yet? Until it has, every
%               ENTRY is still enabled.
%   ok_enabled  ?OkButton
%   focus       none | the angular axis whose ENTRY has the focus
%------------------------------------------------------------

% Clarion: OPEN(Window)
%          DISABLE(?OkButton)
% QUIRK: only the button is disabled here, not the six ENTRYs.
initial(state{
    win: open, gated: false, ok_enabled: false, focus: none,
    is_xcm_known: 0, is_ycm_known: 0, is_zcm_known: 0,
    is_xdeg_known: 0, is_ydeg_known: 0, is_zdeg_known: 0,
    linear_x: 0, linear_y: 0, linear_z: 0,
    angular_x: 0, angular_y: 0, angular_z: 0,
    ang_prior: 0, vector_length: 0 }).

%------------------------------------------------------------
% Transitions
%------------------------------------------------------------

% Clarion: OF ?IsXcmKnown ... DO ProcessKnownComponent
%                             DO ChangeMagnitude
step(S0, S) --> [toggle(cm(A), B)],
    { open(S0), flips(S0, cm(A), B),
      set_known(cm(A), B, S0, S1),
      process_known_component(S1, S2),
      change_magnitude(S2, S) }.

% Clarion: OF ?IsXdegKnown ... DO ProcessKnownComponent
step(S0, S) --> [toggle(deg(A), B)],
    { open(S0), flips(S0, deg(A), B),
      set_known(deg(A), B, S0, S1),
      process_known_component(S1, S) }.

% Clarion: OF ?LinearX ... OF EVENT:Accepted
%            DO ChangeMagnitude
step(S0, S) --> [enter(cm(A), V)],
    { open(S0), entry_enabled(S0, cm(A)),
      set_value(cm(A), V, S0, S1),
      change_magnitude(S1.put(focus, none), S) }.

% Clarion: OF EVENT:Selected
%            AngPrior = AngularX
step(S0, S) --> [select(deg(A))],
    { open(S0), entry_enabled(S0, deg(A)), S0.focus \== deg(A),
      value(S0, deg(A), V),
      S = S0.put(_{focus: deg(A), ang_prior: V}) }.

% Clarion: IF ABS(AngularX) > AngRangeLimit
%            AngularX = AngPrior
%            SELECT(?AngularX)
%            CYCLE
%          END
%          DO ChangeMagnitude
% An ENTRY is Accepted only after it was Selected, hence the focus guard.
% AngPrior is shared by the three axes; the guard is what makes that safe.
step(S0, S) --> [enter(deg(A), V)],
    { open(S0), S0.focus == deg(A),
      ang_range_limit(Max),
      (   abs(V) > Max
      ->  set_value(deg(A), S0.ang_prior, S0, S)
      ;   set_value(deg(A), V, S0, S1),
          change_magnitude(S1.put(focus, none), S)
      ) }.

% Clarion: ENTRY(@n-6),AT(61,130,25,10),USE(VectorLength)
% QUIRK: the computed magnitude is an ENTRY without READONLY or a handler,
% so the user can type over it.
step(S0, S) --> [overtype_magnitude(V)],
    { open(S0),
      S = S0.put(_{vector_length: V, focus: none}) }.

% Clarion: OF ?OkButton ... BREAK
step(S0, S) --> [ok],
    { open(S0), S0.ok_enabled == true,
      S = S0.put(_{win: closed, focus: none}) }.

% Clarion: OF ?CancelButton ... BREAK
% QUIRK: the same BREAK as OK, and nothing records which one it was.
step(S0, S) --> [cancel],
    { open(S0),
      S = S0.put(_{win: closed, focus: none}) }.

%------------------------------------------------------------
% Guards
%------------------------------------------------------------

open(S) :- S.win == open.

flips(S, Axis, B) :-
    known(S, Axis, B0),
    B is 1 - B0.

entry_enabled(S, _) :- S.gated == false, !.
entry_enabled(S, Axis) :- known(S, Axis, 1).

%------------------------------------------------------------
% Transforms: one per ROUTINE
%------------------------------------------------------------

% Clarion: ProcessKnownComponent ROUTINE
%   IF IsXcmKnown
%     ENABLE(?LinearX)
%   ELSE
%     DISABLE(?LinearX)
%     LinearX = 0
%   END            (and the same for the other five)
%   DO EnableSave
process_known_component(S0, S) :-
    findall(K-0, ( axis(Axis, _, _, K, _), known(S0, Axis, 0) ), Zeroed),
    dict_pairs(Zero, _, Zeroed),
    enable_save(S0.put(Zero).put(_{gated: true, focus: none}), S).

% Clarion: ChangeMagnitude ROUTINE
%   IF ~IsXcmKnown AND ~IsYcmKnown AND ~IsZcmKnown
%     VectorLength = 0
%     EXIT
%   END
%   VectorLength = ISqrt(LinearX * LinearX + LinearY * LinearY + LinearZ * LinearZ)
%   DO EnableSave
change_magnitude(S0, S) :-
    (   known(S0, cm(_), 1)
    ->  magnitude(S0, Mag),
        enable_save(S0.put(vector_length, Mag), S)
    ;   S = S0.put(vector_length, 0)
    ).

% Clarion: EnableSave ROUTINE
%   IF IsXcmKnown OR IsYcmKnown OR IsZcmKnown OR |
%      IsXdegKnown OR IsYdegKnown OR IsZdegKnown
enable_save(S0, S) :-
    ( known(S0, _, 1) -> B = true ; B = false ),
    S = S0.put(ok_enabled, B).

magnitude(S, Mag) :-
    N is S.linear_x**2 + S.linear_y**2 + S.linear_z**2,
    nth_integer_root_and_remainder(2, N, Mag, _).

known(S, Axis, B) :- axis(Axis, K, _, _, _), B = S.get(K).
value(S, Axis, V) :- axis(Axis, _, _, K, _), V = S.get(K).
set_known(Axis, B, S0, S) :- axis(Axis, K, _, _, _), S = S0.put(K, B).
set_value(Axis, V, S0, S) :- axis(Axis, _, _, K, _), S = S0.put(K, V).

%------------------------------------------------------------
% Label sample
%
% One value for each shift axis, all different so that a mixed-up axis
% shows, and the two sides of the rotation limit.
%------------------------------------------------------------

label(toggle(Axis, B))       :- axis(Axis, _, _, _, _), member(B, [0, 1]).
label(enter(cm(x), 30)).
label(enter(cm(y), 40)).
label(enter(cm(z), -120)).
label(select(deg(A)))        :- axis(deg(A), _, _, _, _).
label(enter(deg(A), V))      :- axis(deg(A), _, _, _, _), member(V, [-899, 900]).
label(overtype_magnitude(7)).
label(ok).
label(cancel).

%------------------------------------------------------------
% The Clarion side
%
% ok_enabled, gated and focus are not observed: the simulator does not
% keep the ENABLE/DISABLE state or the focus of a control.
%------------------------------------------------------------

observe(S, [window_open-Open, 'VectorLength'-S.vector_length, 'AngPrior'-S.ang_prior|Pairs]) :-
    ( open(S) -> Open = 1 ; Open = 0 ),
    findall(P, ( axis(Axis, _, CK, _, CV), known(S, Axis, B), value(S, Axis, V),
                 member(P, [CK-B, CV-V]) ), Pairs).

clarion(toggle(Axis, B), events([set(C, B), accepted(C)]))  :- axis(Axis, _, C, _, _).
clarion(enter(Axis, V), events([set(C, V), accepted(C)]))   :- axis(Axis, _, _, _, C).
clarion(select(Axis), events([selected(C)]))                :- axis(Axis, _, _, _, C).
clarion(overtype_magnitude(V), events([set('VectorLength', V), accepted('VectorLength')])).
clarion(ok, events([accepted('OkButton')])).
clarion(cancel, events([accepted('CancelButton')])).

%------------------------------------------------------------
% Diagram
%------------------------------------------------------------

mode(S, closed)         :- S.win == closed, !.
mode(S, edit_ungated)   :- S.gated == false, !.
mode(S, edit_with_axes) :- S.ok_enabled == true, !.
mode(_, edit_no_axes).

edge(toggle(_, 1), check).
edge(toggle(_, 0), uncheck).
edge(enter(cm(_), _), 'enter shift').
edge(select(_), 'select rotation').
edge(enter(deg(_), V), T) :-
    ang_range_limit(Max),
    ( abs(V) > Max -> T = 'enter rotation (rejected)' ; T = 'enter rotation' ).
edge(overtype_magnitude(_), 'overtype magnitude').
edge(ok, ok).
edge(cancel, cancel).

%------------------------------------------------------------
% Properties of a state
%------------------------------------------------------------

unknown_axes_zero(S) :-
    forall(known(S, Axis, 0), value(S, Axis, 0)).

ok_implies_unknown_axes_zero(S) :-
    ( S.ok_enabled == true -> unknown_axes_zero(S) ; true ).

magnitude_correct(S) :-
    ( known(S, cm(_), 1) -> magnitude(S, M) ; M = 0 ),
    S.vector_length =:= M.

angles_in_range(S) :-
    ang_range_limit(Max),
    forall(value(S, deg(_), V), abs(V) =< Max).

ok_gate_correct(S) :-
    ( known(S, _, 1) -> S.ok_enabled == true ; S.ok_enabled == false ).
