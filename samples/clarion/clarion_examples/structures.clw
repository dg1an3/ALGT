!============================================================
! structures.clw - Structure and Array Declarations
! Demonstrates: QUEUE/GROUP types, labels typed by a QUEUE type,
!   QUEUE(Type), LIKE fields, :=:, keyed ADD, multi-dimension DIM,
!   MAXIMUM, SIZE, DECIMAL places, array fields in a QUEUE,
!   GROUP,DIM,OVER a STRING, type EQUATEs, FILE field NAME()
! Demo() returns its results joined with '|'.
!============================================================

  PROGRAM

  MAP
    Demo(),STRING
  END

SLOTS         EQUATE(4)
COUNTER       EQUATE(ULONG)               ! a type EQUATE: COUNTER is a ULONG

Item:Type     QUEUE,TYPE                  ! a type; its name may contain colons
Code            STRING(4)
Qty             LONG
              END

Part:Type     GROUP,TYPE
Width           SHORT
Height          SHORT
              END

Plan          FILE,DRIVER('MEMORY'),PRE(PLN)
Record          RECORD
ID                LONG,NAME('PlanID')     ! NAME: the column a SQL driver uses
Bin               STRING(24)
Slot              GROUP,DIM(SLOTS),OVER(Bin)  ! 4 elements in the bytes of Bin
Amt                 PDECIMAL(7,2)
Kind                SHORT
                  END
Start_DtTm        GROUP
Start_Date          DATE
Start_Time          TIME
                  END
                END
              END


  CODE
    MESSAGE(Demo())

Demo PROCEDURE()
Items       Item:Type                     ! a QUEUE declared by its type
Copy        QUEUE(Item:Type)              ! the type's fields, then more
Note          STRING(8)
            END
Sched       QUEUE,PRE(M:Sch)              ! a prefix with a colon
Day           LONG
When          LIKE(PLN:Start_DtTm)        ! a FILE record GROUP: its DATE and TIME
Size          GROUP(Part:Type).           ! the fields of a GROUP type
Marks         BYTE,DIM(SLOTS)             ! an array field, DIM of an EQUATE
            END
Grid        LONG,DIM(3,4)                 ! two dimensions, stored row-major
Price       DECIMAL(7,2)
Snap        LIKE(PLN:Record),PRE(SNP)     ! a copy of the record, overlays included
Hits        COUNTER
Out         STRING(200)
  CODE
  ! A QUEUE typed by Item:Type, copied by field name into a wider QUEUE
  Items.Code = 'A1'
  Items.Qty  = 3
  ADD(Items)
  Copy :=: Items
  Copy.Note = 'copied'
  ADD(Copy)
  Out = RECORDS(Items) & ',' & CLIP(Copy.Code) & ',' & Copy.Qty

  ! ADD(Queue, Key) keeps the queue in key order
  M:Sch:Day = 30
  ADD(Sched, M:Sch:Day)
  M:Sch:Day = 10
  M:Sch:When.Start_Date = DATE(1, 20, 2009)
  M:Sch:Size.Width = 5
  M:Sch:Marks[SLOTS] = 9
  ADD(Sched, M:Sch:Day)
  GET(Sched, 1)
  Out = CLIP(Out) & '|' & M:Sch:Day & ',' & YEAR(M:Sch:When.Start_Date) & ',' & M:Sch:Size.Width & ',' & M:Sch:Marks[4]

  ! DIM(3,4): Grid[2,3] is element (2-1)*4+3; MAXIMUM and SIZE are constants
  Grid[2, 3] = 7
  Out = CLIP(Out) & '|' & Grid[2, 3] & ',' & MAXIMUM(Grid, 2) & ',' & SIZE(Grid)

  ! DECIMAL(7,2) rounds to 2 places; / divides in decimal
  Price = 10 / 3
  Out = CLIP(Out) & '|' & Price

  ! The DIM'd GROUP lives in the bytes of PLN:Bin, so a record copy carries it
  PLN:Slot[2].Amt  = 180.5
  PLN:Slot[2].Kind = 2
  Snap = PLN:Record
  Out = CLIP(Out) & '|' & SNP:Slot[2].Amt & ',' & SNP:Slot[2].Kind & ',' & SIZE(PLN:Slot[1])

  Hits = 7
  Out = CLIP(Out) & '|' & Hits & ',' & SIZE(Hits)
  RETURN(CLIP(Out))
