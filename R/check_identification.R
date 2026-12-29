#' check_identification
#'
#' Numerically checks whether a model is locally identified. The function
#' computes the Jacobian of the model-implied moments (covariances, means, and
#' thresholds) with respect to the free parameters and checks its rank. If the
#' rank is smaller than the number of free parameters, the model is not
#' locally identified: there is at least one combination of parameters that
#' does not change the implied moments, and the optimizer will not find a
#' unique solution.
#'
#' For models with definition variables, the implied moments differ across
#' rows. The Jacobian is then evaluated for `nrows` data rows (sampled across
#' the data set) and stacked, analogous to `OpenMx::mxCheckIdentification`.
#'
#' The check is performed at the current parameter values of the model. For
#' unfitted models these are the starting values; make sure they are feasible
#' (e.g., thresholds in ascending order), otherwise the moments cannot be
#' evaluated. Note that local identification is a property of the parameter
#' values: at degenerate starting values (e.g., all loadings fixed at 0) a
#' model can be locally unidentified even though it is identified at the
#' optimum. Pass a *fitted* model for a meaningful check.
#'
#' @param mx_model An **OpenMx** model, e.g., created by `mxsem`. Can be fitted
#'   or unfitted.
#' @param h Relative step size used for the numerical differentiation.
#' @param tol Relative singular-value tolerance: directions with a singular
#'   value smaller than `tol` times the largest singular value are considered
#'   flat (not identified).
#' @param nrows For models with definition variables, the number of data rows
#'   for which the Jacobian is evaluated and stacked. More rows give a more
#'   reliable check but take longer.
#' @param params Optional character vector of parameter names to include in the
#'   check. Defaults to all free parameters.
#' @returns Invisibly, a list with elements `identified` (logical), `rank`,
#'   `n_parameters`, `jacobian`, and `null_directions` (a matrix whose columns
#'   are parameter combinations that do not affect the implied moments; NULL if
#'   the model is identified). A summary is printed.
#' @export
#' @examples
#' library(mxsem)
#' model <- '
#'   ind60 =~ x1 + x2 + x3
#'   dem60 =~ y1 + y2 + y3 + y4
#'   dem60 ~ ind60
#' '
#' mod <- mxsem(model = model, data = OpenMx::Bollen)
#' check_identification(mod)
check_identification <- function(mx_model,
                                 h = 1e-6,
                                 tol = 1e-6,
                                 nrows = 5,
                                 params = NULL) {
  if (is.null(mx_model$expectation)) {
    stop("check_identification requires a model with an expectation.")
  }
  exp <- mx_model$expectation
  a_name <- exp@A
  s_name <- exp@S
  m_name <- exp@M
  th_name <- exp@thresholds
  if (is.na(a_name) || is.na(s_name) || is.na(m_name)) {
    stop(
      "check_identification currently supports RAM-style expectations with ",
      "A, S, and M matrices."
    )
  }
  has_thresholds <- !is.na(th_name)

  all_params <- OpenMx::omxGetParameters(mx_model)
  if (length(all_params) == 0) {
    stop("The model has no free parameters.")
  }
  if (!is.null(params)) {
    unknown <- setdiff(params, names(all_params))
    if (length(unknown) > 0) {
      stop("Unknown parameter(s): ", paste(unknown, collapse = ", "))
    }
    all_params <- all_params[params]
  }
  p_names <- names(all_params)
  p <- length(all_params)

  # evaluate a matrix of the model by name (mxEval uses non-standard
  # evaluation, so the name has to be spliced into the call as a symbol)
  get_matrix <- function(model, name) {
    eval(bquote(OpenMx::mxEval(.(as.name(name)), model)))
  }

  # observable moments at the current parameter values of `model`.
  # Only quantities that are actually observable enter the likelihood:
  # - continuous manifests: raw means and raw (co)variances among themselves
  # - ordered manifests: correlations with all manifests and standardized
  #   thresholds (theta_k - mu) / sigma, because the scale and location of the
  #   latent response are not observable
  # Latent moments and raw moments involving ordered items are NOT observable
  # and must not be included, otherwise flat directions of the likelihood
  # would go undetected.
  # Returns NULL if the moments cannot be evaluated (e.g., infeasible
  # parameter values).
  manifests <- mx_model$manifestVars
  ord_manifests <- if (has_thresholds) {
    # columns of the thresholds matrix are the ordered variables
    th_probe <- tryCatch(get_matrix(mx_model, th_name), error = function(e) NULL)
    if (is.null(th_probe)) {
      stop("Could not evaluate the thresholds matrix of the model.")
    }
    colnames(th_probe)
  } else {
    character(0)
  }

  get_moments <- function(model) {
    r <- tryCatch(
      suppressWarnings(OpenMx::mxRun(model, useOptimizer = FALSE, silent = TRUE)),
      error = function(e) NULL
    )
    if (is.null(r)) {
      return(NULL)
    }
    A <- tryCatch(get_matrix(r, a_name), error = function(e) NULL)
    S <- tryCatch(get_matrix(r, s_name), error = function(e) NULL)
    M <- tryCatch(get_matrix(r, m_name), error = function(e) NULL)
    if (is.null(A) || is.null(S) || is.null(M)) {
      return(NULL)
    }
    n <- nrow(A)
    G <- tryCatch(solve(diag(n) - A), error = function(e) NULL)
    if (is.null(G)) {
      return(NULL)
    }
    C <- G %*% S %*% t(G)
    mu <- as.vector(G %*% t(M))
    nms <- colnames(A)
    if (is.null(nms)) {
      nms <- colnames(S)
    }
    midx <- match(manifests, nms)
    if (any(is.na(midx))) {
      return(NULL)
    }
    Cm <- C[midx, midx, drop = FALSE]
    mum <- mu[midx]
    sd <- sqrt(diag(Cm))
    if (any(!is.finite(sd)) || any(sd <= 0)) {
      return(NULL)
    }
    corm <- Cm / outer(sd, sd)
    cont <- setdiff(manifests, ord_manifests)
    ci <- match(cont, manifests)
    oi <- match(ord_manifests, manifests)

    out <- c()
    # raw (co)variances and means of continuous manifests
    if (length(ci) > 0) {
      block <- Cm[ci, ci, drop = FALSE]
      out <- c(out, block[lower.tri(block, diag = TRUE)], mum[ci])
    }
    # correlations involving at least one ordered manifest
    if (length(oi) > 0) {
      pairs <- which(lower.tri(corm, diag = FALSE), arr.ind = TRUE)
      keep <- (pairs[, 1] %in% oi) | (pairs[, 2] %in% oi)
      if (any(keep)) {
        out <- c(out, corm[pairs[keep, , drop = FALSE]])
      }
      # standardized thresholds of ordered manifests
      if (has_thresholds) {
        th <- tryCatch(get_matrix(r, th_name), error = function(e) NULL)
        if (is.null(th)) {
          return(NULL)
        }
        th_names <- colnames(th)
        for (y in ord_manifests) {
          j <- match(y, th_names)
          k <- match(y, manifests)
          if (is.na(j) || is.na(k)) {
            return(NULL)
          }
          th_y <- th[, j]
          th_y <- th_y[!is.na(th_y)]
          out <- c(out, (th_y - mum[k]) / sd[k])
        }
      }
    }
    out
  }

  # for models with definition variables, evaluate the moments for a sample of
  # data rows (single-row data sets) and stack the Jacobians
  if (OpenMx::imxHasDefinitionVariable(mx_model)) {
    observed <- mx_model$data$observed
    if (!is.data.frame(observed)) {
      stop(
        "check_identification requires raw data for models with definition ",
        "variables."
      )
    }
    idx <- unique(round(seq(1, nrow(observed), length.out = min(nrows, nrow(observed)))))
    row_models <- lapply(idx, function(i) {
      m <- mx_model
      m$data <- OpenMx::mxData(observed[i, , drop = FALSE], type = "raw")
      m
    })
  } else {
    row_models <- list(mx_model)
  }

  jac_list <- list()
  for (rm in row_models) {
    m0 <- get_moments(rm)
    if (is.null(m0)) {
      stop(
        "Could not evaluate the model-implied moments at the current parameter ",
        "values. Fit the model first or provide feasible starting values ",
        "(e.g., thresholds in ascending order)."
      )
    }
    J <- matrix(NA_real_, nrow = length(m0), ncol = p)
    for (j in seq_len(p)) {
      step <- h * max(1, abs(all_params[j]))
      mp <- NULL
      for (attempt in 1:4) {
        values <- all_params
        values[j] <- values[j] + step
        m_perturbed <- tryCatch(
          OpenMx::omxSetParameters(rm, labels = p_names, values = values),
          error = function(e) NULL
        )
        if (!is.null(m_perturbed)) {
          mp <- get_moments(m_perturbed)
        }
        if (!is.null(mp)) break
        step <- step / 10
      }
      if (is.null(mp)) {
        stop(
          "Could not perturb parameter '", p_names[j],
          "' (e.g., because of bounds or threshold ordering). ",
          "Exclude it via the 'params' argument."
        )
      }
      J[, j] <- (mp - m0) / step
    }
    jac_list[[length(jac_list) + 1]] <- J
  }
  J <- do.call(rbind, jac_list)
  colnames(J) <- p_names

  # rank and null space via the eigendecomposition of t(J) %*% J (always p x p,
  # also when there are fewer moments than parameters)
  ev <- eigen(crossprod(J), symmetric = TRUE)
  sv <- sqrt(pmax(ev$values, 0))
  rank <- sum(sv > sv[1] * tol)
  identified <- rank == p
  null_directions <- NULL
  if (!identified) {
    null_directions <- ev$vectors[, sv <= sv[1] * tol, drop = FALSE]
    rownames(null_directions) <- p_names
  }

  cat("Local identification check at the current parameter values:\n")
  cat("  free parameters:", p, "\n")
  cat("  rank of the moments Jacobian:", rank, "\n")
  if (identified) {
    cat("  => model is locally identified\n")
  } else {
    cat("  => model is NOT locally identified:", p - rank,
        "flat direction(s) detected\n")
    for (k in seq_len(ncol(null_directions))) {
      vec <- null_directions[, k]
      contributors <- p_names[abs(vec) > 0.1 * max(abs(vec))]
      cat("    flat direction", k, "involves:",
          paste(contributors, collapse = ", "), "\n")
    }
    cat("    See the 'null_directions' element of the returned list for details.\n")
  }

  invisible(list(
    identified = identified,
    rank = rank,
    n_parameters = p,
    jacobian = J,
    null_directions = null_directions
  ))
}
