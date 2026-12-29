# mxsem 0.2.0

* Added support for ordered (ordinal) data: thresholds via the `|` operator,
  theta and delta parameterizations (`ordered_parameterization`), automatic
  DWLS estimation, and the scaling notation `x ~*~ x`.
* Fixed several bugs in the ordered-data implementation:
  - Unnamed algebras in threshold modifiers (e.g., `{a + b*data.x}*t1`) were
    silently disconnected from the model; they are now correctly linked.
  - The delta parameterization used incorrect formulas for the model-implied
    moments; the constraints are now exact also for ordered items with
    endogenous predictors.
  - `x ~*~ x` with an empty modifier produced a degenerate constraint.
  - Thresholds specified for items not listed in `ordered` are now detected
    instead of being silently ignored.
* Added `check_identification()` for numerical checks of local identification,
  and automatic warnings when ordered items lack the scale or location
  constraints required for identification.
* Clearer error messages for invalid inputs (e.g., definition variables used
  directly as threshold modifiers, WLS fit functions with definition
  variables, covariance data with ordered items).

# mxsem 0.0.7

* Improved algebra handling. mxsem previously failed on algebras with braces
or numeric values. This was fixed in 0.0.7.

# mxsem 0.0.9

* Fixed bug in parsing of algebras that were commented out. mxsem incorrectly
tried to parse algebras if they were in a comment section.
