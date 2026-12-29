#' preprocess_algebras_from_modifier
#'
#' takes in the parameter table and checks if any of the modifiers therein
#' is an mxAlgebra. If so, it replaces the modifier with a temporary name and
#' adds an algebra to the algebra data.frame
#' @param parameter_table parameter table
#' @param directed symbol used to indicate directed effects (regressions and loadings)
#' @param undirected symbol used to indicate undirected effects (variances and covariances)
#' @returns data.frame with parameters (parameter table)
#' @keywords internal
preprocess_algebras_from_modifier <- function(
  parameter_table,
  directed,
  undirected
) {
  parameter_table$parameters$is_algebra <- grepl(
    pattern = "^\\{",
    x = parameter_table$parameters$modifier
  ) &
    grepl(pattern = "\\}$", x = parameter_table$parameters$modifier)

  if (!any(parameter_table$parameters$is_algebra)) {
    return(parameter_table)
  }

  for (i in which(parameter_table$parameters$is_algebra)) {
    # remove braces
    cleaned_algebra <- gsub(
      pattern = "^\\{",
      replacement = "",
      x = gsub(
        pattern = "\\}$",
        replacement = "",
        x = parameter_table$parameters$modifier[i]
      )
    )

    if (grepl(pattern = ":=", x = cleaned_algebra)) {
      # already has a variable name

      splitted_algebra <- strsplit(x = cleaned_algebra, split = ":=")
      if (length(splitted_algebra) != 1) {
        stop(
          "Error while splitting algebra ",
          cleaned_algebra,
          ". Are there multiple := ?"
        )
      }
      if (length(splitted_algebra[[1]]) != 2) {
        stop(
          "Error while splitting algebra ",
          cleaned_algebra,
          ". Are there multiple := ?"
        )
      }

      new_name <- clean_syntax(splitted_algebra[[1]][1])

      cleaned_algebra <- splitted_algebra[[1]][2]
    } else {
      # create new variable name
      # directed effect
      if (parameter_table$parameters$op[i] == "~") {
        from <- parameter_table$parameters$rhs[i]
        to <- parameter_table$parameters$lhs[i]

        if (from == "1") {
          from <- "one"
        }
      } else {
        from <- parameter_table$parameters$lhs[i]
        to <- parameter_table$parameters$rhs[i]
      }

      if (parameter_table$parameters$op[i] == "~~") {
        arrows <- 2
      } else {
        arrows <- 1
      }

      if (arrows == 1) {
        new_name <- paste0(from, directed, to)
      } else {
        new_name <- paste0(from, undirected, to)
      }
    }

    parameter_table$algebras <- rbind(
      parameter_table$algebras,
      data.frame(lhs = new_name, op = ":=", rhs = cleaned_algebra)
    )

    # create temporary algebra to extract parameter labels
    tmp_algebra <- OpenMx::mxAlgebraFromString(cleaned_algebra)

    tmp_algebra_elements <- extract_algebra_elements(
      mxAlgebra_formula = tmp_algebra@formula
    )

    for (tmp_elem in tmp_algebra_elements) {
      # check if this is a numeric value
      if (grepl(pattern = "^[0-9\\.]+$", x = tmp_elem)) {
        next
      }

      # check if this is a definition variable
      if (grepl(pattern = "^data\\.", x = tmp_elem)) {
        next
      }

      # check if this is already another parameter label; in this case we can
      # just skip and go to the next element
      if (tmp_elem %in% parameter_table$parameters$modifier) {
        next
      }

      # check if this parameter was already added
      if (tmp_elem %in% parameter_table$new_parameters) {
        next
      }

      # check if this parameter is referring to a matrix in the model (e.g., A[1,1])
      if (tmp_elem %in% c("A", "S", "M")) {
        warning(
          "Using A, S, or M in your algebras provides direct access to the ",
          "A (directed effects), S (undirected effects), and M (intercepts) ",
          "matrices of your model. For instance, A[1,1] allows direct access to the ",
          "element in row 1, column 1 of the A matrix. If you did want to create a new ",
          "parameter called A, S, or M please rename the parameter."
        )
        next
      }

      parameter_table$new_parameters <- c(
        parameter_table$new_parameters,
        tmp_elem
      )
      parameter_table$new_parameters_free <- c(
        parameter_table$new_parameters_free,
        TRUE
      )
    }

    # Use the algebra name as the modifier. For =~/~/~~ this is identical to
    # the default label that set_missing_modifiers would generate later; for
    # thresholds (|) it is required so that the Thresholds matrix actually
    # references the algebra (previously the modifier was left empty and the
    # threshold was silently fixed at its starting value).
    parameter_table$parameters$modifier[i] <- new_name
    parameter_table$parameters$free[i] <- FALSE
  }
  return(parameter_table)
}
