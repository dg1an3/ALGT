!============================================================
! procedure_features.clw - Prototypes and Parameters
! Demonstrates: PROC (a result that may be ignored), an omittable
!   by-reference QUEUE parameter of a named type, LIKE(Type) OVER a
!   *GROUP parameter, OMITTED, STATIC and THREAD globals
! Demo() returns its results joined with '|'.
!============================================================

  PROGRAM

  MAP
    Demo(),STRING
    Bump(),LONG,PROC                      ! PROC: callers may ignore the result
    Count(<*Row:Type P:Rows>),LONG        ! an omittable QUEUE, by reference
    SumPair(*GROUP P:G),LONG
  END

Row:Type      QUEUE,TYPE
N               LONG
              END

Pair:Type     GROUP,TYPE
A               LONG
B               LONG
              END

Calls         LONG,STATIC                 ! storage attributes on globals
Session       STRING(10),THREAD


  CODE
    MESSAGE(Demo())

Demo PROCEDURE()
Rows        Row:Type
Pair        GROUP(Pair:Type).
Out         STRING(100)
  CODE
  Bump()                                  ! result ignored: allowed by PROC
  Bump()
  Rows.N = 1
  ADD(Rows)
  ADD(Rows)
  Pair.A = 4
  Pair.B = 6
  Session = 'main'
  Out = Calls & '|' & Count(Rows) & ',' & Count() & '|' & SumPair(Pair) & '|' & CLIP(Session)
  RETURN(CLIP(Out))

Bump PROCEDURE()
  CODE
  Calls += 1
  RETURN(Calls)

Count PROCEDURE(<*Row:Type P:Rows>)
  CODE
  IF OMITTED(P:Rows) THEN RETURN(-1).
  RETURN(RECORDS(P:Rows))

! A typed view of an untyped GROUP parameter: L:A and L:B are its bytes
SumPair PROCEDURE(*GROUP P:G)
Local       LIKE(Pair:Type),PRE(L),OVER(P:G)
  CODE
  RETURN(L:A + L:B)
