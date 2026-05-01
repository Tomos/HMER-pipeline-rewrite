# ------------------------------------------------------------------------------
# AutoEmulate HMER Pipeline - File Combination Script
# Script to combine temporary RData and CSV files produced by parallel model runs
# in the AutoEmulate (HMER) pipeline for a given wave.
# ------------------------------------------------------------------------------

# Get the country code from the environment variable "CC"
country_code <- Sys.getenv("CC")

# Load the 'here' package for constructing file paths relative to the project root
suppressMessages(library(here))

# ------------------------------------------------------------------------------
# Load the R environment containing the required R packages and TBMod functions
# The RData filename is based on the job number of the coordinating sbatch job
# ------------------------------------------------------------------------------

# Get the job number from the environment variable "RUN_NUMBER"
job_no <- Sys.getenv("RUN_NUMBER")
rdata_filename <- paste0(job_no, "_env.RData")
# Load the saved R environment (contains results.list, pkgs_to_load, lib_pkgs, etc.)
load(here("temp-files", job_no, "R-globalenvs", rdata_filename))

# Load all required packages for the pipeline (pkgs_to_load and lib_pkgs are assumed to be loaded from the environment)
suppressPackageStartupMessages(sapply(pkgs_to_load, lib_pkgs))

emulator.log(msg = " ")
emulator.log(msg = "Start of HMER_pipeline4_combineFiles.R script")
emulator.log(msg = "\tR environment loaded")
emulator.log(msg = "\tR packages loaded")

# ------------------------------------------------------------------------------
# Parse command line options to get the wave number
# ------------------------------------------------------------------------------

opts <- getopt(
  matrix(
    c('wave_no', 'w', 1, 'integer'   # Wave number (required)
    ),
    byrow = TRUE,
    ncol = 4
  )
)

wave_n <- opts$wave_no

# ------------------------------------------------------------------------------
# Combine temporary CSV files for this wave into a single CSV file
# ------------------------------------------------------------------------------

# Location of the temporary CSV files to be combined
csv_loc <- here("temp-files", job_no, "output", paste0("temp_", job_no, "_", wave_n))

# List all CSV and RDS files in the temporary directory
csv_files <- list.files(path = csv_loc, pattern = "\\.csv$", full.names = TRUE)

# Initialize an empty list to store data frames from each CSV file
combined_df <- list()

emulator.log(msg = "\tCombining temporary files")
# Read and combine all CSV files into a single data frame
if (length(csv_files) > 0) {
  for(i in seq_along(csv_files)){
    focal_csv <- read.csv(csv_files[i])
    combined_df <- rbind(combined_df, focal_csv)
  }
}

# Store the combined results for this wave in the main results.list object
results.list[[(wave_n+1)]] <- combined_df

# Write the combined data frame as a new CSV file for this wave
output_file <- paste0(job_no, "_wave", wave_n, ".csv")
write_csv(combined_df, here("temp-files", job_no, "output", output_file))

save.image(file = here("temp-files", job_no, "R-globalenvs", rdata_filename))
emulator.log(msg = "\tSaved R environment")
emulator.log(msg = "\tCombined CSV written as CSV file")
emulator.log(msg = " ")
emulator.log(msg = "End of HMER_pipeline4_combineFiles.R script")
emulator.log(msg = " ")
