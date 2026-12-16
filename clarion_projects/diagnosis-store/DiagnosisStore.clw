  MEMBER()

DiagFile  FILE,DRIVER('DOS'),NAME('Diagnosis.dat'),CREATE,PRE(DX)
Record      RECORD
RecordID      LONG
PatientID     LONG
ICDCode       CSTRING(12)
Description   CSTRING(256)
TStage        CSTRING(8)
NStage        CSTRING(8)
MStage        CSTRING(8)
OverallStage  CSTRING(8)
DiagDate      LONG
Status        LONG
ApprovedBy    CSTRING(64)
ApprovedDate  LONG
            END
          END

DiagBuf   GROUP,PRE(DB)
RecordID      LONG
PatientID     LONG
ICDCode       CSTRING(12)
Description   CSTRING(256)
TStage        CSTRING(8)
NStage        CSTRING(8)
MStage        CSTRING(8)
OverallStage  CSTRING(8)
DiagDate      LONG
Status        LONG
ApprovedBy    CSTRING(64)
ApprovedDate  LONG
          END

NextID    LONG(0)
FilePos   LONG(0)

  MAP
    MODULE('kernel32')
      MemCopy(LONG dest, LONG src, LONG len),RAW,PASCAL,NAME('RtlMoveMemory')
    END
    FindRecord(LONG id),LONG,PRIVATE
    DSOpenStore(),LONG,C,NAME('DSOpenStore'),EXPORT
    DSCloseStore(),LONG,C,NAME('DSCloseStore'),EXPORT
    DSCreateDiagnosis(LONG,*CSTRING,*CSTRING,*CSTRING,*CSTRING,*CSTRING,*CSTRING,LONG),LONG,C,NAME('DSCreateDiagnosis'),EXPORT
    DSGetDiagnosis(LONG,LONG),LONG,C,NAME('DSGetDiagnosis'),EXPORT
    DSUpdateDiagnosis(LONG,LONG),LONG,C,NAME('DSUpdateDiagnosis'),EXPORT
    DSApproveDiagnosis(LONG,*CSTRING),LONG,C,NAME('DSApproveDiagnosis'),EXPORT
    DSDeleteDiagnosis(LONG),LONG,C,NAME('DSDeleteDiagnosis'),EXPORT
    DSListByPatient(LONG,LONG,LONG,LONG),LONG,C,NAME('DSListByPatient'),EXPORT
    DSCountDiagnoses(),LONG,C,NAME('DSCountDiagnoses'),EXPORT
    DSIcdCategory(*CSTRING),LONG,C,NAME('DSIcdCategory'),EXPORT
    CountRecords(*FILE F),LONG,PRIVATE
  END

FindRecord PROCEDURE(LONG id)
  CODE
  SET(DiagFile)
  LOOP
    NEXT(DiagFile)
    IF ERRORCODE() THEN RETURN 0.
    IF DX:RecordID = id
      RETURN POINTER(DiagFile)
    END
  END
  RETURN 0

DSOpenStore PROCEDURE()
  CODE
  OPEN(DiagFile)
  IF ERRORCODE()
    CREATE(DiagFile)
    IF ERRORCODE() THEN RETURN -2.
    OPEN(DiagFile)
    IF ERRORCODE() THEN RETURN -2.
  END
  NextID = 0
  SET(DiagFile)
  LOOP
    NEXT(DiagFile)
    IF ERRORCODE() THEN BREAK.
    IF DX:RecordID >= NextID
      NextID = DX:RecordID
    END
  END
  NextID += 1
  RETURN 0

DSCloseStore PROCEDURE()
  CODE
  CLOSE(DiagFile)
  RETURN 0

DSCreateDiagnosis PROCEDURE(LONG patientID, *CSTRING icdCode, *CSTRING desc, *CSTRING tstage, *CSTRING nstage, *CSTRING mstage, *CSTRING ostage, LONG diagDate)
  CODE
  CLEAR(DX:Record)
  DX:RecordID = NextID
  NextID += 1
  DX:PatientID = patientID
  DX:ICDCode = icdCode
  DX:Description = desc
  DX:TStage = tstage
  DX:NStage = nstage
  DX:MStage = mstage
  DX:OverallStage = ostage
  IF diagDate = 0
    DX:DiagDate = TODAY()
  ELSE
    DX:DiagDate = diagDate
  END
  DX:Status = 0
  ADD(DiagFile)
  IF ERRORCODE() THEN RETURN -2.
  RETURN DX:RecordID

DSGetDiagnosis PROCEDURE(LONG id, LONG bufPtr)
  CODE
  FilePos = FindRecord(id)
  IF FilePos = 0 THEN RETURN -1.
  GET(DiagFile, FilePos)
  IF ERRORCODE() THEN RETURN -1.
  DB:RecordID = DX:RecordID
  DB:PatientID = DX:PatientID
  DB:ICDCode = DX:ICDCode
  DB:Description = DX:Description
  DB:TStage = DX:TStage
  DB:NStage = DX:NStage
  DB:MStage = DX:MStage
  DB:OverallStage = DX:OverallStage
  DB:DiagDate = DX:DiagDate
  DB:Status = DX:Status
  DB:ApprovedBy = DX:ApprovedBy
  DB:ApprovedDate = DX:ApprovedDate
  MemCopy(bufPtr, ADDRESS(DiagBuf), SIZE(DiagBuf))
  RETURN 0

DSUpdateDiagnosis PROCEDURE(LONG id, LONG bufPtr)
  CODE
  FilePos = FindRecord(id)
  IF FilePos = 0 THEN RETURN -1.
  GET(DiagFile, FilePos)
  IF ERRORCODE() THEN RETURN -1.
  IF DX:Status <> 0 THEN RETURN -3.
  MemCopy(ADDRESS(DiagBuf), bufPtr, SIZE(DiagBuf))
  DX:PatientID = DB:PatientID
  DX:ICDCode = DB:ICDCode
  DX:Description = DB:Description
  DX:TStage = DB:TStage
  DX:NStage = DB:NStage
  DX:MStage = DB:MStage
  DX:OverallStage = DB:OverallStage
  DX:DiagDate = DB:DiagDate
  PUT(DiagFile)
  IF ERRORCODE() THEN RETURN -2.
  RETURN 0

DSApproveDiagnosis PROCEDURE(LONG id, *CSTRING approvedBy)
  CODE
  FilePos = FindRecord(id)
  IF FilePos = 0 THEN RETURN -1.
  GET(DiagFile, FilePos)
  IF ERRORCODE() THEN RETURN -1.
  IF DX:Status <> 0 THEN RETURN -3.
  DX:Status = 1
  DX:ApprovedBy = approvedBy
  DX:ApprovedDate = TODAY()
  PUT(DiagFile)
  IF ERRORCODE() THEN RETURN -2.
  RETURN 0

DSDeleteDiagnosis PROCEDURE(LONG id)
  CODE
  FilePos = FindRecord(id)
  IF FilePos = 0 THEN RETURN -1.
  GET(DiagFile, FilePos)
  IF ERRORCODE() THEN RETURN -1.
  DX:Status = 2
  PUT(DiagFile)
  IF ERRORCODE() THEN RETURN -2.
  RETURN 0

DSListByPatient PROCEDURE(LONG patientID, LONG bufPtr, LONG maxCount, LONG outCountPtr)
Count  LONG(0)
Offset LONG(0)
  CODE
  SET(DiagFile)
  LOOP
    NEXT(DiagFile)
    IF ERRORCODE() THEN BREAK.
    IF Count >= maxCount THEN BREAK.
    IF DX:PatientID = patientID
      DB:RecordID = DX:RecordID
      DB:PatientID = DX:PatientID
      DB:ICDCode = DX:ICDCode
      DB:Description = DX:Description
      DB:TStage = DX:TStage
      DB:NStage = DX:NStage
      DB:MStage = DX:MStage
      DB:OverallStage = DX:OverallStage
      DB:DiagDate = DX:DiagDate
      DB:Status = DX:Status
      DB:ApprovedBy = DX:ApprovedBy
      DB:ApprovedDate = DX:ApprovedDate
      Offset = Count * SIZE(DiagBuf)
      MemCopy(bufPtr + Offset, ADDRESS(DiagBuf), SIZE(DiagBuf))
      Count += 1
    END
  END
  MemCopy(outCountPtr, ADDRESS(Count), SIZE(Count))
  RETURN 0

! Records in the store, deleted ones included (they keep Status 2)
DSCountDiagnoses PROCEDURE()
  CODE
  RETURN CountRecords(DiagFile)

CountRecords PROCEDURE(*FILE F)
N LONG(0)
  CODE
  SET(F)
  LOOP
    NEXT(F)
    IF ERRORCODE() THEN BREAK.
    N += 1
  END
  RETURN N

! ICD-10 category of a code such as 'C50.9': the chapter letter's place in
! the alphabet times 100 plus the two-digit category (C50 -> 350).
! Leading blanks and lower case are accepted; -1 for a malformed code.
DSIcdCategory PROCEDURE(*CSTRING icdCode)
Txt     STRING(12)
Letter  STRING(1)
Digits  STRING(2)
  CODE
  Txt = UPPER(LEFT(icdCode))
  Letter = Txt[1 : 1]
  Digits = Txt[2 : 3]
  IF Letter < 'A' OR Letter > 'Z' THEN RETURN -1.
  IF NOT NUMERIC(Digits) THEN RETURN -1.
  RETURN (VAL(Letter) - VAL('A') + 1) * 100 + DEFORMAT(Digits, @n2)
