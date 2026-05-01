# ------------------------------------------------------------------------------
# HMER_pipeline2c_equation.R
# Loads points from temp-files/{job_no}/point-generation/{wave}/pg_wave{wave}.csv,
# adds cscal via transmission-at-equilibrium equation, writes
# pg_wave{wave}_modified.csv alongside, updates points.to.run in the global env,
# and saves RData for downstream steps (e.g. pipeline 3).
# ------------------------------------------------------------------------------

suppressMessages(library(here))
suppressMessages(library(rlang))

job_no <- Sys.getenv("RUN_NUMBER")
rdata_filename <- paste0(job_no, "_env.RData")
load(here("temp-files", job_no, "R-globalenvs", rdata_filename))

suppressPackageStartupMessages(sapply(pkgs_to_load, lib_pkgs))

emulator.log(msg = "Start of HMER_pipeline2c_equation.R script")
emulator.log(msg = "\tR environment loaded")
emulator.log(msg = "\tR packages loaded")

suppressMessages(library(tidyverse))

equation_fnc <- function(sp) {
  k1 <- sp$nonrec + sp$mu_nTB
  k2 <- sp$mu_sTB + sp$eta
  k3 <- sp$infnon + sp$infsub
  k4 <- sp$infnon
  k5 <- sp$subnon
  k6 <- sp$nonrec + sp$nonsub + sp$mu_nTB
  k11 <- sp$subclin
  k12 <- sp$clinsub + sp$mu_sTB + sp$eta
  k13 <- (((k4 * k2) / k3) + ((k5 * k12) / k11)) / (k6 - (k4 * k1) / k3)
  k14 <- k11 + k12 + k11 * k13

  reduced_inf <- sp$t
  HMER_val <- sp$HMER_val

  pnTB <- k11 * k13 / k14
  paTB <- k12 / k14
  psTB <- k11 / k14

  episode_dur <- 1 / (pnTB * k1 + psTB * k2)
  cscal <- HMER_val / ((episode_dur * (psTB + paTB * reduced_inf)))
  return(cscal)
}

add_cscal_to_df <- function(df) {
  cscal_vals <- equation_fnc(df)
  df$cscal <- cscal_vals
  return(df)
}

getopt_opts <- getopt(
  matrix(
    c("wave", "w", 1, "integer"),
    byrow = TRUE,
    nrow = 1,
    ncol = 4
  )
)

if (is.null(getopt_opts$wave)) {
  stop("Wave number required: use -w <wave_number>")
}

wave_no <- getopt_opts$wave

point_gen_dir <- here("temp-files", job_no, "point-generation", wave_no)
point_gen_in <- here(point_gen_dir, paste0("pg_wave", wave_no, ".csv"))
point_gen_out <- here(point_gen_dir, paste0("pg_wave", wave_no, "_modified.csv"))

if (!file.exists(point_gen_in)) {
  stop("Points file not found: ", point_gen_in)
}

emulator.log(msg = paste("\tLoading points from", point_gen_in))
points.to.run <- read.csv(point_gen_in, stringsAsFactors = FALSE, check.names = FALSE)

points.to.run <- add_cscal_to_df(points.to.run)

write.csv(points.to.run, file = point_gen_out, row.names = FALSE)
emulator.log(msg = paste("\tSaved points with cscal to", point_gen_out))

assign("points.to.run", points.to.run, envir = .GlobalEnv)

save.image(file = here("temp-files", job_no, "R-globalenvs", rdata_filename))
emulator.log(msg = "\tUpdated cscal in points.to.run in global env and saved R environment")
emulator.log(msg = "End of HMER_pipeline2c_equation.R script")
