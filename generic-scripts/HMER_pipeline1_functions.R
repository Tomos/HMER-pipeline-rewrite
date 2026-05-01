# Get the job number from the environment variable "RUN_NUMBER"
job_no <- Sys.getenv("RUN_NUMBER")

# Set the pipeline version string
pipeline_version <- "1.2 (sgrech-y-coed)"

# ---- Load R packages ----
suppressMessages(library(here))  # For constructing file paths relative to project root

# Read the list of required packages from a text file
pkgs_to_load <- readLines(here("HMERpipeline_pkg_ls.txt"))

# Helper function to load a package by name, suppressing messages
lib_pkgs <- function(pkg){
  suppressMessages(library(pkg, character.only = TRUE))
}
# Load all required packages
suppressPackageStartupMessages(sapply(pkgs_to_load, lib_pkgs))

# ------------------------------------------------------------------------------
# Parse command line options using getopt
# Each option is specified with its long name, short flag, and whether it is required,
# and its type (character, integer, double)
# ------------------------------------------------------------------------------
opts <- getopt(
  matrix(
    c('country', 'c', 1, 'character'
    ),
    byrow = TRUE,
    ncol = 4
  )
)

# Get the RUNID_TS environment variable (timestamped run ID for logging/output)
RUNID_TS <- Sys.getenv("RUNID_TS")
# If not set, generate a default RUNID_TS using current UTC time, "LOCAL", and country code
if (RUNID_TS == "")
  RUNID_TS <- sprintf("%s_%s_%s", format.Date(Sys.time(), format = "%Y-%m-%d-%H%M", tz = "UTC"), "LOCAL", opts$country)

# ------------------------------------------------------------------------------
# Create necessary directories for logs and output (if they do not exist)
# ------------------------------------------------------------------------------
dir.create(here("countries", opts$country, "logs"), showWarnings = FALSE)
dir.create(here("countries", opts$country, "output"), showWarnings = FALSE)

# ------------------------------------------------------------------------------
# Set up logging for the emulator
# logr.emulator: logger object for emulator logs
# emulator.log:  helper function for logging messages
# ------------------------------------------------------------------------------
logr.emulator <- create.logger(
  logfile = here("countries", opts$country, "logs", paste0(RUNID_TS, "_emulator.log")),
  level = "INFO"
)
emulator.log <- function(level = "INFO", msg = NULL) levellog(logr.emulator, level = level, message = msg)

emulator.log(msg = paste("HMER pipeline version", pipeline_version))
emulator.log(msg = paste(" "))
emulator.log(msg = "Start of HMER_pipeline_functions.R script")
emulator.log(msg = "\tR environment loaded")
emulator.log(msg = "\tR packages loaded")
emulator.log(msg = "\tThis log file was created")

### ---- HELPER FUNCTIONS ----

#' in.bounds
#' Determines how many of the outputs for a point are within bounds.
#' @param point A named vector or list of model outputs.
#' @param targets A named list of bounds for each output (each element is a vector of length 2: lower and upper).
#' @param out_stat The function to summarize the logical vector (default: "sum").
#' @return The result of applying out_stat to the logical vector of fits.
in.bounds <- function(point, targets, out_stat = "sum") {
  fits <- purrr::map_lgl(names(targets), function(i) {
    as.numeric(point[[i]]) <= targets[[i]][2] && as.numeric(point[[i]]) >= targets[[i]][1]
  })
  eval_func <- get(out_stat)
  return(eval_func(fits))
}

## Need to check this for compatibility with new model version
#' run.model
#' Wrapper for running the model on a set of parameter points.
#' Handles filtering of bad points and saving results.
#' @param points Data frame of parameter sets to run.
#' @param wave Integer, wave number.
#' @param res List to store results.
#' @param param_i Integer, parameter index.
#' @param j_id Job ID string.
#' @param cc Country code.
run.model <- function(points, wave, res, param_i, j_id, cc) {

  # Record start time
  start_time <- Sys.time()

  # Sanity: ensure single row
  if (nrow(points) != 1) {
    stop("run.model now expects 'points' to have exactly one row.")
  }
  
  #print(as.numeric(points[1, , drop = TRUE]))

  # Run once for the single row of parameters
  hits <- run(
    paths = paths,
    #sample.parameters = T,
    new.parameter.values = points,
    write.to.file = FALSE
  )$hits

  #print(points)
  #print(hits)

  # Timing
  elapsed_time <- Sys.time() - start_time
  raw_seconds <- as.numeric(elapsed_time, units = "secs")
  #print(noquote(paste0("Time elapsed:", raw_seconds)))

  # Handle failed run
  if (is.null(hits)) {
    print(noquote("Run returned NULL hits; nothing to write."))
    return(invisible(NULL))
  }

  # Check expected target count
  ok_n_targets <- nrow(hits) == length(target.bounds)
  #print(noquote(paste0("target.bounds: ", target.bounds)))
  #print(noquote(paste0("ok_n_targets: ", ok_n_targets)))

  if (!ok_n_targets) {
    print(noquote("Unexpected number of targets; nothing to write."))
    return(invisible(NULL))
  }

  # Extract model outputs & hit flags (vectors of length = #targets)
  output_values <- as.numeric(hits$model)
  output_hits   <- as.logical(hits$fit)

  # Count hits
  nhits <- sum(output_hits)

  # Build result row (make vectors 1-row data.frames with t(...))
  res_row <- cbind(
    points[1, , drop = FALSE],
    setNames(as.data.frame(t(output_values)), names(target.bounds))
  )

  # Add hit flags as separate columns
  hit_df <- setNames(as.data.frame(t(output_hits)), paste0(names(target.bounds), "hit"))
  df_to_write <- cbind(res_row, hit_df)

  # Add total hits
  df_to_write$nhits <- nhits

  # Validate (non-negative outputs)
  is.valid <- all(output_values >= 0)

  # Subset if valid; otherwise write nothing
  if (!is.valid) {
    print(noquote("Output values contain negatives; nothing to write."))
    return(invisible(NULL))
  }

  # Write CSV file
  temp_dir <- paste0("temp_", j_id, "_", wave)

  # Write CSV and RData
  write.csv(
    df_to_write,
    here("temp-files", job_no, "output", temp_dir, paste0("temp_output_", param_i, ".csv")),
    row.names = FALSE
  )

}


#' run.model.batch
#' Execute multiple model runs between the provided indices (inclusive) and
#' produce combined CSV/RData outputs matching the single-run format.
#' @param points Data frame of parameter sets to run.
#' @param wave Integer, wave number.
#' @param res List to store results (typically results.list).
#' @param start_idx Integer, starting parameter index (inclusive).
#' @param end_idx Integer, ending parameter index (inclusive).
#' @param j_id Job ID string.
#' @param cc Country code.
run.model.batch <- function(points, wave, res, start_idx, end_idx, j_id, cc) {

  if (missing(points) || missing(wave) || missing(res) || missing(start_idx) ||
      missing(end_idx) || missing(j_id) || missing(cc)) {
    stop("All arguments to run.model.batch() must be provided.")
  }

  start_idx <- as.integer(start_idx)
  end_idx   <- as.integer(end_idx)

  if (is.na(start_idx) || is.na(end_idx)) {
    stop("start_idx and end_idx must be coercible to integers.")
  }

  if (start_idx < 1 || end_idx < 1) {
    stop("start_idx and end_idx must be positive integers.")
  }

  if (start_idx > end_idx) {
    stop("start_idx must be less than or equal to end_idx.")
  }

  total_rows <- nrow(points)
  if (end_idx > total_rows) {
    stop(paste0("end_idx (", end_idx, ") exceeds number of available rows (", total_rows, ")."))
  }

  batch_indices <- seq.int(start_idx, end_idx)

  temp_dir <- paste0("temp_", j_id, "_", wave)

  combined_outputs <- list()
  combined_res_rows <- list()

  for (param_i in batch_indices) {

    focal_points <- points[param_i, , drop = FALSE]

    start_time <- Sys.time()

    hits <- run(
      paths = paths,
      new.parameter.values = focal_points,
      write.to.file = FALSE
    )$hits

    #print(focal_points)
    #print(hits)

    elapsed_time <- Sys.time() - start_time
    raw_seconds <- as.numeric(elapsed_time, units = "secs")
    #print(noquote(paste0("Time elapsed (run ", param_i, "):", raw_seconds)))

    if (is.null(hits)) {
      print(noquote(paste0("Run ", param_i, " returned NULL hits; skipping.")))
      next
    }

    ok_n_targets <- nrow(hits) == length(target.bounds)
    if (!ok_n_targets) {
      print(noquote(paste0("Run ", param_i, ": unexpected number of targets; skipping.")))
      next
    }

    output_values <- as.numeric(hits$model)
    output_hits   <- as.logical(hits$fit)
    nhits <- sum(output_hits)

    res_row <- cbind(
      focal_points,
      setNames(as.data.frame(t(output_values)), names(target.bounds))
    )

    hit_df <- setNames(as.data.frame(t(output_hits)), paste0(names(target.bounds), "hit"))
    df_to_write <- cbind(res_row, hit_df)
    df_to_write$nhits <- nhits

    is.valid <- all(output_values >= 0)
    if (!is.valid) {
      print(noquote(paste0("Run ", param_i, ": output values contain negatives; skipping.")))
      next
    }

    combined_res_rows[[length(combined_res_rows) + 1]] <- res_row
    combined_outputs[[length(combined_outputs) + 1]] <- df_to_write
  }

  if (length(combined_outputs) == 0) {
    print(noquote("No successful model runs in batch; nothing to write."))
    return(invisible(NULL))
  }

  batch_output <- do.call(rbind, combined_outputs)
  rownames(batch_output) <- NULL

  output_stub <- paste0(start_idx, "_", end_idx)

  write.csv(
    batch_output,
    here("temp-files", job_no, "output", temp_dir, paste0("temp_output_", output_stub, ".csv")),
    row.names = FALSE
  )

  invisible(batch_output)
}


rdata_filename <- paste0(job_no, "_env.RData")
save.image(file = here("temp-files", job_no, "R-globalenvs", rdata_filename))
emulator.log(msg = "\tSaved R environment")
emulator.log(msg = "End of HMER_pipeline_functions.R script")
emulator.log(msg = " ")
