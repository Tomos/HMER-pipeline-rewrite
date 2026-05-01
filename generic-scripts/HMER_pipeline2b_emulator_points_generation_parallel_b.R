# ------------------------------------------------------------------------------
# AutoEmulate HMER Pipeline - Parallel Mode: Combine & Sample Points Script
# ------------------------------------------------------------------------------

suppressMessages(library(here))
suppressMessages(library(rlang))

# Load the R environment containing the appropriate R packages and TBMod functions
# The Rdata_filename is based on the job number of the coordinating sbatch job (run_AE_pip.sh)

job_no <- Sys.getenv("RUN_NUMBER")
rdata_filename <- paste0(job_no, "_env.RData")
load(here("temp-files", job_no, "R-globalenvs", rdata_filename))

suppressPackageStartupMessages(sapply(pkgs_to_load, lib_pkgs))

emulator.log(msg = "Start of HMER_pipeline2b_emulator_points_generation_parallel_b.R script")
emulator.log(msg = "\tR environment loaded")
emulator.log(msg = "\tR packages loaded")

country_code <- Sys.getenv("CC")

getopt_wave_n <- getopt(
  matrix(
    c('emulator_wave', 'w', 1, 'integer'
    ),
    byrow = TRUE,
    nrow = 1,
    ncol = 4
  )
)

i <- getopt_wave_n$emulator_wave

emulator.log(msg = paste0("\tCombining point subsets for wave ", i))

string_search <- paste0("pg_wave", i, ".*\\.csv$")

csv_path <- here("temp-files", job_no, "point-generation")

csv_files <- list.files(path = csv_path, pattern = string_search, full.names = TRUE) 
emulator.log(msg = paste("\tFound", length(csv_files), "point subset files to combine"))

all_points <- NULL

for(j in 1:length(csv_files)){
   focal_file <- csv_files[j]
   focal_csv <- read.csv(file = focal_file)
   if (is.null(all_points)) {
     all_points <- focal_csv
   } else {
     all_points <- rbind(all_points, focal_csv)
   }
}

emulator.log(msg = paste("\tCombined", nrow(all_points), "points from", length(csv_files), "subset files"))

new.points <- NULL
n_available <- nrow(all_points)
### COULD PROBABLY BE CHANGED TO AN ASSERTION STATEMENT
emulator.log(msg = paste0("\tSampling final points using maximin sampling (attempting to sample ", n_points, " points, of ", n_available, " available)"))
n_to_sample <- min(n_points, n_available)
if (n_to_sample < n_points) {
  emulator.log(msg = paste("\tOnly", n_available, "candidate points available; sampling", n_to_sample, "instead of requested", n_points))
}
###
new.points <- maximin_sample(all_points, n_to_sample)

emulator.log(msg = paste("\tSampled", nrow(new.points), "final points from", nrow(all_points), "candidate points"))

# Diagnostic to log if the emulators had to propose at implausibility higher than 3
max_imp <- signif(max(nth_implausible(c(ems, emulators.list), new.points, em.targets)), 4)
emulator.log(msg = paste("\tProposed points have implausibility no greater than", max_imp))
emulator.log(msg = "\tPoint combination and sampling complete")

save.image(file = here("temp-files", job_no, "R-globalenvs", rdata_filename))
emulator.log(msg = "\tSaved R environment")
emulator.log(msg = "End of HMER_pipeline2b_emulator_points_generation_parallel_b.R script")
