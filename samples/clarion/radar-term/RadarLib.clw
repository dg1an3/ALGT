  MEMBER()
! =============================================================================
! RadarLib.clw — Radar terminal station/picture/parameter management DLL
!
! Original Modula-2 (E250TERM.MOD):
!   PROCEDURE Options;
!   (* Interactive menu: Phone, Comm port, Baud rate, AutoInterval *)
!
! Original Pascal (RADAR.PAS):
!   procedure LoadStation;
!   procedure SelectStation;
!
! Clarion is case-insensitive; this file uses variant casing to demonstrate.
! =============================================================================

  INCLUDE('RadarEquates.inc')

StationFile FILE,DRIVER('DOS'),NAME('Stations.dat'),CREATE,PRE(ST)
Record      RECORD
Number        LONG
Name          STRING(30)
Phone         STRING(20)
CommPort      BYTE
BaudRate      LONG
AutoInterval  LONG
            END
          END

! Original Pascal (RADAR.PAS):
!   type PicRec = record
!     FileName: string[12];
!     FileDate, FileTime: integer;
!     Time: TimeRec;
!     Tilt: TiltType;
!     Range: RangeType;
!     Gain: GainType;
!   end;
!
!   procedure InsertPic(ForPic: PicRec);
!   { Insert picture into sorted list }

PictureFile FILE,DRIVER('DOS'),NAME('Pictures.dat'),CREATE,PRE(PIC)
record      RECORD
FileName      STRING(12)
Year          SHORT
Month         BYTE
Day           BYTE
Hour          BYTE
Minute        BYTE
Tilt          BYTE
Range         BYTE
Gain          BYTE
            END
          END

StBuf GROUP,PRE(SB)
Number        LONG
Name          STRING(30)
Phone         STRING(20)
CommPort      BYTE
baudRate      LONG
autoInterval  LONG
      END

PicTemp   FILE,DRIVER('DOS'),NAME('PicTemp.dat'),CREATE,PRE(PT)
Record      RECORD
FileName      STRING(12)
Year          SHORT
Month         BYTE
Day           BYTE
Hour          BYTE
Minute        BYTE
Tilt          BYTE
Range         BYTE
Gain          BYTE
            END
          END

PicBuf GROUP,PRE(PB)
FileName      STRING(12)
Year          SHORT
Month         BYTE
Day           BYTE
Hour          BYTE
Minute        BYTE
Tilt          BYTE
Range         BYTE
Gain          BYTE
       END

! Original Pascal (RADAR.PAS):
!   type TiltType = 0..11;
!        RangeType = 0..4;
!        GainType = 1..17;
!        ModeType = (Modem, Interactive, WaitPic, RxPic, RxGraph);
!
!   procedure SetParams(ForBuf: Gen8Type; var Params: ParamType);

ParamBuf GROUP,PRE(PM)
Tilt          LONG
Range         LONG
Gain          LONG
         END

curTilt    BYTE(0)
curRange   BYTE(0)
curGain    BYTE(1)
curMode    BYTE(0)
CurStation LONG(0)
picCount   LONG(0)
stCount    LONG(0)
modeChanges LONG(0)

! Pictures in file order, for the newest-picture and latest-at-range lookups.
PicQ      QUEUE,PRE(PQ)
Stamp       REAL          ! minutes since the Clarion date epoch
Idx         LONG          ! 1-based position in Pictures.dat
Range       LONG
          END

! Strongest echo (dBZ) of each sector and range ring of the current scan
EchoGrid  SHORT,DIM(ECHO_SECTORS, ECHO_RINGS)

! Sectors with weather, strongest first
StormType QUEUE,TYPE
Peak        LONG
Sector      LONG
          END

StormQ    QUEUE(StormType),PRE(SQ)
          END

! Declaration forms that shared include files use
Scan:Half       EQUATE(.5)                     ! no digit before the point
Scan:Tag        EQUATE('LO' & 'HI')          ! a joined string constant
Cut          ITEMIZE(1),PRE
LO              EQUATE
HI              EQUATE
Again           EQUATE(Cut:LO)           ! names an earlier entry
              END
Scan:Id_T       EQUATE(LONG)
Scan:Count_T    EQUATE(Scan:Id_T)              ! a type EQUATE of a type EQUATE
Scan:Type       GROUP,TYPE
Value           LONG
              END

  MAP
    RLParamOfControl(LONG pControl),LONG,C,NAME('RLParamOfControl'),EXPORT
    RLEchoColumn(LONG pColumn, LONG pWidth),LONG,C,NAME('RLEchoColumn'),EXPORT
    RLScanRecord(LONG pValue),LONG,C,NAME('RLScanRecord'),EXPORT
    RLLockTrack(LONG pLocked, LONG pSlot),LONG,C,NAME('RLLockTrack'),EXPORT
    RLTitleForm(LONG pTilt),LONG,C,NAME('RLTitleForm'),EXPORT
    TitleLength(WINDOW pForm, LONG pTilt),LONG
    MODULE('kernel32')
      MemCopy(LONG dest, LONG src, LONG len),RAW,PASCAL,NAME('RtlMoveMemory')
    END
    RLOpen(),LONG,C,NAME('RLOpen'),EXPORT
    RLClose(),LONG,C,NAME('RLClose'),EXPORT
    RLAddStation(LONG number, LONG namePtr, LONG nameLen, LONG phonePtr, LONG phoneLen, LONG commPort, LONG baudRate, LONG autoInterval),LONG,C,NAME('RLAddStation'),EXPORT
    RLGetStation(LONG index, LONG bufPtr),LONG,C,NAME('RLGetStation'),EXPORT
    RLGetStationCount(),LONG,C,NAME('RLGetStationCount'),EXPORT
    RLSelectStation(LONG index),LONG,C,NAME('RLSelectStation'),EXPORT
    RLSetParams(LONG tilt, LONG range, LONG gain),LONG,C,NAME('RLSetParams'),EXPORT
    RLGetParams(LONG bufPtr),LONG,C,NAME('RLGetParams'),EXPORT
    RLSetMode(LONG mode),LONG,C,NAME('RLSetMode'),EXPORT
    RLGetMode(),LONG,C,NAME('RLGetMode'),EXPORT
    RLAddPicture(LONG namePtr, LONG nameLen, LONG year, LONG month, LONG day, LONG hour, LONG minute, LONG tilt, LONG range, LONG gain),LONG,C,NAME('RLAddPicture'),EXPORT
    RLGetPicture(LONG index, LONG bufPtr),LONG,C,NAME('RLGetPicture'),EXPORT
    RLGetPictureCount(),LONG,C,NAME('RLGetPictureCount'),EXPORT
    RLDeletePicture(LONG index),LONG,C,NAME('RLDeletePicture'),EXPORT
    RLRangeToKm(LONG rangeCode),LONG,C,NAME('RLRangeToKm'),EXPORT
    ! --- Echo intensity, range rings and picture lookups ---
    RLReflectivityDbz(REAL z),REAL,C,NAME('RLReflectivityDbz'),EXPORT
    RLVipLevel(LONG dbz),LONG,C,NAME('RLVipLevel'),EXPORT
    RLRingPoint(LONG rangeCode, LONG bearingDeg, LONG axis),LONG,C,NAME('RLRingPoint'),EXPORT
    RLPointRangeKm(LONG dx, LONG dy),LONG,C,NAME('RLPointRangeKm'),EXPORT
    RLNewestPicture(),LONG,C,NAME('RLNewestPicture'),EXPORT
    RLLatestAtRange(LONG rangeCode),LONG,C,NAME('RLLatestAtRange'),EXPORT
    RLPictureExpiry(LONG index, LONG keepDays),LONG,C,NAME('RLPictureExpiry'),EXPORT
    RLClearEchoes(),LONG,C,NAME('RLClearEchoes'),EXPORT
    RLSetEcho(LONG sector, LONG ring, LONG dbz),LONG,C,NAME('RLSetEcho'),EXPORT
    RLStormSector(LONG rank),LONG,C,NAME('RLStormSector'),EXPORT
    RankStorms(*StormType Q),PRIVATE
    CountRecs(*FILE F),LONG,PRIVATE
    LoadPicQueue(),PRIVATE
  END

! =============================================================================
! Station management procedures
!
! Original Modula-2 (E250TERM.MOD):
!   PROCEDURE Options;
!   (* Interactive menu: Phone, Comm port, Baud rate, AutoInterval *)
!
! Original Pascal (RADAR.PAS):
!   procedure LoadStation;
!   procedure SelectStation;
! =============================================================================

RLOpen Procedure()
  Code
  OPEN(StationFile)
  If ERRORCODE()
    CREATE(StationFile)
    If ERRORCODE() Then Return -1.
    OPEN(StationFile)
    If ERRORCODE() Then Return -1.
  END
  OPEN(PictureFile)
  If ERRORCODE()
    CREATE(PictureFile)
    If ERRORCODE() Then Return -1.
    OPEN(PictureFile)
    If ERRORCODE() Then Return -1.
  END
  stCount = CountRecs(StationFile)
  picCount = CountRecs(PictureFile)
  curTilt = 0
  curRange = 0
  curGain = 1
  curMode = 0
  CurStation = 0
  Return 0

RLClose Procedure()
  Code
  CLOSE(StationFile)
  CLOSE(PictureFile)
  Return 0

RLAddStation Procedure(LONG number, LONG namePtr, LONG nameLen, LONG phonePtr, LONG phoneLen, LONG commPort, LONG baudRate, LONG autoInterval)
  Code
  CLEAR(ST:Record)
  ST:Number = number
  If nameLen > 30 Then nameLen = 30.
  If nameLen > 0
    MemCopy(ADDRESS(ST:Name), namePtr, nameLen)
  END
  If phoneLen > 20 Then phoneLen = 20.
  If phoneLen > 0
    MemCopy(ADDRESS(ST:Phone), phonePtr, phoneLen)
  END
  ST:CommPort = commPort
  ST:BaudRate = baudRate
  ST:AutoInterval = autoInterval
  ADD(StationFile)
  If ERRORCODE() Then Return -1.
  stCount += 1
  Return 0

RLGetStation Procedure(LONG index, LONG bufPtr)
cnt LONG(0)
  Code
  SET(StationFile)
  LOOP
    NEXT(StationFile)
    If ERRORCODE() Then Return -1.
    cnt += 1
    If cnt = index
      SB:Number = ST:Number
      SB:Name = ST:Name
      SB:Phone = ST:Phone
      SB:CommPort = ST:CommPort
      SB:baudRate = ST:BaudRate
      SB:autoInterval = ST:AutoInterval
      MemCopy(bufPtr, ADDRESS(StBuf), SIZE(StBuf))
      Return 0
    END
  END
  Return -1

RLGetStationCount Procedure()
  Code
  Return stCount

RLSelectStation Procedure(LONG index)
  Code
  If index < 1 OR index > stCount Then Return -1.
  CurStation = index
  Return 0

! =============================================================================
! Parameter control procedures
!
! Original Pascal (RADAR.PAS):
!   type TiltType = 0..11;
!        RangeType = 0..4;
!        GainType = 1..17;
!        ModeType = (Modem, Interactive, WaitPic, RxPic, RxGraph);
!
!   procedure SetParams(ForBuf: Gen8Type; var Params: ParamType);
! =============================================================================

RLSetParams Procedure(LONG tilt, LONG range, LONG gain)
  Code
  If tilt < 0 OR tilt > MAX_TILT Then Return -1.
  If range < 0 OR range > MAX_RANGE_CODE Then Return -1.
  If gain < MIN_GAIN OR gain > MAX_GAIN Then Return -1.
  curTilt = tilt
  curRange = range
  curGain = gain
  Return 0

RLGetParams Procedure(LONG bufPtr)
  Code
  PM:Tilt = curTilt
  PM:Range = curRange
  PM:Gain = curGain
  MemCopy(bufPtr, ADDRESS(ParamBuf), SIZE(ParamBuf))
  Return 0

RLSetMode Procedure(LONG mode)
  Code
  If mode < MODE:Modem OR mode > MODE:RxPic Then Return -1.
  COMPILE('!end-trace', RADAR_TRACE = 1)
  If mode <> curMode Then modeChanges += 1.
  !end-trace
  curMode = mode
  Return 0

RLGetMode Procedure()
  Code
  Return curMode

! =============================================================================
! Picture management procedures
!
! Original Pascal (RADAR.PAS):
!   type PicRec = record
!     FileName: string[12];
!     FileDate, FileTime: integer;
!     Time: TimeRec;
!     Tilt: TiltType;
!     Range: RangeType;
!     Gain: GainType;
!   end;
!
!   procedure InsertPic(ForPic: PicRec);
!   { Insert picture into sorted list }
! =============================================================================

RLAddPicture Procedure(LONG namePtr, LONG nameLen, LONG year, LONG month, LONG day, LONG hour, LONG minute, LONG tilt, LONG range, LONG gain)
  Code
  CLEAR(PIC:Record)
  If nameLen > 12 Then nameLen = 12.
  If nameLen > 0
    MemCopy(ADDRESS(PIC:FileName), namePtr, nameLen)
  END
  PIC:Year = year
  PIC:Month = month
  PIC:Day = day
  PIC:Hour = hour
  PIC:Minute = minute
  PIC:Tilt = tilt
  PIC:Range = range
  PIC:Gain = gain
  ADD(PictureFile)
  If ERRORCODE() Then Return -1.
  picCount += 1
  Return picCount

RLGetPicture Procedure(LONG index, LONG bufPtr)
cnt LONG(0)
  Code
  SET(PictureFile)
  LOOP
    NEXT(PictureFile)
    If ERRORCODE() Then Return -1.
    cnt += 1
    If cnt = index
      PB:FileName = PIC:FileName
      PB:Year = PIC:Year
      PB:Month = PIC:Month
      PB:Day = PIC:Day
      PB:Hour = PIC:Hour
      PB:Minute = PIC:Minute
      PB:Tilt = PIC:Tilt
      PB:Range = PIC:Range
      PB:Gain = PIC:Gain
      MemCopy(bufPtr, ADDRESS(PicBuf), SIZE(PicBuf))
      Return 0
    END
  END
  Return -1

RLGetPictureCount Procedure()
  Code
  Return picCount

RLDeletePicture Procedure(LONG index)
cnt LONG(0)
  Code
  If index < 1 OR index > picCount Then Return -1.
  ! DOS driver does not support DELETE; copy all except target to temp file
  CREATE(PicTemp)
  OPEN(PicTemp)
  If ERRORCODE() Then Return -1.
  cnt = 0
  SET(PictureFile)
  LOOP
    NEXT(PictureFile)
    If ERRORCODE() Then BREAK.
    cnt += 1
    If cnt <> index
      CLEAR(PT:Record)
      PT:FileName = PIC:FileName
      PT:Year = PIC:Year
      PT:Month = PIC:Month
      PT:Day = PIC:Day
      PT:Hour = PIC:Hour
      PT:Minute = PIC:Minute
      PT:Tilt = PIC:Tilt
      PT:Range = PIC:Range
      PT:Gain = PIC:Gain
      ADD(PicTemp)
    END
  END
  CLOSE(PicTemp)
  CLOSE(PictureFile)
  REMOVE('Pictures.dat')
  RENAME('PicTemp.dat','Pictures.dat')
  OPEN(PictureFile)
  picCount -= 1
  Return 0

! =============================================================================
! Range conversion
!
! Original: Range codes 0-4 map to 25/50/100/200/400 km radar range
! Used in E250SCRN.MOD WriteRngMks for drawing concentric range circles
! =============================================================================

RLRangeToKm Procedure(LONG rangeCode)
  Code
  If rangeCode < 0 OR rangeCode > MAX_RANGE_CODE Then Return -1.
  Return BSHIFT(BASE_RANGE_KM, rangeCode)     ! 25, 50, 100, 200, 400

! =============================================================================
! Echo intensity
!
! The E250 terminal shaded echoes by NWS VIP level. Reflectivity in dBZ is
! 10 * log10(Z), with Z in mm^6/m^3. VIP levels by dBZ:
!   1: 18-29  2: 30-40  3: 41-45  4: 46-49  5: 50-56  6: 57 and above
! =============================================================================

RLReflectivityDbz Procedure(REAL z)
  Code
  If z <= 0 Then Return -99.
  Return 10 * LOG10(z)

RLVipLevel Procedure(LONG dbz)
Level LONG(0)
  Code
  Case dbz
  Of 18 TO 29
    Level = 1
  Of 30 TO 40
    Level = 2
  Of 41 TO 45
    Level = 3
  Of 46 TO 49
    Level = 4
  Of 50 TO 56
    Level = 5
  ELSE
    If dbz >= 57
      Level = 6
    ELSIF dbz < 0
      Level = -1
    END
  END
  Return Level

! =============================================================================
! Range rings
!
! Original: E250SCRN.MOD WriteRngMks drew the range marks one km per pixel,
! north up. RLRingPoint gives the x (axis 1) or y (axis 2, screen down)
! offset of the point on a range ring at a compass bearing.
! =============================================================================

RLRingPoint Procedure(LONG rangeCode, LONG bearingDeg, LONG axis)
Km     LONG
Brg    LONG
Rad    REAL
Offset REAL
Pix    LONG
  Code
  Km = RLRangeToKm(rangeCode)
  If Km < 0 OR axis < 1 OR axis > 2 Then Return 0.
  Brg = bearingDeg % 360
  If Brg < 0 Then Brg += 360.
  Rad = Brg * DEG2RAD
  Offset = Km * CHOOSE(axis = 1, SIN(Rad), -COS(Rad))
  Pix = INT(ABS(Offset) + 0.5)
  Return CHOOSE(Offset < 0, -Pix, Pix)

RLPointRangeKm Procedure(LONG dx, LONG dy)
  Code
  Return INT(SQRT(dx * dx + dy * dy) + 0.5)

! =============================================================================
! Picture lookups
!
! Original Pascal (RADAR.PAS): InsertPic kept the picture list sorted by
! time. Here the list is read into a queue and sorted on demand.
! =============================================================================

RLNewestPicture Procedure()
  Code
  LoadPicQueue()
  If RECORDS(PicQ) = 0 Then Return 0.
  SORT(PicQ, -PQ:Stamp, -PQ:Idx)
  GET(PicQ, 1)
  Return PQ:Idx

! Last picture received at a range code, scanning back from the newest entry
RLLatestAtRange Procedure(LONG rangeCode)
  Code
  LoadPicQueue()
  LOOP I# = RECORDS(PicQ) TO 1 BY -1
    GET(PicQ, I#)
    If PQ:Range = rangeCode Then Return PQ:Idx.
  END
  Return 0

CountRecs Procedure(*FILE F)
n LONG(0)
  Code
  SET(F)
  LOOP
    NEXT(F)
    If ERRORCODE() Then BREAK.
    n += 1
  END
  Return n

LoadPicQueue Procedure()
Saved LIKE(PIC:Record)
  Code
  Saved = PIC:Record
  FREE(PicQ)
  SET(PictureFile)
  LOOP
    NEXT(PictureFile)
    If ERRORCODE() Then BREAK.
    PQ:Idx = RECORDS(PicQ) + 1
    DO StampPicture
    PQ:Range = PIC:Range
    ADD(PicQ)
  END
  PIC:Record = Saved

StampPicture ROUTINE
  DATA
Days LONG
  CODE
  Days = DATE(PIC:Month, PIC:Day, PIC:Year)
  PQ:Stamp = Days * 1440 + PIC:Hour * 60 + PIC:Minute

! Date a picture may be deleted when pictures are kept for a number of
! days, as YYYYMMDD; -1 when there is no such picture
RLPictureExpiry Procedure(LONG index, LONG keepDays)
Expires LONG
  Code
  If NOT INRANGE(index, 1, picCount) Then Return -1.
  SET(PictureFile)
  LOOP index TIMES
    NEXT(PictureFile)
    If ERRORCODE() Then Return -1.
  END
  PicBuf :=: PIC:Record
  Expires = DATE(PB:Month, PB:Day, PB:Year) + keepDays
  Return YEAR(Expires) * 10000 + MONTH(Expires) * 100 + DAY(Expires)

! =============================================================================
! Storm ranking: the operator is shown the sectors with weather, worst first
! =============================================================================

RLClearEchoes Procedure()
  Code
  LOOP S# = 1 TO MAXIMUM(EchoGrid, 1)
    LOOP R# = 1 TO MAXIMUM(EchoGrid, 2)
      EchoGrid[S#, R#] = 0
    END
  END
  Return 0

! Record an echo; a cell keeps its strongest one. -1 for a bad cell.
RLSetEcho Procedure(LONG sector, LONG ring, LONG dbz)
  Code
  If NOT INRANGE(sector, 1, MAXIMUM(EchoGrid, 1)) Then Return -1.
  If NOT INRANGE(ring, 1, MAXIMUM(EchoGrid, 2)) Then Return -1.
  If dbz > EchoGrid[sector, ring] Then EchoGrid[sector, ring] = dbz.
  Return 0

! Sector with the rank-th strongest echo (the lower sector at a tie), 0 if
! fewer sectors have weather (VIP level 1 or more)
RLStormSector Procedure(LONG rank)
  Code
  RankStorms(StormQ)
  If NOT INRANGE(rank, 1, RECORDS(StormQ)) Then Return 0.
  GET(StormQ, rank)
  Return SQ:Sector

RankStorms Procedure(*StormType Q)
S LONG
R LONG
  Code
  FREE(Q)
  LOOP S = 1 TO MAXIMUM(EchoGrid, 1)
    Q.Sector = S
    Q.Peak = 0
    LOOP R = 1 TO MAXIMUM(EchoGrid, 2)
      If EchoGrid[S, R] > Q.Peak Then Q.Peak = EchoGrid[S, R].
    END
    If RLVipLevel(Q.Peak) > 0 Then ADD(Q, -Q.Peak, Q.Sector).
  END

! The scan parameter a settings-form control edits: 1 tilt, 2 range, 3 gain,
! or 0. ACCEPTED() and FIELD() report these control numbers in an ACCEPT loop.
RLParamOfControl PROCEDURE(LONG pControl)
FormTilt     LONG
FormRange    LONG
FormGain     LONG
ParamForm    WINDOW('Scan'),AT(,,160,80)
               PROMPT('Tilt'),AT(5,5),USE(?TiltPrompt)
               ENTRY(@n2),AT(50,5,30,10),USE(FormTilt)
               PROMPT('Range'),AT(5,20),USE(?RangePrompt)
               ENTRY(@n2),AT(50,20,30,10),USE(FormRange)
               PROMPT('Gain'),AT(5,35),USE(?GainPrompt)
               ENTRY(@n2),AT(50,35,30,10),USE(FormGain)
             END
  CODE
  CASE pControl
  OF ?FormTilt
    RETURN 1
  OF ?FormRange
    RETURN 2
  OF ?FORMGAIN                  ! names are case-insensitive
    RETURN 3
  END
  RETURN 0

! Titles the scan form and returns the length of the title it shows.
RLTitleForm PROCEDURE(LONG pTilt)
TitleForm    WINDOW('Scan'),AT(,,160,40)
             END
Length       LONG
  CODE
  OPEN(TitleForm)
  Length = TitleLength(TitleForm, pTilt)
  CLOSE(TitleForm)
  RETURN Length

TitleLength PROCEDURE(WINDOW pForm, LONG pTilt)
  CODE
  pForm{PROP:Text} = 'Scan tilt ' & pTilt
  RETURN LEN(CLIP(pForm{PROP:Text}))

! Heads and sizes one column of the echo list, then reads both back:
! width * 100 + header length.
RLEchoColumn PROCEDURE(LONG pColumn, LONG pWidth)
EchoList     WINDOW('Echoes'),AT(,,180,80)
               LIST,AT(5,5,170,70),USE(?Echoes),FORMAT('30L|30L|'),FROM('Sector|Peak')
             END
Result       LONG
  CODE
  OPEN(EchoList)
  ?Echoes{PROPLIST:Header, pColumn} = 'Column ' & pColumn
  ?Echoes{PROPLIST:Width, pColumn} = pWidth
  Result = ?Echoes{PROPLIST:Width, pColumn} * 100 + LEN(CLIP(?Echoes{PROPLIST:Header, pColumn}))
  CLOSE(EchoList)
  RETURN Result

! Keeps pValue in a queue and returns, as digits: the value * 10000,
! a sum of ITEMIZE entries * 1000, the joined string's length * 100,
! half of it * 10, and 1 for a new reference field being NULL.
RLScanRecord PROCEDURE(LONG pValue)
Wrapped      USHORT
Count        Scan:Count_T
Half         REAL
Result       LONG
Held         GROUP,PRE(HL)
               GROUP(Scan:Type).
             END
Kept         QUEUE(),PRE(KP)
               LIKE(Scan:Type)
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
  HL:Value = Cut:Again + Cut:HI
  Count = LEN(Scan:Tag)
  Half = Scan:Half * Count
  Result = KP:Value * 10000 + HL:Value * 1000 + Count * 100 + Half * 10
  IF KP:Source &= NULL THEN Result += 1.
  FREE(Kept)
  RETURN Result

! Shows only the controls that apply, then finds a row by two fields.
! pLocked disables the edit buttons; the result's digits are: Accept and Delete
! disabled, Delete hidden, and the value of the row Track=2, Scan=pSlot.
RLLockTrack PROCEDURE(LONG pLocked, LONG pSlot)
LockWin    WINDOW('Edit'),AT(,,160,60)
               BUTTON('Accept'),AT(5,5),USE(?Accept)
               BUTTON('Change'),AT(55,5),USE(?Change)
               BUTTON('Delete'),AT(105,5),USE(?Delete)
             END
Plots        QUEUE,PRE(R)
Track           LONG
Scan          LONG
Range          LONG
             END
Row          LONG
Result       LONG
  CODE
  FREE(Plots)
  LOOP Row = 1 TO 4
    R:Track = INT((Row + 1) / 2)
    R:Scan = 2 - Row % 2
    R:Range = Row * 11
    ADD(Plots)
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
  CLEAR(Plots)
  R:Track = 2
  R:Scan = pSlot
  GET(Plots, R:Track, R:Scan)
  IF ERRORCODE() THEN R:Range = 99.
  Result = ?Accept{PROP:Disable} * 100000 + ?Delete{PROP:Disable} * 10000 |
         + ?Delete{PROP:Hide} * 1000 + R:Range
  CLOSE(LockWin)
  FREE(Plots)
  RETURN Result
