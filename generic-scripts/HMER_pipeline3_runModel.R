# ------------------------------------------------------------------------------
# AE_runModel.R
# Script to run a single model evaluation for the AutoEmulate (HMER) pipeline.
# Loads the appropriate R environment, parses command line arguments for run/wave,
# and executes the model for the specified parameter set.
# ------------------------------------------------------------------------------

print("Starting HMER_pipeline3_runModel.R script")

# Load the 'here' package for constructing file paths relative to the project root
suppressMessages(library(here))

# ------------------------------------------------------------------------------
# Load the R environment containing the required R packages and TBMod functions
# The RData filename is based on the job number of the coordinating sbatch job

# ------------------------------------------------------------------------------

job_no <- Sys.getenv("RUN_NUMBER")      # Get job number from environment
country_code <- Sys.getenv("CC")       # Get country code from environment
rdata_filename <- paste0(job_no, "_env.RData")  # Construct RData filename
load(here("temp-files", job_no, "R-globalenvs", rdata_filename))      # Load the saved R environment

# Load all required packages for the pipeline (pkgs_to_load and lib_pkgs are assumed to be loaded from the environment)
suppressPackageStartupMessages(sapply(pkgs_to_load, lib_pkgs))

print("R environment loaded")
print("Loading R packages")


# ------------------------------------------------------------------------------
# Parse command line options for this script (run number and wave number)
# ------------------------------------------------------------------------------

getopt_n <- getopt(
  matrix(
    c('run_number', 'r', 1, 'integer',     # Run number (required)
      'wave_number', 'w', 1, 'integer'     # Wave number (required)
    ),
    byrow = TRUE,
    nrow = 2,
    ncol = 4
  )
)

run_n <- getopt_n$run_number    # Extract run number from command line options
wave_n <- getopt_n$wave_number  # Extract wave number from command line options

print(paste0("Run number: ", run_n))

# ------------------------------------------------------------------------------
# Select the parameter set for this run and execute the model
# ------------------------------------------------------------------------------

# Log the start of the model run
emulator.log(msg = paste0("\tModel run: ", run_n, " of ", nrow(points.to.run)))

# Select the parameter set for this run from points.to.run
focal.points.to.run <- points.to.run[run_n,]

# Run the model for the selected parameter set and wave
run.model(points = focal.points.to.run, 
	  wave = wave_n, 
	  res = results.list, 
    param_i = run_n, 
	  j_id = job_no, 
	  cc = country_code)

print("End of HMER_pipeline3_runModel.R script")
