  MEMBER()

! =================================================================
! ModemLib.clw — Hayes modem state machine simulator
!
! Translated from Modem.DEF/Modem.MOD (Derek Lane, 1986, E300DB)
! Original Modula-2:
!   TYPE ResultCode = (Ok, Connect300, Ring, NoCarrier, ModemError,
!                      Connect1200, NoDialtone, Busy, NoAnswer,
!                      Connect2400, NoResponse);
!   PROCEDURE Call(Number: ARRAY OF CHAR; VAR Result: ResultCode);
!   PROCEDURE HangUp(VAR Result: ResultCode);
!   PROCEDURE ModemCommand(Command: ARRAY OF CHAR; VAR Result: ResultCode);
!
! Hayes numeric result codes:
!   0=Ok, 1=Connect300, 2=Ring, 3=NoCarrier, 4=ModemError,
!   5=Connect1200, 6=NoDialtone, 7=Busy, 8=NoAnswer,
!   10=Connect2400, 99=NoResponse
!
! This Clarion DLL simulates the modem state machine with
! predefined responses — no actual serial I/O.
! Variant casing demonstrates Clarion's case-insensitivity.
! =================================================================

! --- Module-level state variables ---
Connected    byte(0)       ! 0=idle, 1=connected
lastResult   LONG(0)       ! last result code
BaudRate     long(0)       ! current baud rate (0, 300, 1200, 2400)
NextResponse LONG(0)       ! pre-set response for next Call/Command
resultBuf    STRING(20)    ! buffer for ResultToText

MODEM_NAME   EQUATE('E250 MODEM')
MAX_RETRIES  EQUATE(9)
CRLF         EQUATE('<13,10>')         ! the modem frames its text responses with it
TOLL_RATE    EQUATE(0.37)              ! long-distance charge per minute, dollars

! 8250 UART modem status register bits
MSR:CTS      EQUATE(00010000b)         ! clear to send
MSR:DSR      EQUATE(00100000b)         ! data set ready
MSR:DCD      EQUATE(10000000b)         ! carrier detect

DialPrefix   STRING('ATDT')            ! Hayes tone-dial command
RedialResults LONG,DIM(MAX_RETRIES)    ! result code of each redial attempt

! Original Modula-2 (E250TERM.MOD): AutoDial retried a busy line until the
! operator's retry limit was reached.
RedialClass  CLASS,TYPE
Attempts       LONG
MaxTries       LONG
Init           PROCEDURE(LONG maxTries)
TryAgain       PROCEDURE,LONG
             END

  MAP
    MODULE('kernel32')
      memcopy(LONG dest, LONG src, LONG len),RAW,PASCAL,NAME('RtlMoveMemory')
    END
    ! Original Modula-2: no direct Init — hardware reset implied
    MLInit(),long,C,name('MLInit'),EXPORT
    ! Set what the next Call/Command will return (for testing)
    mlSetResponse(LONG resultCode),LONG,C,NAME('MLSetResponse'),EXPORT
    ! Original: PROCEDURE Call(Number: ARRAY OF CHAR; VAR Result: ResultCode);
    MlCall(LONG phonePtr, LONG phoneLen),long,c,NAME('MLCall'),EXPORT
    ! Original: PROCEDURE HangUp(VAR Result: ResultCode);
    MLHangUp(),LONG,C,NAME('MLHangUp'),export
    ! Original: PROCEDURE ModemCommand(Command: ARRAY OF CHAR; VAR Result: ResultCode);
    mlCommand(LONG cmdPtr, LONG cmdLen),LONG,C,name('MLCommand'),EXPORT
    MLGetState(),long,C,NAME('MLGetState'),EXPORT
    mlGetBaud(),LONG,c,NAME('MLGetBaud'),EXPORT
    MLGetLastResult(),LONG,C,NAME('MLGetLastResult'),export
    ! Convert numeric result code to Hayes text response
    MlResultToText(LONG resultCode, LONG bufPtr),LONG,C,NAME('MLResultToText'),EXPORT
    ! --- Line framing, transfer time and redial ---
    MLParity(LONG ch),LONG,C,NAME('MLParity'),EXPORT
    MLChecksum(*CSTRING frame),LONG,C,NAME('MLChecksum'),EXPORT
    MLIsDialCommand(*CSTRING cmd),LONG,C,NAME('MLIsDialCommand'),EXPORT
    MLTransferMs(LONG bytes),LONG,C,NAME('MLTransferMs'),EXPORT
    MLTransferMsAt(LONG bytes, LONG baud),LONG,C,NAME('MLTransferMsAt'),EXPORT
    MLDialWithRetry(LONG maxTries),LONG,C,NAME('MLDialWithRetry'),EXPORT
    MLGetRedialResult(LONG attempt),LONG,C,NAME('MLGetRedialResult'),EXPORT
    MLResponseBaud(*CSTRING response),LONG,C,NAME('MLResponseBaud'),EXPORT
    MLLineState(LONG msr),LONG,C,NAME('MLLineState'),EXPORT
    MLHeaderWord(*CSTRING header, LONG n),LONG,C,NAME('MLHeaderWord'),EXPORT
    MLCallCents(LONG seconds),LONG,C,NAME('MLCallCents'),EXPORT
    TransferMs(LONG bytes, <LONG baud>),LONG,PRIVATE
  END


! -----------------------------------------------------------------
! MLInit — reset modem state to idle
! Original Modula-2: hardware initialization via OUT to COM port
! -----------------------------------------------------------------
MLInit            PROCEDURE()
  CODE
  connected = 0
  LastResult = 0
  baudRate = 0
  nextResponse = 0
  RETURN 0


! -----------------------------------------------------------------
! MLSetResponse — pre-load the result code for next operation
! Valid codes: 0,1,2,3,4,5,6,7,8,10,99
! Returns 0 on success, -1 if invalid code
! -----------------------------------------------------------------
mlSetResponse     procedure(LONG resultCode)
  CODE
  ! Validate against known Hayes result codes
  CASE resultCode
  OF 0 OROF 1 OROF 2 OROF 3 OROF 4 OROF 5 OROF 6 OROF 7 OROF 8 OROF 10 OROF 99
    NextResponse = resultCode
    RETURN 0
  ELSE
    RETURN -1
  END


! -----------------------------------------------------------------
! MLCall — simulate dialing a phone number
! Original Modula-2: PROCEDURE Call(Number: ARRAY OF CHAR; VAR Result: ResultCode);
!   Sent "ATDT" + Number + CR to serial port, then parsed response
!   Connect300 -> baud 300, Connect1200 -> baud 1200,
!   Connect2400 -> baud 2400
! -----------------------------------------------------------------
MlCall            PROCEDURE(LONG phonePtr, LONG phoneLen)
result  LONG
  CODE
  result = nextResponse
  lastResult = result
  ! Set connection state based on result code
  CASE result
  OF 1    ! Connect300
    Connected = 1
    BaudRate = 300
  OF 5    ! Connect1200
    connected = 1
    baudrate = 1200
  OF 10   ! Connect2400
    Connected = 1
    baudRate = 2400
  ELSE
    ! NoCarrier, Busy, NoDialtone, etc. — not connected
    Connected = 0
    baudRate = 0
  END
  RETURN result


! -----------------------------------------------------------------
! MLHangUp — disconnect the modem
! Original Modula-2: PROCEDURE HangUp(VAR Result: ResultCode);
!   Sent "+++" pause then "ATH" CR to drop carrier
! -----------------------------------------------------------------
MLHangUp          PROCEDURE()
  CODE
  Connected = 0
  BaudRate = 0
  lastResult = 0    ! Ok
  RETURN 0


! -----------------------------------------------------------------
! MLCommand — simulate sending an AT command string
! Original Modula-2: PROCEDURE ModemCommand(Command: ARRAY OF CHAR; VAR Result: ResultCode);
!   Sent command + CR, parsed numeric response from modem
! Special: if command starts with "ATH", perform hangup
! -----------------------------------------------------------------
mlCommand         procedure(LONG cmdPtr, LONG cmdLen)
CmdBuf  STRING(64)
result  LONG
  CODE
  ! Copy command string from caller's buffer
  IF cmdLen > 64
    cmdLen = 64
  END
  IF cmdLen > 0
    memcopy(ADDRESS(CmdBuf), cmdPtr, cmdLen)
  END
  ! Check for ATH (hangup) command — case insensitive via UPPER
  IF cmdLen >= 3 AND UPPER(CmdBuf[1:3]) = 'ATH'
    Connected = 0
    baudRate = 0
    lastResult = 0
    RETURN 0
  END
  ! For all other commands, return the pre-set response
  result = NextResponse
  LastResult = result
  RETURN result


! -----------------------------------------------------------------
! MLGetState — return current connected state
! -----------------------------------------------------------------
MLGetState        procedure()
  CODE
  RETURN connected


! -----------------------------------------------------------------
! MLGetBaud — return current baud rate
! -----------------------------------------------------------------
mlGetBaud         PROCEDURE()
  CODE
  RETURN baudRate


! -----------------------------------------------------------------
! MLGetLastResult — return last result code
! -----------------------------------------------------------------
MLGetLastResult   PROCEDURE()
  CODE
  RETURN LastResult


! -----------------------------------------------------------------
! MLResultToText — convert numeric result code to Hayes text
! Original Modula-2 parsed these as numeric codes from the modem:
!   0="OK", 1="CONNECT 300", 2="RING", 3="NO CARRIER",
!   4="ERROR", 5="CONNECT 1200", 6="NO DIALTONE", 7="BUSY",
!   8="NO ANSWER", 10="CONNECT 2400", 99="NO RESPONSE"
! Copies result name into caller's buffer, returns string length.
! -----------------------------------------------------------------
MlResultToText    PROCEDURE(LONG resultCode, LONG bufPtr)
TextLen LONG(0)
  CODE
  resultBuf = ''
  CASE resultCode
  OF 0
    ResultBuf = 'OK'
    TextLen = 2
  OF 1
    resultBuf = 'CONNECT 300'
    TextLen = 11
  OF 2
    ResultBuf = 'RING'
    textLen = 4
  OF 3
    resultBuf = 'NO CARRIER'
    TextLen = 10
  OF 4
    ResultBuf = 'ERROR'
    TextLen = 5
  OF 5
    resultBuf = 'CONNECT 1200'
    textLen = 12
  OF 6
    ResultBuf = 'NO DIALTONE'
    TextLen = 11
  OF 7
    resultBuf = 'BUSY'
    textLen = 4
  OF 8
    ResultBuf = 'NO ANSWER'
    TextLen = 9
  OF 10
    resultBuf = 'CONNECT 2400'
    TextLen = 12
  OF 99
    ResultBuf = 'NO RESPONSE'
    textLen = 11
  ELSE
    resultBuf = 'UNKNOWN'
    TextLen = 7
  END
  IF bufPtr > 0
    memcopy(bufPtr, ADDRESS(resultBuf), TextLen)
  END
  RETURN TextLen


! -----------------------------------------------------------------
! MLParity — add an even parity bit (bit 7) to a 7-bit character
! The E250 link ran 7 data bits, even parity.
! -----------------------------------------------------------------
MLParity          PROCEDURE(LONG ch)
Bits    LONG(0)
c       LONG
  CODE
  c = BAND(ch, 07Fh)
  LOOP 7 TIMES
    Bits = BXOR(Bits, BAND(c, 1))
    c = BSHIFT(c, -1)
  END
  RETURN BOR(BAND(ch, 07Fh), BSHIFT(Bits, 7))


! -----------------------------------------------------------------
! MLChecksum — 16-bit rotate-and-xor checksum of a picture header,
! skipping blanks (the terminal padded headers with spaces)
! -----------------------------------------------------------------
MLChecksum        PROCEDURE(*CSTRING frame)
Sum     ULONG(0)
I       LONG
  CODE
  LOOP I = 1 TO LEN(frame)
    IF SUB(frame, I, 1) = ' ' THEN CYCLE.
    Sum = BXOR(BSHIFT(Sum, 1), VAL(SUB(frame, I, 1)))
    Sum = BAND(Sum, 0FFFFh)
  END
  RETURN Sum


! -----------------------------------------------------------------
! MLIsDialCommand — 1 if the command is a tone-dial (ATDT...) command
! -----------------------------------------------------------------
MLIsDialCommand   PROCEDURE(*CSTRING cmd)
Txt     STRING(64)
  CODE
  Txt = UPPER(LEFT(cmd))
  RETURN CHOOSE(Txt[1 : 4] = DialPrefix, 1, 0)


! -----------------------------------------------------------------
! Transfer time in milliseconds for a number of bytes, 10 bits a byte
! (start, 7 data, parity, stop). With baud omitted, the connected rate.
! -----------------------------------------------------------------
TransferMs        PROCEDURE(LONG bytes, <LONG baud>)
Rate    LONG
Ms      REAL
  CODE
  IF OMITTED(baud)
    Rate = BaudRate
  ELSE
    Rate = baud
  END
  IF Rate <= 0 OR bytes < 0 THEN RETURN -1.
  Ms = bytes
  Ms *= 10000
  Ms /= Rate
  RETURN INT(Ms)

MLTransferMs      PROCEDURE(LONG bytes)
  CODE
  RETURN TransferMs(bytes)

MLTransferMsAt    PROCEDURE(LONG bytes, LONG baud)
  CODE
  RETURN TransferMs(bytes, baud)


! -----------------------------------------------------------------
! MLDialWithRetry — dial, redialing on BUSY or NO CARRIER
! Returns the number of attempts when connected (or the line gave
! another final answer), or minus the attempts when it gave up.
! -----------------------------------------------------------------
RedialClass.Init  PROCEDURE(LONG maxTries)
  CODE
  SELF.Attempts = 0
  SELF.MaxTries = maxTries

RedialClass.TryAgain PROCEDURE
  CODE
  IF SELF.Attempts >= SELF.MaxTries THEN RETURN 0.
  SELF.Attempts += 1
  RETURN 1

MLDialWithRetry   PROCEDURE(LONG maxTries)
Dialer  &RedialClass
Tries   LONG
  CODE
  IF maxTries < 1 THEN RETURN 0.
  IF maxTries > MAX_RETRIES THEN maxTries = MAX_RETRIES.
  LOOP I# = 1 TO MAX_RETRIES
    RedialResults[I#] = 0
  END
  Dialer &= NEW(RedialClass)
  Dialer.Init(maxTries)
  LOOP WHILE Dialer.TryAgain()
    lastResult = MlCall(0, 0)
    RedialResults[Dialer.Attempts] = lastResult
    IF NOT (lastResult = 3 OR lastResult = 7) THEN BREAK.
  END
  Tries = Dialer.Attempts
  ASSERT(Tries <= maxTries, MODEM_NAME & ': redial passed its limit')
  DISPOSE(Dialer)
  IF lastResult = 3 OR lastResult = 7 THEN RETURN -Tries.
  RETURN Tries

MLGetRedialResult PROCEDURE(LONG attempt)
  CODE
  IF attempt < 1 OR attempt > MAX_RETRIES THEN RETURN -1.
  RETURN RedialResults[attempt]


! -----------------------------------------------------------------
! MLResponseBaud — line rate in a Hayes text response
! The modem sends CR LF, the text, CR LF. A bare CONNECT is 300 baud;
! 0 for a response that is not a connection.
! -----------------------------------------------------------------
MLResponseBaud    PROCEDURE(*CSTRING response)
First   LONG
Stop    LONG
  CODE
  IF STRPOS(response, 'connect', Match:Simple + Match:NoCase) = 0 THEN RETURN 0.
  First = STRPOS(response, '[0-9]+')
  IF First = 0 THEN RETURN 300.
  Stop = INSTRING(CRLF, response, 1, First)
  IF Stop = 0 THEN Stop = LEN(response) + 1.
  RETURN DEFORMAT(SUB(response, First, Stop - First), @n5)


! -----------------------------------------------------------------
! MLLineState — read the modem status register
! Returns 0 = modem not ready, 1 = ready, 2 = ready with carrier
! -----------------------------------------------------------------
MLLineState       PROCEDURE(LONG msr)
Ready   LONG
  CODE
  Ready = BOR(MSR:CTS, MSR:DSR)
  IF BAND(msr, Ready) <> Ready THEN RETURN 0.
  RETURN CHOOSE(BAND(msr, MSR:DCD) <> 0, 2, 1)


! -----------------------------------------------------------------
! MLHeaderWord — n-th 16-bit word of a picture header, low byte first
! (the terminal's 8086 read the header as an array of words). The
! header is padded with blanks to 16 bytes; -1 for a bad word number.
! -----------------------------------------------------------------
MLHeaderWord      PROCEDURE(*CSTRING header, LONG n)
Buf     STRING(16)
Words   SHORT,DIM(8),OVER(Buf)
  CODE
  IF NOT INRANGE(n, 1, MAXIMUM(Words, 1)) THEN RETURN -1.
  Buf = header
  RETURN Words[n]


! -----------------------------------------------------------------
! MLCallCents — long-distance charge for a call, to the nearest cent
! -----------------------------------------------------------------
MLCallCents       PROCEDURE(LONG seconds)
Cost    DECIMAL(7,2)
  CODE
  IF seconds <= 0 THEN RETURN 0.
  Cost = seconds * TOLL_RATE / 60
  RETURN Cost * 100
