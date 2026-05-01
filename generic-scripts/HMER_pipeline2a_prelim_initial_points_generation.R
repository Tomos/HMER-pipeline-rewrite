# ------------------------------------------------------------------------------
# AutoEmulate HMER Pipeline Pre-Run Script
# ------------------------------------------------------------------------------

# Load the 'here' package for constructing file paths relative to the project root
suppressMessages(library(here))

# ------------------------------------------------------------------------------
# Load the R environment containing the required R packages and TBMod functions
# The RData filename is based on the job number of the coordinating sbatch job
# (the GO script sets the RUN_NUMBER environment variable)
# ------------------------------------------------------------------------------
job_no <- Sys.getenv("RUN_NUMBER")  # Get job number from environment
rdata_filename <- paste0(job_no, "_env.RData")  # Construct RData filename
load(here("temp-files", job_no, "R-globalenvs", rdata_filename))      # Load the saved R environment

# Load all required packages for the pipeline (pkgs_to_load and lib_pkgs are assumed to be loaded from the environment)
suppressPackageStartupMessages(sapply(pkgs_to_load, lib_pkgs))

# ------------------------------------------------------------------------------
# Parse command line options using getopt
# Each option is specified with its long name, short flag, and whether it is required,
# and its type (character, integer, double)
# ------------------------------------------------------------------------------
opts <- getopt(
  matrix(
    c('country', 'c', 1, 'character',      # Country code (required)
      'parameters', 'p', 2, 'character',   # Parameter file (required; asserted below)
      'targets', 't', 2, 'character',      # Target file (required; asserted below)
      'xml', 'x', 2, 'character',          # XML input file (required; asserted below)
      'seek_percent', 's', 2, 'double',    # Seek percent (optional)
      'min_fits', 'm', 2, 'integer',       # Minimum fits (optional)
      'mine_trigger', 'f', 2, 'double'     # Mine trigger (optional)
    ),
    byrow = TRUE,
    ncol = 4
  )
)

emulator.log(msg = "Start of HMER_pipeline_prelim_and_initial_points_generation.R script")
emulator.log(msg = "\tR environment loaded")
emulator.log(msg = "\tR packages loaded")


# ------------------------------------------------------------------------------
# Determine file paths for targets, parameters, and XML input
# These must be supplied on the command line (-t, -p, -x); there are no defaults.
# ------------------------------------------------------------------------------

assertthat::assert_that(
    !is.null(opts$targets) && nzchar(opts$targets),
    msg = "You must provide a targets file: -t or --targets <filename> (relative to countries/<country>/parameters/)."
)
assertthat::assert_that(
    !is.null(opts$parameters) && nzchar(opts$parameters),
    msg = "You must provide a parameters file: -p or --parameters <filename> (relative to countries/<country>/parameters/)."
)
assertthat::assert_that(
    !is.null(opts$xml) && nzchar(opts$xml),
    msg = "You must provide an XML input file: -x or --xml <filename> (under countries/<country>/xml/ or as used by set.paths)."
)

tfile <- opts$targets
pfile <- opts$parameters
xfile <- opts$xml

# Set up paths for the current run (function set.paths is assumed to be loaded)
paths <- set.paths(
 countrycode = opts$country,
 xml = xfile,
 parameters = pfile,
 targets = tfile
)

# ------------------------------------------------------------------------------
# Read parameter and target data for use in emulation
# - param.data: varying parameters (choose == TRUE)
# - ranges: named list of min/max for each parameter
# - target.data: targets with err != -1
# - target.bounds: named list of lo/hi for each target
# If reading fails, log a fatal error and stop execution
# ------------------------------------------------------------------------------

# Read and subset parameter data for varying parameters
param.path <- here("countries", opts$country, "parameters", pfile)
assertthat::assert_that(file.exists(param.path), msg = paste0("Parameter file does not exist: ", param.path))
param.data <- read.csv(param.path, stringsAsFactors = FALSE, fileEncoding = "UTF-8-BOM", header = TRUE)
param.data <- subset(param.data, choose == TRUE)
# Create named list of parameter ranges (min, max)
em.ranges <- setNames(
purrr::map(1:nrow(param.data), ~c(param.data[.,'min'], param.data[.,'max'])),
param.data$unique.name
)

# Read and subset target data (exclude err == -1)
target.path <- here("countries", opts$country, "parameters", tfile)
assertthat::assert_that(file.exists(target.path), msg = paste0("Target file does not exist: ", target.path))
target.data <- read.csv(target.path, stringsAsFactors = FALSE, fileEncoding = "UTF-8-BOM", header = TRUE)
target.data <- subset(target.data, err != -1)
# Create named list of target bounds (lo, hi), named by target name and year
target.bounds <- setNames(
purrr::map(1:nrow(target.data), ~c(target.data[.,'lo'], target.data[.,'hi'])),
paste0(target.data[,'name'], target.data[,'year'])
)
em.targets <- target.bounds
# ------------------------------------------------------------------------------
# Calculate the number of points for the initial Latin Hypercube Sample (LHS)
# n_points: rounded up to the next 100, at least 20 per parameter
# em.ranges: parameter ranges for emulation
# target.bounds: target bounds for emulation
# ------------------------------------------------------------------------------

n_input_params <- nrow(param.data)
n_targets <- nrow(target.data)

n_points <- ceiling((20 * length(em.ranges))/100) * 100
emulator.log(msg = paste0("\tNumber of points generated in each round of emulation (after initial wave): ", n_points))

# Write the number of points to a file for reference
writeLines(as.character(n_points), here("temp-files", job_no, "restart-files", "n-points.txt"))

# ------------------------------------------------------------------------------
# Generate points.to.run for the first model runs using maximin LHS
# - points.to.run: data frame of parameter sets to run
# - results.list, emulators.list, targets.list: initialized for later use
# The actual model run is commented out for now
# ------------------------------------------------------------------------------

# First runs: generate an LHS and run the model for the first time.
results.list <- list()   # To store model results
emulators.list <- c()    # To store emulator objects (if used)
targets.list <- c()      # To store target information (if used)

# Generate points.to.run using maximin LHS, scaled to parameter ranges
emulator.log(msg = "\tGenerating points.to.run")
points.to.run <- setNames(data.frame(t(apply(lhs::maximinLHS(5*n_points/4, length(em.ranges)), 1, function(x) {
purrr::map_dbl(em.ranges, ~.[1]) + x * purrr::map_dbl(em.ranges, diff)
}))), names(em.ranges))

n.points.to.run <- nrow(points.to.run)
emulator.log(msg = paste0("\tFinished generating points.to.run: ", n.points.to.run, " points (initial wave uses 5*n_points/4)"))
#print(points.to.run)

# ------------------------------------------------------------------------------
# Seeding: If SEEDING is TRUE, seed points.to.run with full fit
# ------------------------------------------------------------------------------
SEEDING <- Sys.getenv("SEEDING")
emulator.log(msg = paste0("\tSEEDING environment variable: ", SEEDING))

if (toupper(SEEDING) == "TRUE") {
    emulator.log(msg = "\tSEEDING is TRUE: attempting to seed points.to.run with full fit")
    # Load in the csv with the full fit parameters (used in seeding below):
    full_fit_csv <- list.files(here("full-hand-fits", opts$country), pattern = "\\.csv$", full.names = TRUE)
    assertthat::assert_that(length(full_fit_csv) == 1, msg = paste0("There must be exactly one csv file in the directory: ", here("full-hand-fits", opts$country)))
    full_fits <- read.csv(full_fit_csv[1])
    print(full_fits)
    n_full_fits <- nrow(full_fits)

    emulator.log(msg = "\tSeeding the points.to.run with full fits")

    # Seed the points.to.run with the full hand fit:
    print(noquote("points.to.run pre-seeding: ")) 
    print(head(points.to.run))
    print(noquote("full_fits: "))
    print(full_fits)
    full_fit_params <- full_fits[,3:(n_input_params+2)]
    print(noquote("full_fit_params: "))
    print(full_fit_params)
    common <- intersect(names(points.to.run), names(full_fit_params))
    points.to.run[1, common] <- full_fit_params[1, common]
    print(noquote("points.to.run post-seeding"))
    print(head(points.to.run))

} else {

    emulator.log(msg = "\tSEEDING is FALSE: not seeding points.to.run with full fit")
    
}

# ------------------------------------------------------------------------------
# Save the current R environment for reproducibility and checkpointing
# ------------------------------------------------------------------------------

# Save the points.to.run to point-generation/job_no/0 directory
point_gen_dir <- here("temp-files", job_no, "point-generation", "0")
point_gen_file <- here(point_gen_dir, paste0("pg_wave0.csv"))
write.csv(points.to.run, file = point_gen_file, row.names = FALSE)
emulator.log(msg = paste("\tSaved points.to.run to", point_gen_file))

save.image(file = here("temp-files", job_no, "R-globalenvs", rdata_filename))
emulator.log(msg = "\tSaved R environment")
emulator.log(msg = "End of HMER_pipeline_prelim_and_initial_points_generation.R script")
emulator.log(msg = " ")
emulator.log(msg = "Start of running the multiple iterations of HMER_pipeline_ModelRuns.R script, each with one or a subset of the initial parameter sets")
emulator.log(msg = " ")
