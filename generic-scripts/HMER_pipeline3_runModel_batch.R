# ------------------------------------------------------------------------------
# AE_runModel_batch.R
# Script to run multiple model evaluations (start:end) for the AutoEmulate (HMER)
# pipeline. Loads the appropriate R environment, parses command line arguments
# for start/end indices and wave number, and executes run.model.batch() for the
# specified parameter range.
# ------------------------------------------------------------------------------

print("Starting HMER_pipeline3_runModel_batch.R script")

# Load the 'here' package for constructing file paths relative to the project root
suppressMessages(library(here))

# ------------------------------------------------------------------------------
# Load the R environment containing the required R packages and TBMod functions
# The RData filename is based on the job number of the coordinating sbatch job
# ------------------------------------------------------------------------------

job_no <- Sys.getenv("RUN_NUMBER")      # Get job number from environment
country_code <- Sys.getenv("CC")        # Get country code from environment
rdata_filename <- paste0(job_no, "_env.RData")  # Construct RData filename
load(here("temp-files", job_no, "R-globalenvs", rdata_filename))      # Load the saved R environment

# Load all required packages for the pipeline (pkgs_to_load and lib_pkgs are assumed to be loaded from the environment)
suppressPackageStartupMessages(sapply(pkgs_to_load, lib_pkgs))

print("R environment loaded")
print("Loading R packages")

# ------------------------------------------------------------------------------
# Parse command line options for this script (start index, end index, wave number)
# ------------------------------------------------------------------------------

getopt_n <- getopt(
  matrix(
    c('start_index', 's', 1, 'integer',   # Start index (required)
      'end_index',   'e', 1, 'integer',   # End index (required)
      'wave_number', 'w', 1, 'integer'    # Wave number (required)
    ),
    byrow = TRUE,
    nrow = 3,
    ncol = 4
  )
)

start_idx <- getopt_n$start_index
end_idx   <- getopt_n$end_index
wave_n    <- getopt_n$wave_number

print(paste0("Run range: ", start_idx, " to ", end_idx))

# ------------------------------------------------------------------------------
# Execute the batched model runs
# ------------------------------------------------------------------------------

# Log the start of the batched model run
emulator.log(msg = paste0("\tModel batch run: ", start_idx, " to ", end_idx, " of ", nrow(points.to.run)))

# Run the models for the selected parameter range and wave
run.model.batch(points = points.to.run,
                wave = wave_n,
                res = results.list,
                start_idx = start_idx,
                end_idx = end_idx,
                j_id = job_no,
                cc = country_code)

print("End of HMER_pipeline3_runModel_batch.R script")

