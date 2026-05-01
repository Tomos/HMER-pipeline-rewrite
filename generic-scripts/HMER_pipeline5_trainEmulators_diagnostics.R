# ------------------------------------------------------------------------------
# AutoEmulate HMER Pipeline - Parallel Mode: Emulator Training Script
# ------------------------------------------------------------------------------

suppressMessages(library(here))
suppressMessages(library(rlang))

#c_stack <- system("ulimit -s", intern = TRUE)
#print(paste0("C stack size: ", c_stack))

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
i <- i + 1

emulator.log(msg = paste0("\tWave ", (i-1), " starting"))
# Sets up the ranges: if first wave, then use the ranges. If not, then find the minimum enclosing hyperrectangle of the current runs (plus/minus 5%)

if (i > 0) {
  emulator.log(msg = paste0("\tem.ranges updated"))
  em.ranges <- setNames(purrr::map(names(em.ranges), ~c(max(em.ranges[[.]][1], min(results.list[[i]][,.]) - 0.05 * diff(range(results.list[[i]][,.]))), min(em.ranges[[.]][2], max(results.list[[i]][,.]) + 0.05 * diff(range(results.list[[i]][,.]))))), names(em.ranges))
} else {
  stop(
    "This parallel emulator-training script must not run for wave 0; use the prelim / initial-points path instead.",
    call. = FALSE
  )
}


# Save the ranges
saveRDS(em.ranges, here("temp-files", job_no, "diagnostics", paste0("wave_", (i-1) , "_ranges.rds")))

# Sample points and train the emulators
emulator.log(msg = paste0("\tTraining emulators"))

## This tries to include some full fit points, if they exist, in the training set (but not too many!)
all_hits <- c(which(apply(results.list[[i]], 1, in.bounds, target.bounds) == length(target.bounds)), use.names = FALSE)
# If there are any full fit points, then sample half of them
if(length(all_hits) > 0){
    all_hits <- sample(all_hits, ceiling(length(all_hits)/2))
}

# The threshold for the number of full fit points to sample
# em.ranges is the ranges of the emulators
# n_points is the number of points to sample
# The threshold is 5x the number of emulators or 25% of the number of points to sample
all_hits_threshold <- max(length(em.ranges)*5, ceiling(n_points/4))
# If there are more than the threshold for the number of full fit points, then sample the threshold number of them
if(length(all_hits) > all_hits_threshold){
    all_hits <- all_hits[sample(length(all_hits), all_hits_threshold)]
}

# The threshold for the number of non-full fit points to sample
# em.ranges is the ranges of the emulators
# n_points is the number of points to sample
# The threshold is 10x the number of emulators or 50% of the number of points to sample
non_hits_threshold <- max(length(em.ranges)*10, ceiling(n_points/2))

if(length(all_hits) > 0){
    samp <- sample((1:nrow(results.list[[i]]))[-all_hits], non_hits_threshold-length(all_hits))
}else{
    samp <- sample(1:nrow(results.list[[i]]), non_hits_threshold)
}
# Full hits and samp used to create the training set
train <- results.list[[i]][c(all_hits, samp),]
# Those points not in the training set are used for validation
valid <- results.list[[i]][-c(all_hits, samp),]

# Train the emulators using train as the dataset
ems <- emulator_from_data(train, names(em.targets), em.ranges)

# Debugging flag: if there's an emulator with no dependence on parameters, then something has likely gone weird (but might not have)
if (any(purrr::map_dbl(ems, ~length(.$basis_f)) == 1)) {
  emulator.log("WARN", "One or more trained emulators have no dependence on parameters. This could be due to anomalous model points.")
}


# Diagnostics
emulator.log(msg = paste("\tWave ", (i-1), " emulators trained. Performing diagnostics before diagnostic_pass()."))

for(k in seq_along(ems)){
  focal.target.name <- paste0(as.character(names(ems[k])), "_validationDiagnostics_preDP_wave",(i-1), ".png")
  print(focal.target.name)
  tryCatch({
    png(here("temp-files", job_no, "diagnostics", (i-1), focal.target.name), width = 20, height = 15, pointsize = 12, units = "in", res = 300)
    vd1 <- validation_diagnostics(ems[[k]], validation = valid, targets = em.targets, plt = TRUE)
    dev.off()
    print(paste0("Generated validation plot before diagnostic_pass() ", focal.target.name))
  }, error = function(e) {
    if (inherits(dev.cur(), "integer") && dev.cur() > 1) dev.off()
    emulator.log("WARN", paste0("Validation plot skipped (", focal.target.name, "): ", conditionMessage(e)))
  })
}


ems <- diagnostic_pass(ems, em.targets, valid, check_output = FALSE, verbose = interactive(), allow.zero=TRUE)

emulator.log(msg = paste("\tPerforming diagnostics after diagnostic_pass()."))

for(k in seq_along(ems)){
  focal.target.name <- paste0(as.character(names(ems[k])), "_validationDiagnostics_postDP_wave",(i-1), ".png")
  print(focal.target.name)
  tryCatch({
    png(here("temp-files", job_no, "diagnostics", (i-1), focal.target.name), width = 20, height = 15, pointsize = 12, units = "in", res = 300)
    vd1 <- validation_diagnostics(ems[[k]], validation = valid, targets = em.targets, plt = TRUE)
    dev.off()
    print(paste0("Generated validation plot after diagnostic_pass() ", focal.target.name))
  }, error = function(e) {
    if (inherits(dev.cur(), "integer") && dev.cur() > 1) dev.off()
    emulator.log("WARN", paste0("Validation plot skipped (", focal.target.name, "): ", conditionMessage(e)))
  })
}

emulator.log(msg = "\tChecking if calibration can terminate (if emulators are certain) and calculating proportion of previous points that are acceptable")
# This comes into play later, where we terminate early if the emulators are as certain as they're going to get
uncertainty.products <- purrr::map_dbl(ems, ~6*sqrt(.$u_sigma^2 + diff(em.targets[[.$output_name]])^2/36)/diff(em.targets[[.$output_name]]))
emulator.log(msg = paste("\tEmulator diagnostics complete.", length(ems), "targets will be matched to at this wave."))
# Helpful to look at what proportion of previous points are viewed as acceptable at this wave
accept.rate <- sum(nth_implausible(ems, results.list[[i]], em.targets, cutoff = 3))/nrow(results.list[[i]])
emulator.log(msg = paste("\tEstimated acceptance rate for wave", i, "emulators considering wave", i-1, "points is", signif(accept.rate, 5)))
emulator.log(msg = paste("\tEmulator training complete. Point generation will be performed in parallel by step6b jobs."))


emulator.log(msg = noquote(paste0("Performing diagnostics on wave: ", i)))

n_targets_total <- length(em.targets)

# Convert initial points to long format
init_long <- points.to.run %>%
  mutate(point_id = row_number()) %>%
  pivot_longer(-point_id, names_to = "parameter", values_to = "value")

# Convert ranges to data frame
range_df <- tibble(
  parameter = names(em.ranges),
  min = sapply(em.ranges, `[`, 1),
  max = sapply(em.ranges, `[`, 2)
)

plot_data <- init_long %>%
  left_join(range_df, by = "parameter")

initial_points_input_ranges <- ggplot(plot_data, aes(x = parameter, y = value)) +
                                          geom_point(alpha = 0.5, color = "blue") +
                                          geom_errorbar(aes(ymin = min, ymax = max), width = 0.2, color = "red") +
                                          theme_minimal() +
                                          theme(axis.text.x = element_text(angle = 45, hjust = 1)) +
                                          labs(
                                            title = "Initial Points from LHC vs Parameter Ranges",
                                            x = "Parameter",
                                            y = "Value"
                                          )


# List of output CSVs
output_csv_filenames <- list.files(here("temp-files", job_no, "output"), pattern = "\\.csv$", full.names = FALSE)
prefix_indices <- (sub("_.*", "", output_csv_filenames) == job_no)
output_csv_filenames <- output_csv_filenames[prefix_indices]

# Empty objects
total_csv_output <- list()
by_output_summary <- list()

wave_seq <- 0:(length(output_csv_filenames)-1)


for(k in wave_seq){
  #k <- 1
  # CSV files including the parameter values that the model ran, target values, and the number of targets that were hit
  focal_csv <- read.csv(here("temp-files", job_no, "output", paste0(job_no, "_wave", k, ".csv")), header = TRUE)
  focal_csv_targets <- focal_csv[,colnames(focal_csv) %in% names(em.targets)]
  target_names <- colnames(focal_csv_targets)
  
  for(j in 1:ncol(focal_csv_targets)){
    #j <- 1
    focal_target_name <- target_names[j]
    focal_csv_targets_values <- focal_csv_targets[,colnames(focal_csv_targets) %in% focal_target_name]
    target_lower <- min(em.targets[[focal_target_name]])
    target_upper <- max(em.targets[[focal_target_name]])
    n_under_taget <- length(which(focal_csv_targets_values < target_lower))
    n_over_target <- length(which(focal_csv_targets_values > target_upper))
    n_within_target <- length(which(focal_csv_targets_values > target_lower & focal_csv_targets_values < target_upper))
    line_item <- data.frame(target = as.character(focal_target_name) ,
                            wave = as.numeric(k),
                            below = as.numeric(n_under_taget), 
                            fit = as.numeric(n_within_target), 
                            above = as.numeric(n_over_target)
    )
    by_output_summary <- rbind(by_output_summary, line_item)
  }
}

emulator.log(msg = paste0("Writing the by_output_summary.csv"))
write.csv(by_output_summary, here("temp-files", job_no, "diagnostics", (i-1), "by_output_summary.csv"))

# Create the reshaped dataframe
by_output_summary_all <- by_output_summary %>%
  mutate(wave = paste0("wave", wave)) %>%  # Make wave labels like "wave1", "wave2", etc.
  select(target, wave, fit) %>%
  pivot_wider(
    names_from = wave,
    values_from = fit,
    values_fill = NA  # Optional: fill missing combinations with NA
  )

emulator.log(msg = paste0("Writing the by_output_summary_all.csv"))
write.csv(by_output_summary_all, here("temp-files", job_no, "diagnostics", (i-1), "by_output_summary_all.csv"))

# Empty dataframe
by_run_summary_all <- data.frame(number = as.numeric(seq(0,length(em.targets))))


for(k in wave_seq){
  #k <- 1
  # CSV files including the parameter values that the model ran, target values, and the number of targets that were hit
  focal_csv <- read.csv(here("temp-files", job_no, "output", paste0(job_no, "_wave", k, ".csv")), header = TRUE)
  focal_csv_no_target_hits <- focal_csv[,!(colnames(focal_csv) %in% paste0(names(em.targets),"hit"))]
  focal_csv_no_target_hits$wave <- k
  total_csv_output <- rbind(total_csv_output, focal_csv_no_target_hits)
  focal_csv_target_hits <- focal_csv[,colnames(focal_csv) %in% paste0(names(em.targets),"hit")]
  focal_hits <- rowSums(focal_csv_target_hits)
  # Your input: a vector of counts (e.g., 0, 1, 2, ..., 11)
  hit_counts <- as.integer(unlist(focal_hits))  # just to be safe
  # Define full range of bins (0 to 11)
  bins <- 0:n_targets_total
  # Count frequency with all levels included
  hit_summary <- table(factor(hit_counts, levels = bins))
  # Convert to data frame
  hit_summary_df <- as.data.frame(hit_summary)
  colnames(hit_summary_df) <- c("Targets_Hit", "Frequency")
  
  by_run_summary_all <- cbind(by_run_summary_all, hit_summary_df$Frequency)
  
}

emulator.log(msg = paste0("Writing the by_run_summary_all.csv"))
colnames(by_run_summary_all)[2:ncol(by_run_summary_all)] <- paste0("wave_", wave_seq)
write.csv(by_run_summary_all, here("temp-files", job_no, "diagnostics", (i-1), "by_run_summary_all.csv"))


total_csv_output <- as.data.frame(total_csv_output[, !(colnames(total_csv_output) %in% "nhits")]) 
wave_list <- split(total_csv_output, total_csv_output$wave) 
names(wave_list) <- NULL 
wave_list_subset1 <- wave_list[c(1, i)]

# Simulation plot 
max_target_value <- max(unlist(em.targets)) 
sim_plot <- simulator_plot(wave_list_subset1, z = em.targets
                           #, wave_numbers = c(1, i) , zero_in = FALSE
                           ) 
sim_plot <- sim_plot + 
	theme_bw() + 
	xlab("Target names") + 
	ylab("Value") + 
	theme(axis.text.x = element_text(angle = 45, hjust = 1))  
#	scale_color_manual(name = "Wave", 
#			   labels = c("0" = 1, "1" = i),    
#			   values = c("0" = "yellow", "1" = "purple3"))
    
ggsave(filename = here("temp-files", job_no, "diagnostics", (i-1), paste0("simulation_plot1_wave", i, ".png")), 
       plot = sim_plot, 
       units = "in",
       width = 10, 
       height = 5, 
       dpi = 300)

emulator.log(msg = paste0("Created the simulation_plot1_wave", i, ".png"))

sim_plot <- sim_plot +
        ylim(0, max_target_value) 

ggsave(filename = here("temp-files", job_no, "diagnostics", (i-1), paste0("simulation_plot2_wave", i, ".png")),
       plot = sim_plot,
       units = "in",
       width = 10,
       height = 5,
       dpi = 300)

emulator.log(msg = paste0("Created the simulation_plot2_wave", i, ".png"))

# Wave points plot 
wp_plot <- wave_points(wave_list_subset1, names(em.ranges)) 
#wp_plot <- wp_plot + scale_color_discrete(name = "Wave", 
#					  labels = c("0" = 1, "1" = i), 
#					  values = c("0" = "yellow", "1" = "purple3")) + 
#		     scale_fill_discrete(name = "Wave",
#		                         labels = c("0" = 1, "1" = i), 
#					 values = c("0" = "yellow", "1" = "purple3"))
ggsave(filename = here("temp-files", job_no, "diagnostics", (i-1), paste0("wave_points_wave", i, ".png")), 
       plot = wp_plot, 
       units = "in", 
       width = 30, 
       height = 15, 
       dpi = 300)

emulator.log(msg = paste0("Created the wave_points_wave", i, ".png"))


# Space removed 
sr_plot <- space_removed(ems = ems, targets = em.targets)
ggsave(filename = here("temp-files", job_no, "diagnostics", (i-1), paste0("space_removed_", i, ".png")), 
       plot = sr_plot, 
       units = "in", 
       width = 30, 
       height = 15, 
       dpi = 300)

emulator.log(msg = paste0("Created the space_removed_", i, ".png"))


save.image(file = here("temp-files", job_no, "R-globalenvs", rdata_filename))
emulator.log(msg = "\tSaved R environment")
emulator.log(msg = "End of HMER_pipeline2b_emulator_points_generation.R script")
