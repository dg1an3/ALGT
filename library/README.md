# library

Nominal import of vector, coordinate-system and DICOM predicates from `algt_tests/pl/`
(2003, DG Lane). Copied as is, with the originals left in place so `algt_tests/` is unchanged.
Not yet wrapped as modules; load with `consult/1` (`geom` pulls in `vector` and `coord_sys`).

| File | Contents |
|---|---|
| `vector.pl` | Vector and matrix primitives |
| `coord_sys.pl` | `transform_to/4`, `transform_from/4`: dicomPatient, IEC table support, fixed, gantry, beam |
| `geom.pl` | Mesh volume, bounds, facets |
| `dicom_syntax.pl` | DICOM syntax DCG |
| `dicom_iod.pl` | DICOM IOD definitions |

Changes from the originals: `dicom_syntax.pl` loads `library(dcg/basics)` instead of the local 2002 copy.

Not imported: `vector_op.pl` (does not load on SWI-Prolog 11: `arithmetic_function/1` outside a directive),
`io_basics.pl`, and `Save/dicom_objects.pl`.

Checked: each imported file loads, and `mat_rotate`/`vec_diff` return values. The DICOM files only load; nothing exercises them yet.
