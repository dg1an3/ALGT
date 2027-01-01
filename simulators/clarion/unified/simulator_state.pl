%============================================================
% simulator_state.pl - State Management for Clarion Simulator
%
% Handles simulator state, variable access, and file state.
%============================================================

:- module(simulator_state, [
    declare_type/4,
    declared_type/4,
    get_cursor/3,
    set_cursor/4,
    is_queue/2,
    % State creation
    empty_state/1,
    empty_ui_state/1,

    % State accessors
    get_vars/2,
    get_procs/2,
    get_output/2,
    get_files/2,
    get_error/2,
    get_classes/2,
    get_self/2,
    get_ui_state/2,
    get_continuation/2,

    % State setters
    set_ui_state/3,
    set_continuation/3,
    clear_continuation/2,

    % Variable operations
    get_var/3,
    set_var/4,
    alias_of/3,
    same_name/2,
    implicit_long_name/1,

    % Procedure lookup
    get_proc/3,

    % MAP prototype operations
    get_map_protos/2,
    get_map_proto/3,
    is_external_proc/2,
    resolve_name_alias/3,

    % Output
    add_output/3,
    get_output_list/2,

    % Error handling
    set_error/3,

    % Self context (for methods)
    set_self/3,

    % File state operations
    get_file_state/3,
    struct_values/4,
    struct_store/4,
    set_file_state/4,
    find_file_by_prefix/3,

    % Buffer operations
    get_buffer_field/3,
    set_buffer_field/4,
    create_empty_buffer/2,

    % Prefixed name parsing
    parse_prefixed_name/3,
    field_index/3,
    record_values/2,
    ci_var/3,
    bind_raw/4,

    % List utilities
    replace_nth0/4
]).

:- use_module(clarion_types).

%------------------------------------------------------------
% State Structure
%------------------------------------------------------------
% state(Vars, Procs, Output, Files, ErrorCode, Classes, Self, UIState, Continuation)
%
% Extended state with UI and continuation support:
%   - UIState: UI backend state (window stack, event queue, mode)
%   - Continuation: For pausable ACCEPT loop (none or continuation{...})

empty_state(state([], [], [], [], 0, [], none, UIState, none)) :-
    empty_ui_state(UIState).

% UI State structure (SWI-Prolog dict):
% ui_state{
%     backend: atom,              % simulation | tui | remote
%     windows: [window_state{}],  % Stack of open windows
%     event_queue: [],            % Pending events (FIFO)
%     current_event: none,        % Event being processed
%     mode: sync | async          % Execution mode
% }

empty_ui_state(ui_state{
    backend: simulation,
    windows: [],
    event_queue: [],
    current_event: none,
    mode: sync
}).

% State accessors (9-tuple)
get_vars(state(Vars, _, _, _, _, _, _, _, _), Vars).
get_procs(state(_, Procs, _, _, _, _, _, _, _), Procs).
get_output(state(_, _, Out, _, _, _, _, _, _), Out).
get_files(state(_, _, _, Files, _, _, _, _, _), Files).
get_error(state(_, _, _, _, Err, _, _, _, _), Err).
get_classes(state(_, _, _, _, _, Classes, _, _, _), Classes).
get_self(state(_, _, _, _, _, _, Self, _, _), Self).
get_ui_state(state(_, _, _, _, _, _, _, UIState, _), UIState).
get_continuation(state(_, _, _, _, _, _, _, _, Cont), Cont).

% UI State and Continuation setters
set_ui_state(NewUIState,
    state(Vars, Procs, Out, Files, Err, Classes, Self, _, Cont),
    state(Vars, Procs, Out, Files, Err, Classes, Self, NewUIState, Cont)).

set_continuation(NewCont,
    state(Vars, Procs, Out, Files, Err, Classes, Self, UI, _),
    state(Vars, Procs, Out, Files, Err, Classes, Self, UI, NewCont)).

clear_continuation(StateIn, StateOut) :-
    set_continuation(none, StateIn, StateOut).

%------------------------------------------------------------
% Variable Operations
%------------------------------------------------------------

% Get variable value from state
% Handles both regular variables and prefixed file fields (Prefix:Field)
% A colon name whose prefix matches no file, group or instance (e.g. the
% label 'Copy:Record' or the equate 'NT::THIS_MODULE') is a plain variable.
% Implicit LONG variable (name ends in '#'): never a file/group field, and reads
% as 0 before its first assignment.
% A by-reference parameter is an alias: read the variable it stands for
% Obj.Member where Obj is a by-reference parameter: use the caller's object
get_var(Name, State, Value) :-
    get_vars(State, Vars), alias_member(Name, Vars, Target), !,
    get_var(Target, State, Value).
get_var(Name, State, Value) :-
    get_vars(State, Vars), alias_of(Name, Vars, Target), !,
    get_var(Target, State, Value).
get_var(Name, State, Value) :-
    implicit_long_name(Name), !,
    get_vars(State, Vars),
    ( memberchk(var(Name, V0), Vars) -> Value = V0 ; Value = 0 ).
% A variable or equate declared with the whole name (OPT:ITM:LOG) is that
% name, even when its prefix (OPT) belongs to a file
get_var(Name, State, Value) :-
    atom(Name), get_vars(State, Vars), memberchk(var(Name, Value), Vars), !.
get_var(Name, State, Value) :-
    ( parse_prefixed_name(Name, Prefix, FieldName),
      get_prefixed_var(Prefix, FieldName, State, Value)
    -> true
    ;  get_vars(State, Vars),
       member(var(Name, Value), Vars)
    ), !.
% A FILE or QUEUE label used as a value is its record (G = Q)
get_var(Name, State, Value) :-
    atom(Name), \+ sub_atom(Name, _, _, _, ':'), file_label(Name, State, FS), !,
    FS = file_state(_, _, _, _, _, Value, _, _).
% Implicit EQUATES.CLW constants, used only when no variable of that name exists
get_var(Name, _, Value) :-
    atom(Name), upcase_atom(Name, U), implicit_equate(U, Value), !.
% Names are case-insensitive: Color:BTNFACE is COLOR:BTNFACE, and so for ?equates.
% Tried last, so an exact match never pays for the scan.
get_var(Name, State, Value) :-
    get_vars(State, Vars), same_name(Name, Vars, Value), !.
get_var(Name, _, _) :-
    format(user_error, "Error: Undefined variable '~w'~n", [Name]),
    fail.

% same_name(+Name, +Vars, -Value): the first variable spelled like Name, ignoring case
same_name(equate(Name), Vars, Value) :- !,
    upcase_atom(Name, U),
    member(var(equate(Other), Value), Vars), upcase_atom(Other, U).
same_name(Name, Vars, Value) :-
    atom(Name), upcase_atom(Name, U),
    member(var(Other, Value), Vars), atom(Other), upcase_atom(Other, U).

% Set variable value in state
% Handles both regular variables and prefixed file fields (Prefix:Field)
% Implicit LONG (Name#): plain variable, value converted to an integer.
% Assignments to an alias write the aliased variable or record field.
set_var(Name, Value, StateIn, StateOut) :-
    get_vars(StateIn, Vars), alias_member(Name, Vars, Target), !,
    set_var(Target, Value, StateIn, StateOut).
set_var(Name, Value, StateIn, StateOut) :-
    get_vars(StateIn, Vars), alias_of(Name, Vars, Target), !,
    set_var(Target, Value, StateIn, StateOut).
set_var(Name, Value, StateIn, StateOut) :-
    implicit_long_name(Name), !,
    coerce('LONG', none, Value, Long),
    StateIn = state(Vars, Procs, Out, Files, Err, Classes, Self, UI, Cont),
    ( selectchk(var(Name, _), Vars, RestVars) -> true ; RestVars = Vars ),
    StateOut = state([var(Name, Long)|RestVars], Procs, Out, Files, Err, Classes, Self, UI, Cont).
% Assigning a record or group to a group (Copy = PRE:Record, where Copy is
% LIKE(PRE:Record)) copies the field values and keeps the group's layout
set_var(Name, Value, StateIn, StateOut) :-
    atom(Name), get_vars(StateIn, Vars),
    (   memberchk(var(Name, group_val(P, F, Old)), Vars) -> N = Name
    ;   ci_var(Name, Vars, var(N, group_val(P, F, Old)))
    ),
    record_values(Value, Vs), same_length(Old, Vs), !,
    bind_raw(N, group_val(P, F, Vs), StateIn, StateOut).
% Assigning a record or group to a FILE or QUEUE label sets its record (Q = G)
set_var(Name, Value, StateIn, StateOut) :-
    atom(Name), \+ sub_atom(Name, _, _, _, ':'),
    get_vars(StateIn, Vars), \+ memberchk(var(Name, _), Vars),
    file_label(Name, StateIn, FS), record_values(Value, _), !,
    FS = file_state(FN, _, _, _, _, _, _, _),
    set_record(Value, FS, FS1),
    set_file_state(FN, FS1, StateIn, StateOut).
set_var(Name, Value, StateIn, StateOut) :-
    ( parse_prefixed_name(Name, Prefix, FieldName),
      set_prefixed_var(Prefix, FieldName, Value, StateIn, StateOut)
    -> true
    ;  StateIn = state(Vars, Procs, Out, Files, Err, Classes, Self, UI, Cont),
       ( atom(Name), memberchk(var('$type'(Name), type(Type, Size)), Vars)
       -> coerce(Type, Size, Value, Stored)
       ;  Stored = Value
       ),
       ( selectchk(var(Name, _), Vars, RestVars)
       -> NewVars = [var(Name, Stored)|RestVars]
       ;  NewVars = [var(Name, Stored)|Vars]
       ),
       StateOut = state(NewVars, Procs, Out, Files, Err, Classes, Self, UI, Cont)
    ).

% alias_of(+Name, +Vars, -Target): Name is a by-reference parameter
% alias_member(+Name, +Vars, -Target): Name is Obj.Member and Obj is an alias,
% so Target is Caller.Member
alias_member(Name, Vars, Target) :-
    atom(Name), sub_atom(Name, B, 1, _, '.'), B > 0, !,
    sub_atom(Name, 0, B, _, Obj), B1 is B + 1, sub_atom(Name, B1, _, 0, Member),
    alias_of(Obj, Vars, ObjTarget),
    atomic_list_concat([ObjTarget, '.', Member], Target).

alias_of(Name, Vars, Target) :-
    memberchk(var(Name, Value), Vars),
    nonvar(Value), Value = alias(Target).

same_name(A, A) :- !.
same_name(A, B) :- atom(A), atom(B), upcase_atom(A, U), upcase_atom(B, U).

% Bind Name exactly (no prefix, alias or case-insensitive resolution)
bind_raw(Name, Value, state(Vars, Procs, Out, Files, Err, Classes, Self, UI, Cont),
         state([var(Name, Value)|Rest], Procs, Out, Files, Err, Classes, Self, UI, Cont)) :-
    ( select(var(Name, _), Vars, Rest) -> true ; Rest = Vars ).

% ci_var(+Name, +Vars, -var(N, V)): a variable whose name matches Name
% ignoring case
ci_var(Name, Vars, var(N, V)) :-
    atom(Name), upcase_atom(Name, U),
    member(var(N, V), Vars), atom(N), upcase_atom(N, U), !.

implicit_long_name(Name) :- atom(Name), sub_atom(Name, _, 1, 0, '#').

implicit_equate('TRUE', 1).
implicit_equate('FALSE', 0).
implicit_equate('NULL', null).      % the null reference, as stored by Ref &= NULL
% MATCH modes (STRPOS, MATCH), values from the Clarion EQUATES.CLW
implicit_equate('MATCH:SIMPLE', 0).
implicit_equate('MATCH:WILD', 1).
implicit_equate('MATCH:REGULAR', 2).
implicit_equate('MATCH:SOUNDEX', 3).
implicit_equate('MATCH:NOCASE', 16).
% CURSOR:* (for SETCURSOR): markers, not Clarion's values; SETCURSOR ignores its argument
implicit_equate('CURSOR:WAIT', 'cursor:wait').
implicit_equate('CURSOR:ARROW', 'cursor:arrow').
implicit_equate('CURSOR:NONE', 'cursor:none').

%% declare_type(+Name, +TypeTerm, +StateIn, -StateOut)
%  Values later assigned to Name are converted to this type.
declare_type(Name, TypeTerm, StateIn, StateOut) :-
    split_type(TypeTerm, Type, Size),
    ( atom(Type)
    -> set_var('$type'(Name), type(Type, Size), StateIn, StateOut)
    ;  StateOut = StateIn          % LIKE(...) and classes: not resolved
    ).

declared_type(Name, State, Type, Size) :-
    get_vars(State, Vars),
    memberchk(var('$type'(Name), type(Type, Size)), Vars).

% Parse a prefixed name like 'Cust:CustomerID' or 'Queue.Field' into prefix and field
% First separator first (as before); then, for names with several colons whose group prefix
% itself contains colons (APPEND::PCP:PCP_ID), the split at the last colon.
parse_prefixed_name(Name, Prefix, FieldName) :- parse_prefixed_name_first(Name, Prefix, FieldName).
parse_prefixed_name(Name, Prefix, FieldName) :-
    atom(Name),
    sub_atom(Name, B, 1, A, ':'), B > 0, A > 0,
    \+ ( sub_atom(Name, B2, 1, _, ':'), B2 > B ),
    sub_atom(Name, 0, B, _, Prefix), B1 is B + 1, sub_atom(Name, B1, _, 0, FieldName),
    sub_atom(Prefix, _, _, _, ':'),
    parse_prefixed_name_first(Name, P1, _), P1 \== Prefix.

parse_prefixed_name_first(Name, Prefix, FieldName) :-
    atom(Name),
    atom_string(Name, NameStr),
    ( sub_string(NameStr, Before, 1, After, ":")
    ; sub_string(NameStr, Before, 1, After, ".")
    ),
    Before > 0, After > 0, !,
    sub_string(NameStr, 0, Before, _, PrefixStr),
    SepPos is Before + 1,
    sub_string(NameStr, SepPos, After, 0, FieldStr),
    atom_string(Prefix, PrefixStr),
    atom_string(FieldName, FieldStr).

% Get value of prefixed variable (file field, group field, or instance property)
% Tries: file by prefix (colon), then file/queue by name (dot), then instance, then group
get_prefixed_var(Prefix, FieldName, State, Value) :-
    ( find_file_by_prefix(Prefix, State, FileState) ->
        ( same_name(FieldName, 'Record')
        -> FileState = file_state(_, _, _, _, _, Value, _, _)
        ;  get_buffer_field(FieldName, FileState, Value)
        )
    ; get_file_state(Prefix, State, FileState) ->
        ( same_name(FieldName, 'Record')
        -> FileState = file_state(_, _, _, _, _, Value, _, _)
        ;  get_buffer_field(FieldName, FileState, Value)
        )
    ; get_vars(State, Vars), member(var(Prefix, instance(_, Props)), Vars) ->
        member(prop(FieldName, Value), Props)
    ; get_group_field(Prefix, FieldName, State, Value)
    ).

% Set value of prefixed variable (file field, group field, or instance property)
% Tries: file by prefix (colon), then file/queue by name (dot), then instance, then group
set_prefixed_var(Prefix, FieldName, Value, StateIn, StateOut) :-
    ( find_file_by_prefix(Prefix, StateIn, FileState) ->
        FileState = file_state(FileName, _, _, _, _, _, _, _),
        ( same_name(FieldName, 'Record')
        -> set_record(Value, FileState, NewFileState),
           set_file_state(FileName, NewFileState, StateIn, StateOut)
        ;  set_buffer_field(FieldName, Value, FileState, NewFileState),
           set_file_state(FileName, NewFileState, StateIn, StateOut)
        )
    ; get_file_state(Prefix, StateIn, FileState) ->
        ( same_name(FieldName, 'Record')
        -> set_record(Value, FileState, NewFileState),
           set_file_state(Prefix, NewFileState, StateIn, StateOut)
        ;  set_buffer_field(FieldName, Value, FileState, NewFileState),
           set_file_state(Prefix, NewFileState, StateIn, StateOut)
        )
    ; get_vars(StateIn, Vars), member(var(Prefix, instance(Class, Props)), Vars) ->
        ( select(prop(FieldName, _), Props, RestProps)
        -> NewProps = [prop(FieldName, Value)|RestProps]
        ;  NewProps = [prop(FieldName, Value)|Props]
        ),
        set_var(Prefix, instance(Class, NewProps), StateIn, StateOut)
    ; set_group_field_by_prefix(Prefix, FieldName, Value, StateIn, StateOut)
    ).

% PRE:Record = Value copies a whole record (a buffer, or a group LIKE it)
% into the record buffer. A value of another shape cannot be laid out over
% the fields, so it is reported and the buffer is left as it was.
set_record(Value, file_state(N, P, K, F, R, Buf0, Pos, O), file_state(N, P, K, F, R, Buf, Pos, O)) :-
    (   record_values(Value, Vs), same_length(Vs, Buf0)
    ->  Buf = Vs
    ;   format(user_error, "Warning: cannot assign ~q to the record of ~w~n", [Value, N]),
        Buf = Buf0
    ).

file_label(Name, State, FS) :-
    get_files(State, Files), upcase_atom(Name, U),
    member(FS, Files), FS = file_state(N, _, _, _, _, _, _, _), upcase_atom(N, U), !.

%% struct_values(+Name, +State, -Fields, -Values)
%% struct_store(+Name, +Values, +StateIn, -StateOut)
%  A whole structure named in A :=: B: PRE:Record or Label:Record of a FILE or
%  QUEUE, the FILE/QUEUE label itself, or a GROUP (by label or PRE).
%  Fields are field(Name, Type, Size) in buffer order.
struct_values(Name, State, Fields, Values) :-
    struct_ref(Name, State, Ref), struct_get(Ref, State, Fields, Values).
struct_store(Name, Values, StateIn, StateOut) :-
    struct_ref(Name, StateIn, Ref), struct_put(Ref, Values, StateIn, StateOut).

struct_ref(Name, State, file(FN)) :-
    parse_prefixed_name_first(Name, P, F), same_name(F, 'Record'),
    ( find_file_by_prefix(P, State, FS) ; file_label(P, State, FS) ), !,
    FS = file_state(FN, _, _, _, _, _, _, _).
struct_ref(Name, State, file(FN)) :-
    atom(Name), file_label(Name, State, FS), !, FS = file_state(FN, _, _, _, _, _, _, _).
struct_ref(Name, State, group(GN)) :-
    get_vars(State, Vars), group_by_prefix(Name, Vars, GN, _), !.

struct_get(file(FN), State, Fields, Values) :-
    get_file_state(FN, State, file_state(_, _, _, Fields, _, Values, _, _)).
struct_get(group(GN), State, Fields, Values) :-
    get_vars(State, Vars), memberchk(var(GN, group_val(_, Fields, Values)), Vars).
struct_put(file(FN), Values, StateIn, StateOut) :-
    get_file_state(FN, StateIn, file_state(N, P, K, F, R, _, Pos, O)),
    set_file_state(FN, file_state(N, P, K, F, R, Values, Pos, O), StateIn, StateOut).
struct_put(group(GN), Values, StateIn, StateOut) :-
    get_vars(StateIn, Vars), memberchk(var(GN, group_val(P, Fields, _)), Vars),
    bind_raw(GN, group_val(P, Fields, Values), StateIn, StateOut).

% Group field access by prefix, or by the group's own label when it has no
% PRE (ResultsG.Version, Copy:SIT_ID). Names are case-insensitive.
get_group_field(Prefix, FieldName, State, Value) :-
    get_vars(State, Vars),
    group_by_prefix(Prefix, Vars, _, group_val(_, Fields, Values)),
    nth1_field_index(FieldName, Fields, Idx),
    nth1(Idx, Values, Value).

set_group_field_by_prefix(Prefix, FieldName, Value, StateIn, StateOut) :-
    get_vars(StateIn, Vars),
    group_by_prefix(Prefix, Vars, GroupName, group_val(P, Fields, Values)),
    nth1_field_index(FieldName, Fields, Idx),
    nth1(Idx, Fields, field(_, Type, Size)),
    coerce(Type, Size, Value, Stored),
    replace_nth1(Idx, Values, Stored, NewValues),
    bind_raw(GroupName, group_val(P, Fields, NewValues), StateIn, StateOut).

group_by_prefix(Prefix, Vars, GroupName, G) :-
    (   memberchk(var(group_prefix(Prefix), GroupName), Vars)
    ;   upcase_atom(Prefix, U),
        member(var(group_prefix(P), GroupName), Vars), atom(P), upcase_atom(P, U)
    ;   GroupName = Prefix
    ;   ci_var(Prefix, Vars, var(GroupName, group_val(_, _, _)))
    ;   % A group without PRE whose label has a prefix part (P:Ids) is also Ids:Field
        upcase_atom(Prefix, U), atom_concat(':', U, Tail),
        member(var(GroupName, group_val(_, _, _)), Vars), atom(GroupName),
        upcase_atom(GroupName, GU), atom_concat(_, Tail, GU)
    ),
    memberchk(var(GroupName, G), Vars), G = group_val(_, _, _), !.

nth1_field_index(FieldName, Fields, Idx) :-
    field_index(FieldName, Fields, Idx0),
    Idx is Idx0 + 1.

%% record_values(+Value, -Values): the field values of a whole record or
%% group (a buffer list or a group_val), for copying and comparing records.
record_values(group_val(_, _, Vs), Vs) :- !.
record_values(Vs, Vs) :- is_list(Vs).

replace_nth1(1, [_|Rest], Value, [Value|Rest]) :- !.
replace_nth1(N, [H|T], Value, [H|NewT]) :-
    N > 1, N1 is N - 1,
    replace_nth1(N1, T, Value, NewT).

%------------------------------------------------------------
% Procedure Lookup
%------------------------------------------------------------

get_proc(Name, State, Proc) :-
    get_procs(State, Procs),
    ( member(Proc, Procs), Proc = procedure(Name, _, _, _), !
    ; % Try NAME alias: look up the alias in MAP protos, find the Clarion name
      resolve_name_alias(Name, State, ClarionName),
      member(Proc, Procs), Proc = procedure(ClarionName, _, _, _), !
    ).
get_proc(Name, _, _) :-
    format(user_error, "Error: Undefined procedure '~w'~n", [Name]),
    fail.

%------------------------------------------------------------
% MAP Prototype Operations
%------------------------------------------------------------

% Get all MAP prototypes from state
get_map_protos(State, Protos) :-
    get_vars(State, Vars),
    ( member(var('__MAP_PROTOS__', Protos), Vars) -> true ; Protos = [] ).

% Get MAP prototype by name (tries direct name, then NAME alias)
get_map_proto(Name, State, Proto) :-
    get_map_protos(State, Protos),
    ( member(Proto, Protos),
      ( Proto = map_proto(Name, _, _, _)
      ; Proto = external_proc(Name, _, _, _, _)
      ), !
    ; % Try finding by NAME alias
      member(Proto, Protos),
      ( Proto = map_proto(_, _, _, Attrs)
      ; Proto = external_proc(_, _, _, _, Attrs)
      ),
      member(name(Name), Attrs), !
    ).

% Check if a procedure name refers to an external (MODULE) procedure
is_external_proc(Name, State) :-
    get_map_protos(State, Protos),
    ( member(external_proc(Name, _, _, _, _), Protos), !
    ; % Check by NAME alias
      member(external_proc(_, _, _, _, Attrs), Protos),
      member(name(Name), Attrs), !
    ).

% Resolve a NAME alias to the Clarion procedure name
% E.g., NAME('RtlMoveMemory') on MemCopy -> resolves 'RtlMoveMemory' to 'MemCopy'
resolve_name_alias(AliasName, State, ClarionName) :-
    get_map_protos(State, Protos),
    member(Proto, Protos),
    ( Proto = map_proto(ClarionName, _, _, Attrs)
    ; Proto = external_proc(ClarionName, _, _, _, Attrs)
    ),
    member(name(AliasName), Attrs), !.

%------------------------------------------------------------
% Output Management
%------------------------------------------------------------

add_output(Text, state(Vars, Procs, Out, Files, Err, Classes, Self, UI, Cont),
                 state(Vars, Procs, [Text|Out], Files, Err, Classes, Self, UI, Cont)).

get_output_list(State, Output) :-
    get_output(State, Out),
    reverse(Out, Output).

%------------------------------------------------------------
% Error and Self Context
%------------------------------------------------------------

set_error(ErrCode, state(Vars, Procs, Out, Files, _, Classes, Self, UI, Cont),
                   state(Vars, Procs, Out, Files, ErrCode, Classes, Self, UI, Cont)).

set_self(NewSelf, state(Vars, Procs, Out, Files, Err, Classes, _, UI, Cont),
                  state(Vars, Procs, Out, Files, Err, Classes, NewSelf, UI, Cont)).

%------------------------------------------------------------
% File State Management
%------------------------------------------------------------

% File state structure:
% file_state(Name, Prefix, Keys, Fields, Records, Buffer, Position, IsOpen)

get_file_state(Name, State, FileState) :-
    get_files(State, Files),
    member(FileState, Files),
    FileState = file_state(Name, _, _, _, _, _, _, _), !.

set_file_state(Name, NewFileState,
               state(Vars, Procs, Out, Files, Err, Classes, Self, UI, Cont),
               state(Vars, Procs, Out, NewFiles, Err, Classes, Self, UI, Cont)) :-
    NewFileState = file_state(Name, _, _, _, _, _, _, _),
    ( select(file_state(Name, _, _, _, _, _, _, _), Files, RestFiles)
    -> NewFiles = [NewFileState|RestFiles]
    ;  NewFiles = [NewFileState|Files]
    ).

% Sequential position, kept with the files so it survives procedure return:
% cursor(Key, At). Key is none (record order) or a key name. At is start,
% from(KeyValues) or at(KeyValues, RecordIndex).
get_cursor(File, State, Cursor) :-
    get_files(State, Files),
    ( memberchk(file_cursor(File, Cursor0), Files) -> Cursor = Cursor0 ; Cursor = cursor(none, start) ).

set_cursor(File, Cursor,
           state(Vars, Procs, Out, Files, Err, Classes, Self, UI, Cont),
           state(Vars, Procs, Out, NewFiles, Err, Classes, Self, UI, Cont)) :-
    ( selectchk(file_cursor(File, _), Files, Rest) -> true ; Rest = Files ),
    append(Rest, [file_cursor(File, Cursor)], NewFiles).

is_queue(Name, State) :-
    get_vars(State, Vars),
    \+ memberchk(var(file_driver(Name), _), Vars).

find_file_by_prefix(Prefix, State, FileState) :-
    get_files(State, Files),
    member(FileState, Files),
    FileState = file_state(_, Prefix, _, _, _, _, _, _), !.

%------------------------------------------------------------
% Record Buffer Operations
%------------------------------------------------------------

field_index(FieldName, Fields, Index) :-
    nth0(Index, Fields, field(F, _, _)), same_name(FieldName, F), !.
% Group.Field: record groups are flattened, so use the last component
field_index(FieldName, Fields, Index) :-
    atom(FieldName), atomic_list_concat(Parts, '.', FieldName), Parts = [_, _|_],
    last(Parts, Last), field_index(Last, Fields, Index).

get_buffer_field(FieldName, file_state(_, _, _, Fields, _, Buffer, _, _), Value) :-
    field_index(FieldName, Fields, Index),
    nth0(Index, Buffer, Value), !.
get_buffer_field(FieldName, _, _) :-
    format(user_error, "Error: Unknown field '~w'~n", [FieldName]),
    fail.

set_buffer_field(FieldName, Value,
                 file_state(Name, Prefix, Keys, Fields, Records, Buffer, Pos, Open),
                 file_state(Name, Prefix, Keys, Fields, Records, NewBuffer, Pos, Open)) :-
    field_index(FieldName, Fields, Index),
    nth0(Index, Fields, field(_, Type, Size)),
    coerce(Type, Size, Value, Stored),
    replace_nth0(Index, Buffer, Stored, NewBuffer), !.

create_empty_buffer([], []).
create_empty_buffer([field(_, Type, Size)|Rest], [Value|Values]) :-
    default_value(Type, Size, Value),
    create_empty_buffer(Rest, Values).

%------------------------------------------------------------
% Default Values
%------------------------------------------------------------

default_value(Type, Size, Value) :- type_default(Type, Size, Value).

%------------------------------------------------------------
% List Utilities
%------------------------------------------------------------

replace_nth0(0, [_|T], X, [X|T]) :- !.
replace_nth0(N, [H|T], X, [H|R]) :-
    N > 0,
    N1 is N - 1,
    replace_nth0(N1, T, X, R).
