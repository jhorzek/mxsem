#' Add thresholds to the model
#'
#' This function adds thresholds to the model based on the parameter table.
#'
#' @param mxMod The model to which thresholds will be added.
#' @param parameter_table A parameter table containing the parameters to be checked.
#' @returns The model with thresholds added.
#' @noRd
add_threshold <- function(
  mxMod,
  parameter_table
) {
  ordered <- parameter_table$ordered
  pt <- parameter_table$parameters
  pt <- pt[pt$op == "|", , drop = FALSE]
  if ((nrow(pt) == 0) && is.null(ordered)) {
    return(mxMod)
  }

  check_ordered_items(pt, ordered)

  for (ord in ordered) {
    n_expected_levels <- length(levels(mxMod$data$observed[[ord]])) - 1
    # Check if we have explicitly defined thresholds
    pt_ord <- pt[pt$lhs == ord, , drop = FALSE]

    if (any(grepl("^data\\.", pt_ord$modifier) %in% TRUE)) {
      stop(
        "Definition variables cannot be used directly as threshold modifiers for item '",
        ord,
        "'. Use an algebra instead, e.g., '{t1 := a + b*data.x}*t1'."
      )
    }
    if (nrow(pt_ord) > 0 && !is.null(pt_ord$is_algebra) && any(pt_ord$is_algebra)) {
      message(
        "Thresholds of item '",
        ord,
        "' are defined by algebras. If estimation fails with 'thresholds are not in ",
        "ascending order', set starting values via set_starting_values()."
      )
    }
    threshold_free <- c()
    threshold_value <- c()
    threshold_label <- c()

    if (nrow(pt_ord) != 0) {
      check_thresholds(pt_ord, ord, n_expected_levels)

      for (i in 1:nrow(pt_ord)) {
        threshold_setting <- parse_modifier(pt_ord$modifier[i], pt_ord$free[i])
        threshold_free <- c(threshold_free, threshold_setting$free)
        threshold_value <- c(threshold_value, threshold_setting$value)
        threshold_label <- c(threshold_label, threshold_setting$label)
      }
      threshold_label[is.na(threshold_label)] <- paste0(
        ord,
        " I t",
        1:n_expected_levels
      )[is.na(threshold_label)]

      # Fill in potential NAs in the thresholds
      threshold_value <- create_thresholds(values = threshold_value)
    } else {
      threshold_free <- rep(TRUE, n_expected_levels)
      threshold_value <- OpenMx::mxNormalQuantiles(nBreaks = n_expected_levels)
      threshold_label <- paste0(ord, " I t", 1:n_expected_levels)
    }

    # Add the thresholds to the model
    mxMod <- add_thresholds_to_model(
      mxMod,
      ord,
      n_expected_levels,
      threshold_free,
      threshold_value,
      threshold_label
    )
  }

  return(mxMod)
}

#' Check ordered items
#'
#' Checks the ordered items in the parameter table.
#'
#' @param pt A data frame containing the parameters to be checked.
#' @param ordered A vector of ordered items.
#' @return nothing
#' @noRd
check_ordered_items <- function(pt, ordered) {
  if (nrow(pt) == 0) {
    return(invisible(NULL))
  }
  not_ordered <- unique(pt$lhs[!(pt$lhs %in% ordered)])
  if (length(not_ordered) > 0) {
    stop(
      "You specified thresholds for ",
      paste0(not_ordered, collapse = ", "),
      " but these items are not declared as ordered. Please add the item name(s) to ",
      "the 'ordered' vector or remove the thresholds from the model syntax."
    )
  }
  invisible(NULL)
}

#' Check thresholds
#'
#' Checks the thresholds in the parameter table.
#'
#' @param pt_ord A data frame containing the thresholds to be checked.
#' @param ord The ordered item.
#' @param n_expected_levels The number of expected levels.
#' @returns nothing
#' @noRd
check_thresholds <- function(pt_ord, ord, n_expected_levels) {
  if (nrow(pt_ord) != n_expected_levels) {
    stop(
      "The item ",
      ord,
      " has ",
      n_expected_levels + 1,
      " levels. Expected ",
      n_expected_levels,
      " thresholds, but only ",
      nrow(pt_ord),
      " were defined."
    )
  }
  if (any(pt_ord$rhs != paste0("t", 1:n_expected_levels))) {
    stop(
      "Thresholds must be defined with ",
      paste0(paste0("t", 1:n_expected_levels), collapse = ", "),
      ". Found ",
      paste0(pt_ord$rhs, collapse = ", "),
      " instead."
    )
  }
}

#' add_thresholds_to_model
#'
#' Adds thresholds to a model.
#'
#' @param mxMod The model to which thresholds will be added
#' @param ord The ordered item
#' @param n_expected_levels The number of expected levels
#' @param threshold_free A vector indicating whether the thresholds are free
#' @param threshold_value A vector of threshold values
#' @param threshold_label A vector of threshold labels
#' @returns The model with thresholds added
#' @noRd
add_thresholds_to_model <- function(
  mxMod,
  ord,
  n_expected_levels,
  threshold_free,
  threshold_value,
  threshold_label
) {
  mxMod <- OpenMx::mxModel(
    mxMod,
    OpenMx::mxThreshold(
      vars = ord,
      nThresh = n_expected_levels,
      free = threshold_free,
      values = threshold_value,
      labels = threshold_label
    )
  )
  return(mxMod)
}

#' create_thresholds
#'
#' Creates the thresholds used for ordered items
#'
#' @param values user defined thresholds
#' @returns a vector with theshold values
#' @importFrom stats pnorm
#' @importFrom stats qnorm
#' @noRd
create_thresholds <- function(values) {
  if (all(is.na(values))) {
    return(OpenMx::mxNormalQuantiles(nBreaks = length(values)))
  }
  # we create the thresholds based on the standard normal distribution
  probs <- pnorm(q = values)
  if (is.na(probs[1])) {
    min_prob <- min(c(
      .9 / length(probs),
      .4 * min(probs, na.rm = TRUE)
    ))
  } else {
    min_prob <- probs[1]
  }
  if (is.na(probs[length(probs)])) {
    max_prob <- max(c(
      1 - 1 / length(probs),
      pnorm(q = 1.1 * qnorm(p = max(probs, na.rm = TRUE)))
    ))
  } else {
    max_prob <- probs[length(probs)]
  }

  probs[1] <- min_prob
  probs[length(probs)] <- max_prob

  # interpolate all values
  current_min <- NA
  current_max <- NA
  n_NA <- 0
  for (i in 1:length(probs)) {
    if (is.na(probs[i])) {
      n_NA <- n_NA + 1
    }
    if (!is.na(probs[i]) & is.na(current_min)) {
      current_min <- probs[i]
      next
    }
    if (!is.na(probs[i]) & is.na(current_max)) {
      current_max <- probs[i]
      # fill in the values
      probs[(i - (n_NA + 1)):i] <- seq(
        from = current_min,
        to = current_max,
        length.out = n_NA + 2
      )
      current_min <- current_max
      current_max <- NA
      n_NA <- 0
    }
  }
  # Retranslate the probabilities to values
  return(qnorm(p = probs))
}

#' parameterize_ordered
#'
#' Implements the parameterization of ordered items.
#'
#' @param parameter_table the parameter table object
#' @param ordered vector with the names of the ordered items
#' @param ordered_parameterization string specifying the parameterization used for ordered items
#' @returns updated parameter table
#' @noRd
parameterize_ordered <- function(
  parameter_table,
  ordered,
  ordered_parameterization
) {
  if (ordered_parameterization %in% c("none") | is.null(ordered)) {
    return(parameter_table)
  }
  if (ordered_parameterization == "delta") {
    return(parameterize_ordered_delta(
      parameter_table = parameter_table,
      ordered = ordered
    ))
  }
  if (ordered_parameterization == "theta") {
    return(parameterize_ordered_theta(
      parameter_table = parameter_table,
      ordered = ordered
    ))
  }
  stop(
    "Currently only ordered_parameterization = 'none', 'theta' or 'delta' are supported"
  )
}

#' set_auto_row
#'
#' Sets the modifier and free flag of an automatically generated (non-user)
#' row in the parameter table in place. If no such row exists, a new row is
#' appended (unless append = FALSE). Modifying in place avoids duplicate,
#' contradictory rows (e.g., a free and a fixed variance for the same variable)
#' in the parameter table.
#'
#' @param pt the parameters data.frame of the parameter table
#' @param lhs,op,rhs identify the row
#' @param modifier the new modifier
#' @param append should a new row be appended if no automatic row exists?
#' @returns updated parameters data.frame
#' @noRd
set_auto_row <- function(pt, lhs, op, rhs, modifier, append = TRUE) {
  idx <- which(pt$lhs == lhs & pt$op == op & pt$rhs == rhs & !pt$user)
  if (length(idx) > 0) {
    pt$modifier[idx[1]] <- modifier
    pt$free[idx[1]] <- FALSE
    return(pt)
  }
  if (!append) {
    return(pt)
  }
  rbind(
    pt,
    data.frame(
      lhs = lhs,
      op = op,
      rhs = rhs,
      modifier = modifier,
      lbound = "",
      ubound = "",
      free = FALSE,
      user = FALSE
    )
  )
}

#' parameterize_ordered_theta
#'
#' Implements the theta-parameterization for ordered items, where the residual
#' variances of the latent variables are set to 1 and the intercepts to 0.
#' @param parameter_table the parameter table object
#' @param ordered vector with the names of the ordered items
#' @returns updated parameter table
#' @noRd
parameterize_ordered_theta <- function(parameter_table, ordered) {
  # we have to constrain the *residual* variances to 1 and the means to 0
  # but we will skip items for which other settings have been defined
  pt <- parameter_table$parameters
  for (ord in ordered) {
    # skip requested delta scaling
    if (
      any(
        pt$lhs == ord &
          pt$op == "~*~" &
          pt$rhs == ord &
          pt$user
      )
    ) {
      warning(
        "Skipping theta parameterization for ",
        ord,
        ". Delta parameterization was requested (using the scaling notation ",
        ord,
        " ~*~ ",
        ord,
        ". Mixing theta and delta parameterization is NOT recommended."
      )
      next
    }

    # scale residual variances
    if (
      !any(
        pt$lhs == ord &
          pt$op == "~~" &
          pt$rhs == ord &
          pt$user
      )
    ) {
      pt <- set_auto_row(pt, ord, "~~", ord, "1")
    }

    # Scale the means
    if (
      !any(
        pt$lhs == ord &
          pt$op == "~" &
          pt$rhs == "1" &
          pt$user
      )
    ) {
      pt <- set_auto_row(pt, ord, "~", "1", "0")
    }
  }

  parameter_table$parameters <- pt
  return(parameter_table)
}

#' parameterize_ordered_delta
#'
#' Implements the delta-parameterization for ordered items, where the
#' variances of the latent variables are set to 1 and the intercepts to 0.
#' @param parameter_table the parameter table object
#' @param ordered vector with the names of the ordered items
#' @returns updated parameter table
#' @noRd
parameterize_ordered_delta <- function(parameter_table, ordered) {
  # we have to constrain the *variances* to 1 and the means to 0.
  # This is specified with the x ~*~ x notation.
  # but we will skip items for which other settings have been defined
  pt <- parameter_table$parameters
  for (ord in ordered) {
    # Skip scaling if manually specified variances or intercepts are found
    if (
      any(
        pt$lhs == ord &
          pt$op == "~~" &
          pt$rhs == ord &
          pt$user
      ) |
        any(
          pt$lhs == ord &
            pt$op == "~" &
            pt$rhs == "1" &
            pt$user
        )
    ) {
      warning(
        "Skipping delta parameterization for ",
        ord,
        ". Variances or intercepts for ",
        ord,
        " were specified manually (e.g., x1 ~~ x1). Mixing theta and delta parameterization",
        " is NOT recommended. Consider removing the variances and intercept for the ordered",
        " items from the model syntax."
      )
      next
    }

    if (
      !any(
        pt$lhs == ord &
          pt$op == "~*~" &
          pt$rhs == ord &
          pt$user
      )
    ) {
      pt <- rbind(
        pt,
        data.frame(
          lhs = ord,
          op = "~*~",
          rhs = ord,
          modifier = "1",
          lbound = "",
          ubound = "",
          free = FALSE,
          user = FALSE
        )
      )
    } else if (
      any(
        pt$lhs == ord &
          pt$op == "~*~" &
          pt$rhs == ord &
          (is.na(pt$modifier) | (pt$modifier == "")) &
          pt$user
      )
    ) {
      pt$modifier[
        pt$lhs == ord &
          pt$op == "~*~" &
          pt$rhs == ord &
          (is.na(pt$modifier) | (pt$modifier == "")) &
          pt$user
      ] <- "1"
    }

    # Neutralize automatically generated variance/intercept rows for this item;
    # the delta constraint implemented in set_ordered_delta_constraints replaces
    # them. This keeps the parameter table consistent with the fitted model.
    pt <- set_auto_row(pt, ord, "~~", ord, "0", append = FALSE)
    pt <- set_auto_row(pt, ord, "~", "1", "0", append = FALSE)
  }

  parameter_table$parameters <- pt
  return(parameter_table)
}

#' set_ordered_delta_constraints
#'
#' Adds the constraints required for the delta parameterization to the model. These
#' are (1) variances of the latent variables of ordered items are set to 1 and (2)
#' means of the latent variables of ordered items are set to 0. The implementation
#' follows that found in lavaan. See
#' https://github.com/yrosseel/lavaan/blob/66f245e74b1075a002118b7c357261a63962030a/R/lav_representation_lisrel.R#L1865
#'
#' @param mxMod mxModel object
#' @param parameter_table parameter table object
#' @returns updated mxModel
#' @noRd
set_ordered_delta_constraints <- function(mxMod, parameter_table) {
  # Following the approach in lavaan, we will use constraints to implement delta. See
  # https://github.com/yrosseel/lavaan/blob/66f245e74b1075a002118b7c357261a63962030a/R/lav_representation_lisrel.R#L1865

  pt <- parameter_table$parameters
  # We only specify the delta parameterization for those items where it is requested with the ~*~ notation
  ordered_delta_pt <- pt[pt$op == "~*~", , drop = FALSE]

  if (nrow(ordered_delta_pt) == 0) {
    return(mxMod)
  }
  if (is.null(mxMod$A) || is.null(mxMod$S) || is.null(mxMod$M)) {
    stop(
      "The delta parameterization requires the A, S, and M matrices of a RAM ",
      "model, but at least one of them is missing."
    )
  }

  # First, we have to add the predicted means and covariances for all items to the model.
  # In RAM, the model-implied moments are
  #   implied cov  = G %*% S %*% t(G)   and   implied means = G %*% t(M)
  # with G = (I - A)^-1. The constraints below therefore have to be based on G,
  # not on A (using A only accounts for direct effects and gives wrong
  # constraints whenever an ordered item has endogenous predictors).
  dims <- dim(mxMod$S$values)
  n_var <- dims[1]

  # names for the identity matrix and G, avoiding collisions with user elements
  existing_names <- c(names(mxMod@matrices), names(mxMod@algebras))
  iden_name <- "mxsemIden"
  g_name <- "mxsemG"
  while (iden_name %in% existing_names) iden_name <- paste0(iden_name, "_")
  while (g_name %in% existing_names) g_name <- paste0(g_name, "_")

  S_final <- mxMod$S
  S_final$name <- "S_final"
  S_final$labels[] <- matrix(
    paste0(
      "S[",
      rep(1:dims[1], each = dims[2]),
      ",",
      rep(1:dims[1], dims[2]),
      "]"
    ),
    nrow = dims[1],
    ncol = dims[2],
    byrow = TRUE
  )
  S_final$labels[upper.tri(S_final$labels)] <- t(S_final$labels)[upper.tri(
    S_final$labels
  )]
  S_final$free <- FALSE

  M_final <- mxMod$M
  M_final$name <- "M_final"
  M_final$labels <- paste0("M[1,", 1:dims[1], "]")
  M_final$free <- FALSE

  mxMod <- OpenMx::mxModel(
    mxMod,
    OpenMx::mxMatrix(
      type = "Full",
      nrow = n_var,
      ncol = n_var,
      free = FALSE,
      values = diag(n_var),
      name = iden_name
    ),
    OpenMx::mxAlgebraFromString(
      algString = paste0("solve(", iden_name, " - A)"),
      name = g_name
    ),
    OpenMx::mxAlgebraFromString(
      algString = paste0(g_name, " %*% t(M)"),
      name = "pred_means"
    ),
    OpenMx::mxAlgebraFromString(
      algString = paste0(g_name, " %*% S %*% t(", g_name, ")"),
      name = "pred_cov"
    ),
    S_final,
    M_final
  )

  mxMod$expectation$M <- "M_final"
  mxMod$expectation$S <- "S_final"

  # next, we implement constraints on the variances of the categorical items
  item_names <- colnames(mxMod$S$values)
  for (i in seq_len(nrow(ordered_delta_pt))) {
    ord <- ordered_delta_pt$lhs[i]
    modifier <- ordered_delta_pt$modifier[i]
    # an empty modifier means a scaling factor of 1 (e.g., 'x ~*~ x')
    if (is.na(modifier) || modifier == "") {
      modifier <- "1"
    }
    if (suppressWarnings(is.na(as.numeric(modifier)))) {
      stop(
        "The scaling factor in '", ord, " ~*~ ", ord,
        "' must be numeric. Found: '", modifier, "'."
      )
    }

    item_index <- which(item_names == ord)
    if (length(item_index) == 0) {
      stop("The ordered item '", ord, "' was not found in the model matrices.")
    }
    # Setting M_final[y] = -pred_means[y]/G[y,y] makes the implied mean of the
    # latent response zero; setting S_final[y,y] = (modifier - pred_cov[y,y]) /
    # G[y,y]^2 makes the implied total variance equal to the modifier. The
    # divisors are 1 for recursive models and make the constraints exact in
    # general (as long as ordered items do not cause each other).
    algebra_intercept <- paste0(
      "-pred_means[", item_index, ", 1]/",
      g_name, "[", item_index, ",", item_index, "]"
    )
    algebra_residual_var <- paste0(
      "(", modifier, " - pred_cov[",
      item_index,
      ", ",
      item_index,
      "])/(",
      g_name, "[", item_index, ",", item_index, "]^2)"
    )
    # Add constraints and also set the respective intercepts and variances to the values found there
    mxMod <- OpenMx::mxModel(
      mxMod,
      OpenMx::mxAlgebraFromString(
        algString = algebra_intercept,
        name = paste0(ord, "_constr_intercept")
      ),
      OpenMx::mxAlgebraFromString(
        algString = algebra_residual_var,
        name = paste0(ord, "_constr_residual_var")
      )
    )

    mxMod$M_final$labels[1, item_index] <- paste0(ord, "_constr_intercept[1,1]")
    mxMod$M$values[1, item_index] <- 0
    mxMod$M$free[1, item_index] <- FALSE
    mxMod$S_final$labels[item_index, item_index] <- paste0(
      ord,
      "_constr_residual_var[1,1]"
    )
    mxMod$S$values[item_index, item_index] <- 0
    mxMod$S$free[item_index, item_index] <- FALSE
  }

  return(mxMod)
}

#' check_ordered_identification
#'
#' Checks that each ordered item has the constraints required for
#' identification. An ordered item needs (1) a *scale* constraint and (2) a
#' *location* constraint, otherwise the model is underidentified (the likelihood
#' is invariant along at least one direction and the optimizer will not find a
#' unique solution).
#'
#' Scale is identified if the residual variance is fixed at a constant, a delta
#' constraint (x ~*~ x) is present, or a threshold is fixed at a non-zero
#' constant. Location is identified if the intercept is fixed at a constant, a
#' delta constraint is present, or any threshold is fixed at a constant.
#' Moderated (definition-variable) variances, intercepts, loadings, or
#' thresholds do NOT provide these constraints, because the indeterminacy can be
#' absorbed into the moderation parameters.
#'
#' @param parameter_table the parameter table object
#' @param ordered vector with the names of the ordered items
#' @returns the parameter table (invisibly); issues warnings for items that
#'   lack a scale or location constraint
#' @noRd
check_ordered_identification <- function(parameter_table, ordered) {
  if (is.null(ordered)) {
    return(invisible(parameter_table))
  }
  pt <- parameter_table$parameters

  for (ord in ordered) {
    # a delta constraint fixes both the total variance and the mean
    has_delta <- any(pt$lhs == ord & pt$op == "~*~" & pt$rhs == ord)
    if (has_delta) {
      next
    }

    th_rows <- pt[pt$lhs == ord & pt$op == "|", , drop = FALSE]
    th_values <- suppressWarnings(as.numeric(th_rows$modifier))
    th_fixed <- !is.na(th_values)

    # scale: residual variance fixed at a constant, or a threshold fixed at a
    # non-zero constant
    var_rows <- pt[pt$lhs == ord & pt$op == "~~" & pt$rhs == ord, , drop = FALSE]
    var_values <- suppressWarnings(as.numeric(var_rows$modifier))
    scale_ok <- any(!is.na(var_values)) || any(th_fixed & th_values != 0)

    # location: intercept fixed at a constant, or any threshold fixed at a
    # constant
    int_rows <- pt[pt$lhs == ord & pt$op == "~" & pt$rhs == "1", , drop = FALSE]
    int_values <- suppressWarnings(as.numeric(int_rows$modifier))
    location_ok <- any(!is.na(int_values)) || any(th_fixed)

    if (!scale_ok || !location_ok) {
      missing <- c(
        if (!scale_ok) "scale",
        if (!location_ok) "location"
      )
      msg <- paste0(
        "Ordered item '", ord, "' has no ", paste(missing, collapse = " and "),
        " constraint, so the model may be underidentified (the likelihood is ",
        "flat along at least one direction)."
      )
      if (!scale_ok) {
        msg <- paste0(
          msg,
          " Scale: fix the residual variance at a constant (e.g., '", ord,
          " ~~ 1*", ord, "'), use ordered_parameterization = 'theta' or ",
          "'delta' without manually specifying variances for ordered items, ",
          "or fix a threshold at a non-zero value (e.g., '", ord,
          " | -1*t1 + t2'). Moderated variances, loadings, or thresholds do ",
          "not identify the scale."
        )
      }
      if (!location_ok) {
        msg <- paste0(
          msg,
          " Location: fix the intercept at a constant (e.g., '", ord,
          " ~ 0*1') or fix one threshold at a constant (e.g., '", ord,
          " | 0*t1 + t2 + t3'). Moderated intercepts or thresholds do not ",
          "identify the location."
        )
      }
      warning(msg, call. = FALSE)
    }
  }
  invisible(parameter_table)
}
