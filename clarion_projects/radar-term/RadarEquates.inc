! =============================================================================
! RadarEquates.inc — shared radar terminal constants
!
! Original Pascal (RADAR.PAS):
!   type TiltType = 0..11;
!        RangeType = 0..4;
!        GainType = 1..17;
!        ModeType = (Modem, Interactive, WaitPic, RxPic, RxGraph);
! =============================================================================

RADAR_SITE      EQUATE('E250')
MAX_TILT        EQUATE(11)
MAX_RANGE_CODE  EQUATE(4)
MIN_GAIN        EQUATE(1)
MAX_GAIN        EQUATE(17)
BASE_RANGE_KM   EQUATE(25)          ! range code 0; each code doubles it
DEG2RAD         EQUATE(1.7453293E-2)
RADAR_TRACE     EQUATE(0)           ! 1 compiles the mode-change counter

  ITEMIZE(0),PRE(MODE)
Modem        EQUATE
Interactive  EQUATE
WaitPic      EQUATE
RxPic        EQUATE
RxGraph      EQUATE
  END
