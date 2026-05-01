# TBMOD / HMER Slurm pipeline

This repository contains a **history matching with emulation (HMER)** style workflow for **TBMOD**, orchestrated on **Slurm**. The driver submits chained batch jobs (steps 1–5) and loops over **waves** until `MAX_WAVES` is reached or early stop is triggered.

Experimental or legacy material lives under `sandbox/` and is **not** described here.

## Layout (outside `sandbox/`)

| Path | Role |
|------|------|
| `GO.sh` | Main pipeline driver: parses flags, copies and patches step scripts, submits Slurm jobs, waits on dependencies, writes restart state. |
| `Pipeline_functions.sh` | Shared bash helpers: job-slot throttling (`check_max_jobs`), waiting on Slurm jobs, `sacct` validation, restart log CSV. |
| `generic-scripts/` | Templates copied per run into `temp-files/<job_id>/temp-scripts/`; shell wrappers call the numbered `HMER_pipeline*.R` scripts. |
| `countries/` | Per-country data, parameters, and XML (schemas included). Paths are wired from `GO.sh` into the step scripts via `sed`. |
| `HMERpipeline_pkg_ls.txt` | Short list of key R packages used by the pipeline (see **Requirements**). |
| `GO_backup.sh`, `GO_backup2.sh` | Older driver copies; use `GO.sh` unless you know you need a backup. |

## Requirements

- **Slurm** cluster access (`sbatch`, `squeue`, `sacct`, `sacctmgr` as used in `Pipeline_functions.sh`).
- **Conda** environment with R and pipeline dependencies. `GO.sh` currently points at site-specific paths, for example:

  - `CONDA_SOURCE`, `CONDA_ENV` (edit for your machine or module setup).
  - `#SBATCH` account, QoS, partition (must match your cluster policy).

- **R packages** (minimum set from `HMERpipeline_pkg_ls.txt`): `here`, `lhs`, `hmer`, `log4r`, `getopt`, `tbmoddev`, `dplyr`, `tidyverse`, `logger`. Your TBMOD / country setup may require more.

## Configure a run

1. Open `GO.sh` and set **country and file names** (e.g. `COUNTRY`, `I_FILE`, `T_FILE`, `X_FILE`, `MAX_WAVES`, `MIN_NHITS_PROP`).
2. Align **Slurm** and **Conda** settings with your site (`#SBATCH` headers near the top, `CONDA_SOURCE`, `CONDA_ENV`).
3. Ensure inputs live under `countries/<COUNTRY>/` consistently with those filenames.

On a fresh run, `GO.sh` creates:

- `temp-files/<SLURM_JOB_ID>/` — working copy of step scripts, restart files, outputs, point generation, diagnostics.
- `slurm-logs/<job_no>/` — per-step logs (paths are injected into the copied `#SBATCH` lines).

## Run

Submit the **driver** (it is itself a Slurm job):

```bash
sbatch GO.sh
```

Optional arguments (must pass through your submission wrapper if you use one):

| Flag | Meaning |
|------|--------|
| `--parallel-pg` | Parallel wave &gt; 0 point generation (`step2b_parallel_*`). |
| `--parallel-jobsize N` | Batch model runs: use `step3_batch.sh` with up to `N` runs per job instead of one job per run. |
| `--seeding` | Sets seeding mode (`SEEDING=TRUE`) in patched scripts. |
| `--equation` | Runs the optional equilibrium reparameterization step (`step2c` / `HMER_pipeline2c_equation.R`) when enabled in the driver. |
| `--restart` and `--last-jobid <id>` | Resume using existing `temp-files/<id>/`; both must be given together. |

## Pipeline steps (high level)

Each **wave** (after wave 0 setup) roughly follows:

1. **Step 1** — `HMER_pipeline1_functions.R`: load required R packages, parse country / CLI options, and set up shared paths and logging for the run.
2. **Step 2a** (wave 0 only) — `HMER_pipeline2a_prelim_initial_points_generation.R`: initial design; writes `restart-files/n-points.txt` (design size used later).
3. **Step 2b** (wave &gt; 0) — emulator-based new point generation: `HMER_pipeline2b_emulator_points_generation*.R` (single or parallel _a_ / _b_).
4. **Step 2c** (optional) — `HMER_pipeline2c_equation.R` if `--equation` is set.
5. **Step 3** — `HMER_pipeline3_runModel.R` or `HMER_pipeline3_runModel_batch.R`: TBMOD model runs for each proposed point.
6. **Step 4** — `HMER_pipeline4_combineFiles.R`: merge model outputs for the wave.
7. **Step 5** — `HMER_pipeline5_trainEmulators_diagnostics.R`: train emulators and diagnostics for the next wave.

The driver increments the wave counter and resets position so step 2b (or 2a only on a fresh tree) runs again until `MAX_WAVES` or early stop.

## Restart

Restarts rely on `temp-files/<job_no>/restart-files/restart-log.csv` and the rest of that tree. Use `--restart --last-jobid <job_no>` with the **same** `job_no` directory you want to continue.

## Notes

- **`Pipeline_functions.sh`** waits until jobs leave `squeue`, then checks **`sacct`** so failed or cancelled jobs do not silently advance the pipeline.
- **Job limits**: `check_max_jobs` backs off when your user is near `MaxSubmitJobs` for the chosen QoS.
- **`sandbox/`** contains alternate pipelines (e.g. `AE_*`, mining); it is not part of the supported layout above.

## License / citation

Add your institutional license and publication references here if you distribute the repo publicly.
