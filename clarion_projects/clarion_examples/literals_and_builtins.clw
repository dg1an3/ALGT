!============================================================
! literals_and_builtins.clw - Literals, EQUATE labels and Built-ins
! Demonstrates: <n> and {n} in string literals, binary and octal
!   numbers, EQUATE labels ending in $ or colons, STRPOS, INRANGE,
!   CHARLEN, BSTRING, INSTRING step and start, XOR, SETCURSOR,
!   SETTODAY and SETCLOCK
! Demo() returns its results joined with '|'.
!============================================================

  PROGRAM

  MAP
    Demo(),STRING
  END

CRLF          EQUATE('<13,10>')           ! characters by code
FLAG:READ     EQUATE(00000001b)           ! binary
FLAG:WRITE    EQUATE(00000010b)
MODE:ALL      EQUATE(777o)                ! octal
RPT:TOTAL$    EQUATE(30)                  ! labels may end in $ ...
SPARE_BIT:::  EQUATE(8)                   ! ... or in colons


  CODE
    MESSAGE(Demo())

Demo PROCEDURE()
Line        STRING('a<9>b')               ! a TAB between a and b
Wide        BSTRING
Out         STRING(200)
  CODE
  ! <n,n> is characters by code, <0FFh> in hex, << is <, X{n} repeats X
  Out = LEN(CRLF) & ',' & VAL(Line[2]) & ',' & VAL('<0FFh>') & ',' & 'x{3}' & ',' & '<<tag>'

  ! Numbers in binary and octal
  Out = CLIP(Out) & '|' & BOR(FLAG:READ, FLAG:WRITE) & ',' & MODE:ALL & ',' & RPT:TOTAL$ & ',' & SPARE_BIT:::

  ! STRPOS matches a regular expression; INRANGE; CHARLEN; BSTRING grows as needed
  Wide = 'a longer text than any declared size'
  Out = CLIP(Out) & '|' & STRPOS('abc123', '[0-9]+') & ',' & INRANGE(5, 1, 10) & ',' & CHARLEN('abc') & ',' & LEN(Wide)

  ! INSTRING(sub, s, step, start): the step defaults to LEN(sub), so only
  ! positions 1, 3, 5... are tried here; a step of 1 tries every position
  Out = CLIP(Out) & '|' & INSTRING('ab', 'xabab') & ',' & INSTRING('ab', 'xabab', 1) & ',' & INSTRING('b', 'abab', 1, 3)

  ! XOR is a logical operator
  Out = CLIP(Out) & '|' & CHOOSE((1 = 1) XOR (2 = 3), 'xor', 'no')

  ! SETCURSOR has no effect here; SETTODAY and SETCLOCK set what TODAY() and CLOCK() return
  SETCURSOR(CURSOR:Wait)
  SETTODAY(DATE(1, 20, 2009))
  SETCLOCK(9 * 360000 + 1)
  Out = CLIP(Out) & '|' & YEAR(TODAY()) & ',' & MONTH(TODAY()) & ',' & DAY(TODAY()) & ',' & INT(CLOCK() / 360000)
  RETURN(CLIP(Out))
