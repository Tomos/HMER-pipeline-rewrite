#!/bin/bash

#SBATCH --job-name=HMER_pipeline_step2a
#SBATCH --time=00:15:00
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=1
#SBATCH --chdir='.'
#SBATCH --output=./slurm-logs/placeholder/%x_%A.log
#SBATCH --account=eidf249
#SBATCH --qos=standard
#SBATCH --partition=standard
# #SBATCH --error=./slurm-logs/placeholder/%x_%A.error

# Conda environment setup (variables defined here, used in this script and injected into step scripts)
CONDA_SOURCE=""
CONDA_ENV=""
source ${CONDA_SOURCE}
conda activate ${CONDA_ENV}

# Set country:
CC=""
export CC
# Set input file:
INPUT_FILE=""
export INPUT_FILE
# Set targets file:
TARGETS_FILE=""
export TARGETS_FILE
# Set xml file:
XML_FILE=""
export XML_FILE
# Set wave number:
MAX_WAVES=
export MAX_WAVES
# Set run number:
RUN_NUMBER=
export RUN_NUMBER
# Set seeding:
SEEDING=
export SEEDING


Rscript temp-files/$RUN_NUMBER/temp-scripts/HMER_pipeline2a_prelim_initial_points_generation.R -c $CC -p $INPUT_FILE -t $TARGETS_FILE -x $XML_FILE



