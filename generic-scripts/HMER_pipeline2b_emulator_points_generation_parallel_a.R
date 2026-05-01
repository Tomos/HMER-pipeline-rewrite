# ------------------------------------------------------------------------------
# HMER Pipeline - Parallel Mode: Point Generation Script (subset)
# ------------------------------------------------------------------------------

suppressMessages(library(here))
suppressMessages(library(rlang))

# Load the R environment containing the appropriate R packages and TBMod functions
# The Rdata_filename is based on the job number of the coordinating sbatch job (run_AE_pip.sh)

job_no <- Sys.getenv("RUN_NUMBER")
rdata_filename <- paste0(job_no, "_env.RData")
load(here("temp-files", job_no, "R-globalenvs", rdata_filename))

suppressPackageStartupMessages(sapply(pkgs_to_load, lib_pkgs))

emulator.log(msg = "Start of HMER_pipeline2b_emulator_points_generation_parallel_a.R script")
emulator.log(msg = "\tR environment loaded")
emulator.log(msg = "\tR packages loaded")

country_code <- Sys.getenv("CC")

getopt_wave_n <- getopt(
  matrix(
    c('emulator_wave', 'w', 1, 'integer',
      'points_set', 's', 1, 'integer'
    ),
    byrow = TRUE,
    nrow = 2,
    ncol = 4
  )
)

i <- getopt_wave_n$emulator_wave 

ps <- getopt_wave_n$points_set
start_seed <- (ps * i) + 110
print(paste0("start_seed: ", start_seed))

set.seed(start_seed)

emulator.log(msg = paste("Proposing new points from emulators at wave ", i, ", in set ", ps))
# Point generation: most of the guts of this live in the generate_new_runs function now.

emulator.log(msg = "\tPoint generation")

points.to.run.subset <- NULL
points.to.run.subset <- generate_new_design(c(ems, emulators.list), n_points=100, z = em.targets, thin = FALSE, opts = list(points.factor=40))  

emulator.log(msg = "\tPoint generation done")
# Diagnostic to log if the emulators had to propose at implausibility higher than 3
#max_imp <- signif(max(nth_implausible(c(ems, emulators.list), new.points.subset, em.targets)), 4)
#emulator.log(msg = paste("Proposed points have implausibility no greater than", max_imp))
#emulator.log(msg = "Running the model for these new points.")

### SAVE new.points.subset subset
write.csv(points.to.run.subset, file = here("temp-files", job_no, "point-generation", paste0("pg_wave", i, "_set", ps, ".csv")), row.names = FALSE)
emulator.log(msg = paste("\tSaved generated point subset to ", here("temp-files", job_no, "point-generation", paste0("pg_wave", i, "_set", ps, ".csv"))))
emulator.log(msg = "End of HMER_pipeline2b_emulator_points_generation_parallel_a.R script")
