  MEMBER()

! ============================================================================
! RtModelLib - RT Treatment Planning Model Library for Clarion
! Port of dH/RT_MODEL (Plan, Series, Beam, Structure, Histogram)
!
! Self-contained model: density, beams, dose, structures, DVH histogram.
! Uses flat arrays with computed indexing.
! ============================================================================

MAX_BEAMS       EQUATE(100)
MAX_STRUCTURES  EQUATE(8)
MAX_HIST_BINS   EQUATE(256)
MAX_VOX         EQUATE(4096)    ! Supports up to 64x64x1 grids
RT_MODEL_NAME   EQUATE('RT_MODEL')
RT_PI           EQUATE(3.14159265358979)
RTMODEL_TRACE   EQUATE(0)       ! 1 compiles the DoseStat call counter

! --- Structure types (dH/RT_MODEL CStructure::m_nType) ---
  ITEMIZE(1),PRE(STYPE)
Target    EQUATE
OAR       EQUATE
Avoid     EQUATE
External  EQUATE
  END

! --- Plan review findings, one bit each (PlanReviewFlags) ---
REVIEW:NoBeams   EQUATE(00000001b)
REVIEW:NoDose    EQUATE(00000010b)
REVIEW:NoTarget  EQUATE(00000100b)
REVIEW:Overlap   EQUATE(00001000b)

! --- Plan state ---
PlActive      LONG(0)
PlGridW       LONG(0)
PlGridH       LONG(0)
PlGridD       LONG(1)
PlNumBeams    LONG(0)
PlNumStructs  LONG(0)

! --- Density volume ---
DensVoxels    REAL,DIM(MAX_VOX)

! --- Total dose volume ---
DoseVoxels    REAL,DIM(MAX_VOX)

! --- Beam metadata (flat arrays) ---
BmInUse       LONG,DIM(MAX_BEAMS)
BmWeight      REAL,DIM(MAX_BEAMS)
BmGantry      REAL,DIM(MAX_BEAMS)
BmCollim      REAL,DIM(MAX_BEAMS)
BmCouch       REAL,DIM(MAX_BEAMS)
BmDoseValid   LONG,DIM(MAX_BEAMS)

! --- Beam dose volumes (flat: (beamIdx-1)*MAX_VOX + voxelIdx) ---
! Note: 100 * 65536 = 6.5M REALs = ~52MB - large but feasible
BeamDoseVox   REAL,DIM(MAX_BEAMS * MAX_VOX)

! --- Structure metadata ---
StInUse       LONG,DIM(MAX_STRUCTURES)
StType        LONG,DIM(MAX_STRUCTURES)
StVisible     LONG,DIM(MAX_STRUCTURES)
StColorR      LONG,DIM(MAX_STRUCTURES)
StColorG      LONG,DIM(MAX_STRUCTURES)
StColorB      LONG,DIM(MAX_STRUCTURES)

! --- Structure region masks (flat: (structIdx-1)*MAX_VOX + voxelIdx) ---
RegionVox     REAL,DIM(MAX_STRUCTURES * MAX_VOX)

! --- Histogram state ---
HistBins      REAL,DIM(MAX_HIST_BINS)
HistCumBins   REAL,DIM(MAX_HIST_BINS)
HistBinCount  LONG(MAX_HIST_BINS)

! --- Beam delivery order: by gantry angle, heaviest beam first at a tie ---
BeamOrderQ    QUEUE,PRE(BOQ)
Gantry          REAL
Weight          REAL
BeamIdx         LONG
              END

! --- Voxels shared by each pair of structures ---
StOverlap     LONG,DIM(MAX_STRUCTURES, MAX_STRUCTURES)

! --- Dose constraints, kept in priority order ---
ConstraintType QUEUE,TYPE
Priority        LONG
StructIdx       LONG
RxDose          REAL
              END

ConstraintQ   QUEUE(ConstraintType),PRE(CQ)
              END

DoseStatCalls LONG(0)

! --- Running dose statistics over a set of voxels ---
DoseStatsClass  CLASS,TYPE
Samples           ULONG
Total             REAL
Highest           REAL
Lowest            REAL
Reset             PROCEDURE
AddSample         PROCEDURE(REAL dose)
Mean              PROCEDURE,REAL
                END

  MAP
    PlanInit(LONG gridW, LONG gridH, LONG gridD),LONG,C,NAME('PlanInit'),EXPORT
    PlanClose(),LONG,C,NAME('PlanClose'),EXPORT
    PlanGetGridW(),LONG,C,NAME('PlanGetGridW'),EXPORT
    PlanGetGridH(),LONG,C,NAME('PlanGetGridH'),EXPORT
    PlanGetGridD(),LONG,C,NAME('PlanGetGridD'),EXPORT
    PlanSetDensity(LONG x, LONG y, LONG z, REAL val),LONG,C,NAME('PlanSetDensity'),EXPORT
    PlanGetDensity(LONG x, LONG y, LONG z),REAL,C,NAME('PlanGetDensity'),EXPORT
    PlanAddBeam(REAL weight, REAL gantry, REAL collim, REAL couch),LONG,C,NAME('PlanAddBeam'),EXPORT
    PlanGetBeamCount(),LONG,C,NAME('PlanGetBeamCount'),EXPORT
    PlanGetBeamWeight(LONG beamIdx),REAL,C,NAME('PlanGetBeamWeight'),EXPORT
    PlanSetBeamWeight(LONG beamIdx, REAL weight),LONG,C,NAME('PlanSetBeamWeight'),EXPORT
    PlanSetBeamDose(LONG beamIdx, LONG x, LONG y, LONG z, REAL val),LONG,C,NAME('PlanSetBeamDose'),EXPORT
    PlanGetBeamDose(LONG beamIdx, LONG x, LONG y, LONG z),REAL,C,NAME('PlanGetBeamDose'),EXPORT
    PlanAccumulateDose(),LONG,C,NAME('PlanAccumulateDose'),EXPORT
    PlanGetDose(LONG x, LONG y, LONG z),REAL,C,NAME('PlanGetDose'),EXPORT
    PlanGetMaxDose(),REAL,C,NAME('PlanGetMaxDose'),EXPORT
    PlanNormalizeDose(),LONG,C,NAME('PlanNormalizeDose'),EXPORT
    PlanAddStructure(LONG sType, LONG r, LONG g, LONG b),LONG,C,NAME('PlanAddStructure'),EXPORT
    PlanGetStructureCount(),LONG,C,NAME('PlanGetStructureCount'),EXPORT
    PlanSetRegionVoxel(LONG sIdx, LONG x, LONG y, LONG z, REAL val),LONG,C,NAME('PlanSetRegionVoxel'),EXPORT
    PlanGetRegionVoxel(LONG sIdx, LONG x, LONG y, LONG z),REAL,C,NAME('PlanGetRegionVoxel'),EXPORT
    HistCompute(LONG sIdx),LONG,C,NAME('HistCompute'),EXPORT
    HistGetBinCount(),LONG,C,NAME('HistGetBinCount'),EXPORT
    HistGetBinValue(LONG binIdx),REAL,C,NAME('HistGetBinValue'),EXPORT
    HistGetCumBinValue(LONG binIdx),REAL,C,NAME('HistGetCumBinValue'),EXPORT
    ! --- Plan review ---
    PlanAddArc(LONG nBeams, LONG startGantry, LONG stepDeg, REAL weight),LONG,C,NAME('PlanAddArc'),EXPORT
    PlanSortBeams(),LONG,C,NAME('PlanSortBeams'),EXPORT
    PlanGetSortedBeam(LONG pos),LONG,C,NAME('PlanGetSortedBeam'),EXPORT
    PlanBeamDirection(LONG beamIdx, LONG axis),REAL,C,NAME('PlanBeamDirection'),EXPORT
    PlanEffectiveMu(REAL depth1, REAL dose1, REAL depth2, REAL dose2),REAL,C,NAME('PlanEffectiveMu'),EXPORT
    PlanGetMeanDose(),REAL,C,NAME('PlanGetMeanDose'),EXPORT
    PlanGetStructDoseStat(LONG sIdx, LONG statKind),REAL,C,NAME('PlanGetStructDoseStat'),EXPORT
    PlanCheckStructure(LONG sIdx, REAL rxDose),LONG,C,NAME('PlanCheckStructure'),EXPORT
    PlanComputeOverlap(),LONG,C,NAME('PlanComputeOverlap'),EXPORT
    PlanGetOverlap(LONG sIdx1, LONG sIdx2),LONG,C,NAME('PlanGetOverlap'),EXPORT
    PlanReviewFlags(),LONG,C,NAME('PlanReviewFlags'),EXPORT
    PlanAddConstraint(LONG priority, LONG sIdx, REAL rxDose),LONG,C,NAME('PlanAddConstraint'),EXPORT
    PlanFirstFailure(),LONG,C,NAME('PlanFirstFailure'),EXPORT
    PlanFractionDose(REAL totalDose, LONG fractions),REAL,C,NAME('PlanFractionDose'),EXPORT
    DoseStat(LONG statKind, <LONG sIdx>),REAL,PRIVATE
    FirstFailure(*ConstraintType Q),LONG,PRIVATE
  END

! --- Helper: linear voxel index (1-based) ---

! ============================================================================
! Plan Implementation
! ============================================================================

PlanInit PROCEDURE(LONG gridW, LONG gridH, LONG gridD)
Total LONG
I     LONG
  CODE
  Total = gridW * gridH * gridD
  IF Total < 1 OR Total > MAX_VOX THEN RETURN -1.
  PlActive = 1
  PlGridW = gridW
  PlGridH = gridH
  PlGridD = gridD
  PlNumBeams = 0
  PlNumStructs = 0
  FREE(ConstraintQ)
  LOOP I = 1 TO Total
    DensVoxels[I] = 0
    DoseVoxels[I] = 0
  END
  LOOP I = 1 TO MAX_BEAMS
    BmInUse[I] = 0
  END
  LOOP I = 1 TO MAX_STRUCTURES
    StInUse[I] = 0
  END
  RETURN 0

PlanClose PROCEDURE()
  CODE
  PlActive = 0
  RETURN 0

PlanGetGridW PROCEDURE()
  CODE
  RETURN PlGridW

PlanGetGridH PROCEDURE()
  CODE
  RETURN PlGridH

PlanGetGridD PROCEDURE()
  CODE
  RETURN PlGridD

! --- Density ---

PlanSetDensity PROCEDURE(LONG x, LONG y, LONG z, REAL val)
Idx LONG
  CODE
  IF PlActive = 0 THEN RETURN -1.
  IF x < 0 OR x >= PlGridW THEN RETURN -2.
  IF y < 0 OR y >= PlGridH THEN RETURN -2.
  IF z < 0 OR z >= PlGridD THEN RETURN -2.
  Idx = z * (PlGridW * PlGridH) + y * PlGridW + x + 1
  DensVoxels[Idx] = val
  RETURN 0

PlanGetDensity PROCEDURE(LONG x, LONG y, LONG z)
Idx LONG
  CODE
  IF PlActive = 0 THEN RETURN 0.
  IF x < 0 OR x >= PlGridW THEN RETURN 0.
  IF y < 0 OR y >= PlGridH THEN RETURN 0.
  IF z < 0 OR z >= PlGridD THEN RETURN 0.
  Idx = z * (PlGridW * PlGridH) + y * PlGridW + x + 1
  RETURN DensVoxels[Idx]

! --- Beams ---

PlanAddBeam PROCEDURE(REAL weight, REAL gantry, REAL collim, REAL couch)
I     LONG
Total LONG
Base  LONG
  CODE
  IF PlActive = 0 THEN RETURN -1.
  IF PlNumBeams >= MAX_BEAMS THEN RETURN -2.
  PlNumBeams += 1
  I = PlNumBeams
  BmInUse[I] = 1
  BmWeight[I] = weight
  BmGantry[I] = gantry
  BmCollim[I] = collim
  BmCouch[I] = couch
  BmDoseValid[I] = 0
  Total = PlGridW * PlGridH * PlGridD
  Base = (I - 1) * MAX_VOX
  LOOP J# = 1 TO Total
    BeamDoseVox[Base + J#] = 0
  END
  RETURN I

PlanGetBeamCount PROCEDURE()
  CODE
  RETURN PlNumBeams

PlanGetBeamWeight PROCEDURE(LONG beamIdx)
  CODE
  IF beamIdx < 1 OR beamIdx > PlNumBeams THEN RETURN 0.
  RETURN BmWeight[beamIdx]

PlanSetBeamWeight PROCEDURE(LONG beamIdx, REAL weight)
  CODE
  IF beamIdx < 1 OR beamIdx > PlNumBeams THEN RETURN -1.
  BmWeight[beamIdx] = weight
  RETURN 0

PlanSetBeamDose PROCEDURE(LONG beamIdx, LONG x, LONG y, LONG z, REAL val)
Idx LONG
  CODE
  IF beamIdx < 1 OR beamIdx > PlNumBeams THEN RETURN -1.
  IF x < 0 OR x >= PlGridW THEN RETURN -2.
  IF y < 0 OR y >= PlGridH THEN RETURN -2.
  IF z < 0 OR z >= PlGridD THEN RETURN -2.
  Idx = (beamIdx - 1) * MAX_VOX + z * (PlGridW * PlGridH) + y * PlGridW + x + 1
  BeamDoseVox[Idx] = val
  BmDoseValid[beamIdx] = 1
  RETURN 0

PlanGetBeamDose PROCEDURE(LONG beamIdx, LONG x, LONG y, LONG z)
Idx LONG
  CODE
  IF beamIdx < 1 OR beamIdx > PlNumBeams THEN RETURN 0.
  IF x < 0 OR x >= PlGridW THEN RETURN 0.
  IF y < 0 OR y >= PlGridH THEN RETURN 0.
  IF z < 0 OR z >= PlGridD THEN RETURN 0.
  Idx = (beamIdx - 1) * MAX_VOX + z * (PlGridW * PlGridH) + y * PlGridW + x + 1
  RETURN BeamDoseVox[Idx]

! --- Dose accumulation ---

PlanAccumulateDose PROCEDURE()
I     LONG
J     LONG
Total LONG
Base  LONG
  CODE
  IF PlActive = 0 THEN RETURN -1.
  Total = PlGridW * PlGridH * PlGridD
  LOOP J = 1 TO Total
    DoseVoxels[J] = 0
  END
  LOOP I = 1 TO PlNumBeams
    IF BmInUse[I] = 1 AND BmDoseValid[I] = 1
      Base = (I - 1) * MAX_VOX
      LOOP J = 1 TO Total
        DoseVoxels[J] += BmWeight[I] * BeamDoseVox[Base + J]
      END
    END
  END
  RETURN 0

PlanGetDose PROCEDURE(LONG x, LONG y, LONG z)
Idx LONG
  CODE
  IF PlActive = 0 THEN RETURN 0.
  IF x < 0 OR x >= PlGridW THEN RETURN 0.
  IF y < 0 OR y >= PlGridH THEN RETURN 0.
  IF z < 0 OR z >= PlGridD THEN RETURN 0.
  Idx = z * (PlGridW * PlGridH) + y * PlGridW + x + 1
  RETURN DoseVoxels[Idx]

PlanGetMaxDose PROCEDURE()
MaxVal REAL(0)
I      LONG
Total  LONG
  CODE
  IF PlActive = 0 THEN RETURN 0.
  Total = PlGridW * PlGridH * PlGridD
  MaxVal = DoseVoxels[1]
  LOOP I = 2 TO Total
    IF DoseVoxels[I] > MaxVal
      MaxVal = DoseVoxels[I]
    END
  END
  RETURN MaxVal

PlanNormalizeDose PROCEDURE()
MaxVal REAL
I      LONG
Total  LONG
  CODE
  IF PlActive = 0 THEN RETURN -1.
  MaxVal = PlanGetMaxDose()
  IF MaxVal = 0 THEN RETURN -2.
  Total = PlGridW * PlGridH * PlGridD
  LOOP I = 1 TO Total
    DoseVoxels[I] /= MaxVal
  END
  RETURN 0

! --- Structures ---

PlanAddStructure PROCEDURE(LONG sType, LONG r, LONG g, LONG b)
I     LONG
Total LONG
Base  LONG
  CODE
  IF PlActive = 0 THEN RETURN -1.
  IF PlNumStructs >= MAX_STRUCTURES THEN RETURN -2.
  PlNumStructs += 1
  I = PlNumStructs
  StInUse[I] = 1
  StType[I] = sType
  StVisible[I] = 1
  StColorR[I] = r
  StColorG[I] = g
  StColorB[I] = b
  Total = PlGridW * PlGridH * PlGridD
  Base = (I - 1) * MAX_VOX
  LOOP J# = 1 TO Total
    RegionVox[Base + J#] = 0
  END
  RETURN I

PlanGetStructureCount PROCEDURE()
  CODE
  RETURN PlNumStructs

PlanSetRegionVoxel PROCEDURE(LONG sIdx, LONG x, LONG y, LONG z, REAL val)
Idx LONG
  CODE
  IF sIdx < 1 OR sIdx > PlNumStructs THEN RETURN -1.
  IF x < 0 OR x >= PlGridW THEN RETURN -2.
  IF y < 0 OR y >= PlGridH THEN RETURN -2.
  IF z < 0 OR z >= PlGridD THEN RETURN -2.
  Idx = (sIdx - 1) * MAX_VOX + z * (PlGridW * PlGridH) + y * PlGridW + x + 1
  RegionVox[Idx] = val
  RETURN 0

PlanGetRegionVoxel PROCEDURE(LONG sIdx, LONG x, LONG y, LONG z)
Idx LONG
  CODE
  IF sIdx < 1 OR sIdx > PlNumStructs THEN RETURN 0.
  IF x < 0 OR x >= PlGridW THEN RETURN 0.
  IF y < 0 OR y >= PlGridH THEN RETURN 0.
  IF z < 0 OR z >= PlGridD THEN RETURN 0.
  Idx = (sIdx - 1) * MAX_VOX + z * (PlGridW * PlGridH) + y * PlGridW + x + 1
  RETURN RegionVox[Idx]

! --- Histogram (DVH) ---

HistCompute PROCEDURE(LONG sIdx)
I         LONG
Total     LONG
Base      LONG
BinIdx    LONG
MaxDose   REAL
RegCount  REAL(0)
BinWidth  REAL
  CODE
  IF PlActive = 0 THEN RETURN -1.
  IF sIdx < 1 OR sIdx > PlNumStructs THEN RETURN -2.
  Total = PlGridW * PlGridH * PlGridD
  MaxDose = PlanGetMaxDose()
  IF MaxDose = 0 THEN MaxDose = 1.
  BinWidth = MaxDose / MAX_HIST_BINS
  IF BinWidth = 0 THEN BinWidth = 1.
  LOOP I = 1 TO MAX_HIST_BINS
    HistBins[I] = 0
    HistCumBins[I] = 0
  END
  Base = (sIdx - 1) * MAX_VOX
  LOOP I = 1 TO Total
    IF RegionVox[Base + I] > 0
      RegCount += 1
      BinIdx = INT(DoseVoxels[I] / BinWidth) + 1
      IF BinIdx > MAX_HIST_BINS THEN BinIdx = MAX_HIST_BINS.
      IF BinIdx < 1 THEN BinIdx = 1.
      HistBins[BinIdx] += 1
    END
  END
  IF RegCount > 0
    LOOP I = 1 TO MAX_HIST_BINS
      HistBins[I] /= RegCount
    END
  END
  HistCumBins[MAX_HIST_BINS] = HistBins[MAX_HIST_BINS]
  LOOP I = MAX_HIST_BINS - 1 TO 1 BY -1
    HistCumBins[I] = HistCumBins[I + 1] + HistBins[I]
  END
  RETURN 0

HistGetBinCount PROCEDURE()
  CODE
  RETURN HistBinCount

HistGetBinValue PROCEDURE(LONG binIdx)
  CODE
  IF binIdx < 1 OR binIdx > MAX_HIST_BINS THEN RETURN 0.
  RETURN HistBins[binIdx]

HistGetCumBinValue PROCEDURE(LONG binIdx)
  CODE
  IF binIdx < 1 OR binIdx > MAX_HIST_BINS THEN RETURN 0.
  RETURN HistCumBins[binIdx]

! ============================================================================
! Plan review
! Port of the dH/RT_MODEL plan checks: arc beams, delivery order, beam
! direction, dose statistics and per-structure constraint checks.
! ============================================================================

! --- Arc: nBeams beams from startGantry, stepDeg apart, wrapping at 360 ---
! Returns the index of the first beam added.

PlanAddArc PROCEDURE(LONG nBeams, LONG startGantry, LONG stepDeg, REAL weight)
G     LONG
First LONG(0)
  CODE
  IF PlActive = 0 THEN RETURN -1.
  IF nBeams < 1 OR startGantry < 0 OR stepDeg < 0 THEN RETURN -3.
  IF PlNumBeams + nBeams > MAX_BEAMS THEN RETURN -2.
  G = startGantry % 360
  LOOP nBeams TIMES
    B# = PlanAddBeam(weight, G, 0, 0)
    IF First = 0 THEN First = B#.
    G = (G + stepDeg) % 360
  END
  RETURN First

! --- Delivery order: ascending gantry angle, then descending weight ---

PlanSortBeams PROCEDURE()
I LONG
  CODE
  FREE(BeamOrderQ)
  LOOP I = 1 TO PlNumBeams
    IF BmInUse[I] = 0 THEN CYCLE.
    BOQ:Gantry = BmGantry[I]
    BOQ:Weight = BmWeight[I]
    BOQ:BeamIdx = I
    ADD(BeamOrderQ)
  END
  SORT(BeamOrderQ, +BOQ:Gantry, -BOQ:Weight)
  ASSERT(RECORDS(BeamOrderQ) <= PlNumBeams, RT_MODEL_NAME & ': beam order has extra beams')
  RETURN RECORDS(BeamOrderQ)

PlanGetSortedBeam PROCEDURE(LONG pos)
  CODE
  IF pos < 1 OR pos > RECORDS(BeamOrderQ) THEN RETURN 0.
  GET(BeamOrderQ, pos)
  IF ERRORCODE() THEN RETURN 0.
  RETURN BOQ:BeamIdx

! --- Beam direction in the transverse plane: axis 1 = x (SIN), 2 = y (COS) ---

PlanBeamDirection PROCEDURE(LONG beamIdx, LONG axis)
Rad REAL
  CODE
  IF beamIdx < 1 OR beamIdx > PlNumBeams THEN RETURN 0.
  IF axis < 1 OR axis > 2 THEN RETURN 0.
  Rad = BmGantry[beamIdx] * RT_PI / 180
  RETURN CHOOSE(axis = 1, SIN(Rad), COS(Rad))

! --- Effective attenuation coefficient from two depth doses ---
! dose2 = dose1 * e^(-mu * (depth2 - depth1))

PlanEffectiveMu PROCEDURE(REAL depth1, REAL dose1, REAL depth2, REAL dose2)
  CODE
  IF dose1 <= 0 OR dose2 <= 0 OR depth2 = depth1 THEN RETURN 0.
  RETURN LOGE(dose1 / dose2) / (depth2 - depth1)

! --- Dose statistics ---

DoseStatsClass.Reset PROCEDURE
  CODE
  SELF.Samples = 0
  SELF.Total = 0
  SELF.Highest = 0
  SELF.Lowest = 0

DoseStatsClass.AddSample PROCEDURE(REAL dose)
  CODE
  IF SELF.Samples = 0 OR dose > SELF.Highest THEN SELF.Highest = dose.
  IF SELF.Samples = 0 OR dose < SELF.Lowest THEN SELF.Lowest = dose.
  SELF.Samples += 1
  SELF.Total += dose

DoseStatsClass.Mean PROCEDURE
  CODE
  IF SELF.Samples = 0 THEN RETURN 0.
  RETURN SELF.Total / SELF.Samples

! statKind: 1 = mean, 2 = minimum, 3 = maximum, else the voxel count.
! With sIdx omitted the statistic covers the whole grid.

DoseStat PROCEDURE(LONG statKind, <LONG sIdx>)
Stats  &DoseStatsClass
Result REAL
I      LONG
NVox   LONG
  CODE
  COMPILE('!end-trace', RTMODEL_TRACE = 1)
  DoseStatCalls += 1
  !end-trace
  IF PlActive = 0 THEN RETURN 0.
  IF ~OMITTED(sIdx)
    IF sIdx < 1 OR sIdx > PlNumStructs THEN RETURN 0.
  END
  Stats &= NEW(DoseStatsClass)
  Stats.Reset()
  NVox = PlGridW * PlGridH * PlGridD
  LOOP I = 1 TO NVox
    IF OMITTED(sIdx)
      Stats.AddSample(DoseVoxels[I])
    ELSIF RegionVox[(sIdx - 1) * MAX_VOX + I] > 0
      Stats.AddSample(DoseVoxels[I])
    END
  END
  CASE statKind
  OF 1
    Result = Stats.Mean()
  OF 2
    Result = Stats.Lowest
  OF 3
    Result = Stats.Highest
  ELSE
    Result = Stats.Samples
  END
  DISPOSE(Stats)
  RETURN Result

PlanGetMeanDose PROCEDURE()
  CODE
  RETURN DoseStat(1)

PlanGetStructDoseStat PROCEDURE(LONG sIdx, LONG statKind)
  CODE
  RETURN DoseStat(statKind, sIdx)

! --- Constraint check for one structure against the prescription ---
! Target: 0 if >= 95% of its voxels get >= 95% of rxDose, 1 if 90-94%, else 2.
! OAR / Avoid: 0 if no voxel exceeds rxDose, else 2. External: always 0.
! Negative: no plan (-1), bad structure (-2), bad dose (-3), empty structure (-4).

PlanCheckStructure PROCEDURE(LONG sIdx, REAL rxDose)
Covered     LONG(0)
InRegion    LONG(0)
CoveragePct LONG(0)
Verdict     LONG(0)
RegionMax   REAL(0)
Base        LONG
Total       LONG
I           LONG
  CODE
  IF PlActive = 0 THEN RETURN -1.
  IF sIdx < 1 OR sIdx > PlNumStructs THEN RETURN -2.
  IF rxDose <= 0 THEN RETURN -3.
  Total = PlGridW * PlGridH * PlGridD
  Base = (sIdx - 1) * MAX_VOX
  DO CountCovered
  IF InRegion = 0 THEN RETURN -4.
  CASE StType[sIdx]
  OF STYPE:Target
    CoveragePct = INT(Covered * 100 / InRegion)
    CASE CoveragePct
    OF 95 TO 100
      Verdict = 0
    OF 90 TO 94
      Verdict = 1
    ELSE
      Verdict = 2
    END
  OF STYPE:OAR OROF STYPE:Avoid
    Verdict = CHOOSE(RegionMax <= rxDose, 0, 2)
  ELSE
    Verdict = 0
  END
  RETURN Verdict

CountCovered ROUTINE
  DATA
Thresh REAL
  CODE
  Thresh = 0.95 * rxDose
  LOOP I = 1 TO Total
    IF RegionVox[Base + I] <= 0 THEN CYCLE.
    InRegion += 1
    IF DoseVoxels[I] >= Thresh THEN Covered += 1.
    IF DoseVoxels[I] > RegionMax THEN RegionMax = DoseVoxels[I].
  END

! --- Structure overlap: voxels that belong to both structures of a pair ---
! A target that overlaps an organ at risk cannot meet both constraints.
! Returns the number of overlapping pairs.

PlanComputeOverlap PROCEDURE()
I      LONG
J      LONG
V      LONG
NVox   LONG
Shared LONG
Pairs  LONG(0)
  CODE
  IF PlActive = 0 THEN RETURN -1.
  NVox = PlGridW * PlGridH * PlGridD
  LOOP I = 1 TO MAXIMUM(StOverlap, 1)
    LOOP J = I TO MAXIMUM(StOverlap, 2)
      Shared = 0
      IF J <= PlNumStructs
        LOOP V = 1 TO NVox
          IF RegionVox[(I - 1) * MAX_VOX + V] > 0 AND RegionVox[(J - 1) * MAX_VOX + V] > 0
            Shared += 1
          END
        END
      END
      StOverlap[I, J] = Shared
      StOverlap[J, I] = Shared
      IF I <> J AND Shared > 0 THEN Pairs += 1.
    END
  END
  RETURN Pairs

! Voxels shared by two structures at the last PlanComputeOverlap; a
! structure paired with itself gives its size. -2 for a bad structure.

PlanGetOverlap PROCEDURE(LONG sIdx1, LONG sIdx2)
  CODE
  IF NOT INRANGE(sIdx1, 1, PlNumStructs) THEN RETURN -2.
  IF NOT INRANGE(sIdx2, 1, PlNumStructs) THEN RETURN -2.
  RETURN StOverlap[sIdx1, sIdx2]

! --- Review flags: what would stop this plan from being reviewed ---

PlanReviewFlags PROCEDURE()
Flags   LONG(0)
Targets LONG(0)
I       LONG
  CODE
  IF PlActive = 0 THEN RETURN -1.
  IF PlNumBeams = 0 THEN Flags = BOR(Flags, REVIEW:NoBeams).
  IF PlanGetMaxDose() = 0 THEN Flags = BOR(Flags, REVIEW:NoDose).
  LOOP I = 1 TO PlNumStructs
    IF StType[I] = STYPE:Target THEN Targets += 1.
  END
  IF Targets = 0 THEN Flags = BOR(Flags, REVIEW:NoTarget).
  IF PlanComputeOverlap() > 0 THEN Flags = BOR(Flags, REVIEW:Overlap).
  RETURN Flags

! --- Dose constraints in priority order (1 = most important) ---
! Returns the number of constraints.

PlanAddConstraint PROCEDURE(LONG priority, LONG sIdx, REAL rxDose)
  CODE
  IF PlActive = 0 THEN RETURN -1.
  IF NOT INRANGE(sIdx, 1, PlNumStructs) THEN RETURN -2.
  IF rxDose <= 0 THEN RETURN -3.
  CQ:Priority = priority
  CQ:StructIdx = sIdx
  CQ:RxDose = rxDose
  ADD(ConstraintQ, CQ:Priority)
  RETURN RECORDS(ConstraintQ)

! Structure of the most important constraint that is not met, 0 if all are

PlanFirstFailure PROCEDURE()
  CODE
  IF PlActive = 0 THEN RETURN -1.
  RETURN FirstFailure(ConstraintQ)

FirstFailure PROCEDURE(*ConstraintType Q)
I LONG
  CODE
  LOOP I = 1 TO RECORDS(Q)
    GET(Q, I)
    IF PlanCheckStructure(Q.StructIdx, Q.RxDose) <> 0 THEN RETURN Q.StructIdx.
  END
  RETURN 0

! --- Dose per fraction, to the 0.01 Gy that is prescribed and recorded ---

PlanFractionDose PROCEDURE(REAL totalDose, LONG fractions)
PerFraction DECIMAL(7,2)
  CODE
  IF totalDose <= 0 OR fractions < 1 THEN RETURN 0.
  PerFraction = totalDose / fractions
  RETURN PerFraction
