# ------------------------------------------------------------------------------
# HMER Pipeline - Linear Emulator Training Script
# ------------------------------------------------------------------------------

suppressMessages(library(here))
suppressMessages(library(rlang))

# Load the R environment containing the appropriate R packages and TBMod functions
# The Rdata_filename is based on the job number of the coordinating sbatch job (run_AE_pip.sh)

job_no <- Sys.getenv("RUN_NUMBER")
rdata_filename <- paste0(job_no, "_env.RData")
load(here("temp-files", job_no, "R-globalenvs", rdata_filename))

suppressPackageStartupMessages(sapply(pkgs_to_load, lib_pkgs))

emulator.log(msg = "Start of HMER_pipeline2b_emulator_points_generation.R script")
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

emulator.log(msg = "\tEmulator points generation")
points.to.run <- generate_new_design(c(ems, emulators.list), n_points=n_points, z = em.targets, opts = list(points.factor = 40))

# Only seed the points.to.run with the full_fits if SEEDING is TRUE
# (SEEDING was already checked at the beginning of the script)
if (SEEDING == "TRUE") {
  print("points.to.run pre-seeding")
  print(head(points.to.run))
  common <- intersect(names(points.to.run), names(full_fit_params))
  points.to.run[1, common] <- full_fit_params[1, common]
  print("points.to.run post-seeding")
  print(head(points.to.run))
} else {
  print("Seeding is disabled (SEEDING != TRUE); skipping seeding of points.to.run")
}

# Save the generated points to temp-files/job_no/point-generation/wave_no directory (new structure)
point_gen_dir <- here("temp-files", job_no, "point-generation", i)
point_gen_file <- here(point_gen_dir, paste0("pg_wave", i, ".csv"))
write.csv(points.to.run, file = point_gen_file, row.names = FALSE)
emulator.log(msg = paste("\tSaved generated points to", point_gen_file))

# Diagnostic to log if the emulators had to propose at implausibility higher than 3
max_imp <- signif(max(nth_implausible(c(ems, emulators.list), points.to.run, em.targets)), 4)
emulator.log(msg = paste("\tProposed points have implausibility no greater than", max_imp))

save.image(file = here("temp-files", job_no, "R-globalenvs", rdata_filename))
emulator.log(msg = "\tSaved R environment")
emulator.log(msg = "End of HMER_pipeline2b_emulator_points_generation.R script")