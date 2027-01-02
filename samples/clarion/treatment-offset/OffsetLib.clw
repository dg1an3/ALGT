  MEMBER()

! Declaration forms that shared include files use
Shift:Half       EQUATE(.5)                     ! no digit before the point
Shift:Tag        EQUATE('AP' & 'SI')          ! a joined string constant
Axis          ITEMIZE(1),PRE
AP              EQUATE
SI              EQUATE
Again           EQUATE(Axis:AP)           ! names an earlier entry
              END
Shift:Id_T       EQUATE(LONG)
Shift:Count_T    EQUATE(Shift:Id_T)              ! a type EQUATE of a type EQUATE
Shift:Type       GROUP,TYPE
Value           LONG
              END

  MAP
    OLFieldOfControl(LONG pControl),LONG,C,NAME('OLFieldOfControl'),EXPORT
    OLShiftColumns(LONG pColumn, LONG pWidth),LONG,C,NAME('OLShiftColumns'),EXPORT
    OLShiftRecord(LONG pValue),LONG,C,NAME('OLShiftRecord'),EXPORT
    OLLockShift(LONG pLocked, LONG pSlot),LONG,C,NAME('OLLockShift'),EXPORT
    OLTitleForm(LONG pShiftMm),LONG,C,NAME('OLTitleForm'),EXPORT
    TitleLength(WINDOW pForm, LONG pShiftMm),LONG
    OLInit(),LONG,C,NAME('OLInit'),EXPORT
    OLSetField(LONG id, LONG val),LONG,C,NAME('OLSetField'),EXPORT
    OLCalcBtn(),LONG,C,NAME('OLCalcBtn'),EXPORT
    OLClearBtn(),LONG,C,NAME('OLClearBtn'),EXPORT
    OLGetVar(LONG id),LONG,C,NAME('OLGetVar'),EXPORT
    ISqrt(LONG),LONG
  END

! Variable IDs:
!   1=APValue, 2=APDir(1=Ant,2=Post)
!   3=SIValue, 4=SIDir(1=Sup,2=Inf)
!   5=LRValue, 6=LRDir(1=Left,2=Right)
!   7=Magnitude, 8=OffsetDate, 9=OffsetTime, 10=DataSource
! Shift values in mm, always positive after normalization
APValue    LONG(0)
APDir      LONG(1)
SIValue    LONG(0)
SIDir      LONG(1)
LRValue    LONG(0)
LRDir      LONG(1)
Magnitude  LONG(0)
OffsetDate LONG(0)
OffsetTime LONG(0)
DataSource LONG(1)

OLInit PROCEDURE()
  CODE
  APValue = 0
  APDir = 1
  SIValue = 0
  SIDir = 1
  LRValue = 0
  LRDir = 1
  Magnitude = 0
  OffsetDate = 0
  OffsetTime = 0
  DataSource = 1
  RETURN 0

OLSetField PROCEDURE(LONG id, LONG val)
  CODE
  CASE id
  OF 1
    IF val < 0
      APValue = 0 - val
      IF APDir = 1 THEN APDir = 2 ELSE APDir = 1.
    ELSE
      APValue = val
    END
  OF 2
    APDir = val
  OF 3
    IF val < 0
      SIValue = 0 - val
      IF SIDir = 1 THEN SIDir = 2 ELSE SIDir = 1.
    ELSE
      SIValue = val
    END
  OF 4
    SIDir = val
  OF 5
    IF val < 0
      LRValue = 0 - val
      IF LRDir = 1 THEN LRDir = 2 ELSE LRDir = 1.
    ELSE
      LRValue = val
    END
  OF 6
    LRDir = val
  OF 7
    Magnitude = val
  OF 8
    OffsetDate = val
  OF 9
    OffsetTime = val
  OF 10
    DataSource = val
  ELSE
    RETURN -1
  END
  RETURN 0

OLCalcBtn PROCEDURE()
  CODE
  Magnitude = ISqrt(APValue * APValue + SIValue * SIValue + LRValue * LRValue)
  RETURN Magnitude

OLClearBtn PROCEDURE()
  CODE
  APValue = 0
  APDir = 1
  SIValue = 0
  SIDir = 1
  LRValue = 0
  LRDir = 1
  Magnitude = 0
  OffsetDate = 0
  OffsetTime = 0
  DataSource = 1
  RETURN 0

OLGetVar PROCEDURE(LONG id)
  CODE
  CASE id
  OF 1
    RETURN APValue
  OF 2
    RETURN APDir
  OF 3
    RETURN SIValue
  OF 4
    RETURN SIDir
  OF 5
    RETURN LRValue
  OF 6
    RETURN LRDir
  OF 7
    RETURN Magnitude
  OF 8
    RETURN OffsetDate
  OF 9
    RETURN OffsetTime
  OF 10
    RETURN DataSource
  END
  RETURN -99999

! Integer square root via Newton's method
ISqrt PROCEDURE(LONG n)
x  LONG
x1 LONG
  CODE
  IF n <= 0 THEN RETURN 0.
  x = n
  x1 = (x + 1) / 2
  LOOP WHILE x1 < x
    x = x1
    x1 = (x + n / x) / 2
  END
  RETURN x

! The variable ID (as for OLSetField) that an entry-form control edits, or 0.
! ACCEPTED() and FIELD() report these control numbers in an ACCEPT loop.
OLFieldOfControl PROCEDURE(LONG pControl)
FormAP       LONG
FormSI       LONG
FormLR       LONG
EntryForm    WINDOW('Shifts'),AT(,,180,80)
               PROMPT('Ant/Post'),AT(5,5),USE(?APPrompt)
               ENTRY(@n4),AT(60,5,40,10),USE(FormAP)
               PROMPT('Sup/Inf'),AT(5,20),USE(?SIPrompt)
               ENTRY(@n4),AT(60,20,40,10),USE(FormSI)
               PROMPT('Left/Right'),AT(5,35),USE(?LRPrompt)
               ENTRY(@n4),AT(60,35,40,10),USE(FormLR)
             END
  CODE
  CASE pControl
  OF ?FormAP
    RETURN 1
  OF ?FormSI
    RETURN 3
  OF ?FORMLR                    ! names are case-insensitive
    RETURN 5
  END
  RETURN 0

! Titles the shift form and returns the length of the title it shows.
OLTitleForm PROCEDURE(LONG pShiftMm)
TitleForm    WINDOW('Shifts'),AT(,,180,40)
             END
Length       LONG
  CODE
  OPEN(TitleForm)
  Length = TitleLength(TitleForm, pShiftMm)
  CLOSE(TitleForm)
  RETURN Length

TitleLength PROCEDURE(WINDOW pForm, LONG pShiftMm)
  CODE
  pForm{PROP:Text} = 'Shift ' & pShiftMm & ' mm'
  RETURN LEN(CLIP(pForm{PROP:Text}))

! Sets one column of the shift list, and the red text of style 2, then reads
! both columns back: width 1 * 1000 + width 2, + 1000000 if the style holds.
OLShiftColumns PROCEDURE(LONG pColumn, LONG pWidth)
ShiftList    WINDOW('Shifts'),AT(,,180,80)
               LIST,AT(5,5,170,70),USE(?Shifts),FORMAT('40L|40R|'),FROM('AP|SI')
             END
Result       LONG
  CODE
  OPEN(ShiftList)
  ?Shifts{PROPLIST:Width, 1} = 20
  ?Shifts{PROPLIST:Width, 2} = 20
  ?Shifts{PROPLIST:Width, pColumn} = pWidth
  ?Shifts{PROPSTYLE:TextColor, 2} = 255
  Result = ?Shifts{PROPLIST:Width, 1} * 1000 + ?Shifts{PROPLIST:Width, 2}
  IF ?Shifts{PROPSTYLE:TextColor, 2} = 255 THEN Result += 1000000.
  CLOSE(ShiftList)
  RETURN Result

! Keeps pValue in a queue and returns, as digits: the value * 10000,
! a sum of ITEMIZE entries * 1000, the joined string's length * 100,
! half of it * 10, and 1 for a new reference field being NULL.
OLShiftRecord PROCEDURE(LONG pValue)
Wrapped      USHORT
Count        Shift:Count_T
Half         REAL
Result       LONG
Held         GROUP,PRE(HL)
               GROUP(Shift:Type).
             END
Kept         QUEUE(),PRE(KP)
               LIKE(Shift:Type)
Source         &LONG
             END
  CODE
  FREE(Kept)
  Wrapped = 65536 + pValue                 ! wraps at 16 bits
  CLEAR(Kept)
  KP:Value = Wrapped
  ADD(Kept)
  CLEAR(Kept)
  GET(Kept, 1)
  HL:Value = Axis:Again + Axis:SI
  Count = LEN(Shift:Tag)
  Half = Shift:Half * Count
  Result = KP:Value * 10000 + HL:Value * 1000 + Count * 100 + Half * 10
  IF KP:Source &= NULL THEN Result += 1.
  FREE(Kept)
  RETURN Result

! Shows only the controls that apply, then finds a row by two fields.
! pLocked disables the edit buttons; the result's digits are: Accept and Delete
! disabled, Delete hidden, and the value of the row Course=2, Slot=pSlot.
OLLockShift PROCEDURE(LONG pLocked, LONG pSlot)
LockWin    WINDOW('Edit'),AT(,,160,60)
               BUTTON('Accept'),AT(5,5),USE(?Accept)
               BUTTON('Change'),AT(55,5),USE(?Change)
               BUTTON('Delete'),AT(105,5),USE(?Delete)
             END
Shifts        QUEUE,PRE(R)
Course           LONG
Slot          LONG
Shift          LONG
             END
Row          LONG
Result       LONG
  CODE
  FREE(Shifts)
  LOOP Row = 1 TO 4
    R:Course = INT((Row + 1) / 2)
    R:Slot = 2 - Row % 2
    R:Shift = Row * 11
    ADD(Shifts)
  .
  OPEN(LockWin)
  IF pLocked
    DISABLE(?Accept, ?Delete)
    HIDE(?Delete)
  ELSE
    DISABLE(?Accept, ?Delete)
    ENABLE(?Accept, ?Delete)
    HIDE(?Change, ?Delete)
    UNHIDE(?Change, ?Delete)
  .
  CLEAR(Shifts)
  R:Course = 2
  R:Slot = pSlot
  GET(Shifts, R:Course, R:Slot)
  IF ERRORCODE() THEN R:Shift = 99.
  Result = ?Accept{PROP:Disable} * 100000 + ?Delete{PROP:Disable} * 10000 |
         + ?Delete{PROP:Hide} * 1000 + R:Shift
  CLOSE(LockWin)
  FREE(Shifts)
  RETURN Result
