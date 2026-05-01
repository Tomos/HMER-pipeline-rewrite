#!/bin/bash

#SBATCH --job-name=HMERpipeline
#SBATCH --output=./slurm-logs/%x_%A.log
#SBATCH --time=10:00:00
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=1
#SBATCH --chdir='.'
#SBATCH --account=eidf249
#SBATCH --qos=standard
#SBATCH --partition=standard
# (If you change qos/partition in the script, set the same here so the driver job matches.)

# Load helpers from the same directory as this script (not from $PWD — sbatch cwd may differ).
source "Pipeline_functions.sh"

# Conda environment setup (variables defined here, used in this script and injected into step scripts)
CONDA_SOURCE="/work/eidf249/eidf249/shared/anaconda3/etc/profile.d/conda.sh"
CONDA_ENV="tbmod_3.7.7.5_tomos"
source ${CONDA_SOURCE}
conda activate ${CONDA_ENV}

echo "Initiating HMER pipeline"

# Parameters for the user to specify
# Set country:
COUNTRY=IDN
# Set input file:
I_FILE="IDN_input_WHO_RR_newRR_LTFU.csv"
# Set targets file:
T_FILE="IDN_targets_2024.csv"
# Set xml file:
X_FILE="IDN_WHO_RR_newRR_LTFU.xml"
# Set wave number:
MAX_WAVES=30

# User-specified minimum proportion for nhits (e.g., 0.8 for 80%)
MIN_NHITS_PROP=0.05

# Set the account name, qos, and partition
account_name="eidf249"
qos="standard"
partition="standard"   # Must match chosen QoS (see table above)
buffer=10

# Default values
RESTART="no"
LAST_JOBID=""
PARALLEL_PG="no"
SEEDING="FALSE"   # Default value for seeding
PARALLEL_JOB_SIZE=""  # Default: no batching for model runs
EQUATION="no"         # Default: skip transmission-at-equilibrium equation step

# Parse custom flags
while [ $# -gt 0 ]; do
    case "$1" in
        # the --restart flag indicates that you would like to restart the pipeline
        --restart)
	    # If provided, this sets RESTART to "yes"
            RESTART="yes"
            ;;
	# the --last-jobid must be followed by an argument, which is the job ID of the pipeline run you would like to restart
        --last-jobid)
            if [ "$RESTART" = "yes" ]; then  # Ensure --restart was provided before --last-jobid
                shift
                if [ -n "$1" ]; then  # Ensure that a job ID follows --last-jobid
                    LAST_JOBID="$1"
                else
                    echo "Error: --last-jobid provided without a job ID."
                    exit 1
                fi
            else
                echo "Error: --last-jobid can only be used if --restart is provided first."
                exit 1
            fi
            ;;
	# the --parallel-pg flag indicates whether you would like to run point generation in parallel, default is to run point generation linearly
        --parallel-pg)
	      PARALLEL_PG="yes"
	      ;;
        # the --seeding flag sets SEEDING to TRUE
        --seeding)
              SEEDING="TRUE"
              ;;
        --parallel-jobsize)
              shift
              if [ -n "$1" ] && [[ "$1" =~ ^[0-9]+$ ]]; then
                  PARALLEL_JOB_SIZE="$1"
              else
                  echo "Error: --parallel-jobsize must be followed by a positive integer."
                  exit 1
              fi
              ;;
        # the --equation flag runs transmission-at-equilibrium equation step between step6 and step7
        --equation)
              EQUATION="yes"
              ;;
        *)
            echo "Invalid option $1"
            exit 1
            ;;
    esac
    shift
done

# Check that SEEDING is either TRUE or FALSE
if [ "$SEEDING" != "TRUE" ] && [ "$SEEDING" != "FALSE" ]; then
    echo "Error: SEEDING must be either TRUE or FALSE. Current value: $SEEDING"
    exit 1
fi

# Check if both --restart and --last-jobid have been properly set or neither is set
if ([ "$RESTART" = "yes" ] && [ -n "$LAST_JOBID" ]) || ([ "$RESTART" = "no" ] && [ -z "$LAST_JOBID" ]); then
    if [ "$RESTART" = "yes" ]; then
        echo "Restart = $RESTART"
        echo "Last Job ID = $LAST_JOBID"
    else
        echo "Neither restart nor last job ID provided; proceeding without these options."
    fi
else
    echo "Error: Either both --restart and --last-jobid must be provided or neither."
    exit 1
fi

echo "Parallel point generation = $PARALLEL_PG"
echo "Seeding = $SEEDING"
echo "Reparameterization equation = $EQUATION"
echo "Minimum nhits proportion for mining: $MIN_NHITS_PROP"
if [ -n "$PARALLEL_JOB_SIZE" ]; then
    echo "Parallel job batching: each step3_batch job will process up to $PARALLEL_JOB_SIZE model runs"
else
    echo "Parallel job batching: disabled (one job per model run for step3)"
fi

# A list of the downstream files that need to be edited with the files below
# files=("step1_AEpip.sh" "step2_AEpip.sh" "step2eq_AEpip.sh" "step3_AEpip.sh" "step3_AEpip_batch.sh" "step4_AEpip.sh" "step5_AEpip.sh" "step6_linear_AEpip.sh" "step6_AEpip.sh" "step6b_AEpip.sh" "step6c_AEpip.sh" "step6eq_AEpip.sh" "step7_AEpip.sh" "step7_AEpip_batch.sh" "step8_AEpip.sh" "step9_AEpip.sh" "step10_AEpip.sh" "step11_AEpip.sh" "diagnostics.sh" "mining_check2.sh")
files=("step1.sh" "step2a.sh" "step2b_single.sh" "step2b_parallel_a.sh" "step2b_parallel_b.sh" "step2c.sh" "step3.sh" "step3_batch.sh" "step4.sh" "step5.sh")


# Set the sbatch job number to job_id, which will be passed as an argument when running the R script
if [ "$RESTART" = "yes" ]; then
    job_no=$LAST_JOBID
    # Export the run number to the environment
    export job_no

    TEMP_FILES="temp-files/${job_no}"
    export TEMP_FILES
    TEMP_SCRIPTS="${TEMP_FILES}/temp-scripts" 

    # Check the temp-scripts directory exists
    if [ ! -d "$TEMP_SCRIPTS" ]; then
        echo "Error: ${TEMP_SCRIPTS} directory does not exist (expected temp-files/${job_no}/temp-scripts)."
        exit 1
    fi

else

    job_no=$SLURM_JOB_ID

    # Export the run number to the environment
    export job_no

    # Create a temp-files directory, where all files used in running the pipeline will be stored
    TEMP_FILES="temp-files/${job_no}"
    export TEMP_FILES
    mkdir -p "$TEMP_FILES"

    # Per-run copy of generic step scripts (must use $TEMP_FILES, not the literal string TEMP_FILES)
    TEMP_SCRIPTS="${TEMP_FILES}/temp-scripts"
    mkdir -p "$TEMP_SCRIPTS"

    # Copy the generic scripts to the temp-scripts directory
    cp generic-scripts/* "$TEMP_SCRIPTS"

    # Create the new log path:
    LOG_PATH=$(echo "./slurm-logs/$job_no/%x_%A.log")
    #ERROR_PATH=$(echo "./slurm-logs/$job_no/%x_%A.error")
    #ERROR_PATH=$(echo "/dev/null")

    cd "$TEMP_SCRIPTS" || exit 1

    ## Modify relevant .sh files with variable values and log paths:
    for file in "${files[@]}"; do
            # Update variable values
            sed -i "/^CC=/ s/=.*/=\"${COUNTRY}\"/" "$file"
            sed -i "/^INPUT_FILE=/ s/=.*/=\"${I_FILE}\"/" "$file"
            sed -i "/^TARGETS_FILE=/ s/=.*/=\"${T_FILE}\"/" "$file"
            sed -i "/^XML_FILE=/ s/=.*/=\"${X_FILE}\"/" "$file"
            sed -i "/^MAX_WAVES=/ s/=.*/=${MAX_WAVES}/" "$file"
            sed -i "/^RUN_NUMBER=/ s/=.*/=${job_no}/" "$file"
            sed -i "/^SEEDING=/ s/=.*/=${SEEDING}/" "$file"
            # Append job_no to Slurm job name (e.g. AEpip_step2 -> AEpip_step2_12345)
            sed -i "s|^#SBATCH --job-name=\(.*\)|#SBATCH --job-name=\1_${job_no}|" "$file"
            # Update log paths
            #sed -i "s|^#SBATCH --error=.*|#SBATCH --error=${ERROR_PATH}|" "$file"
            sed -i "s|^#SBATCH --output=.*|#SBATCH --output=${LOG_PATH}|" "$file"
            # Cirrus QoS: apply chosen qos and partition to all step scripts
            sed -i "s|^#SBATCH --qos=.*|#SBATCH --qos=${qos}|" "$file"
            sed -i "s|^#SBATCH --partition=.*|#SBATCH --partition=${partition}|" "$file"
            # Fill in conda environment variables (replace empty strings with actual values from GO.sh)
            sed -i "s|^CONDA_SOURCE=\"\"|CONDA_SOURCE=\"${CONDA_SOURCE}\"|" "$file"
            sed -i "s|^CONDA_ENV=\"\"|CONDA_ENV=\"${CONDA_ENV}\"|" "$file"
    done

    cd ../../..

    # Create directories:
    mkdir -p slurm-logs/$job_no/
    mkdir -p "${TEMP_FILES}/restart-files/"
    mkdir -p "${TEMP_FILES}/output/"
    mkdir -p "${TEMP_FILES}/R-globalenvs"
    mkdir -p "${TEMP_FILES}/point-generation"
    #mkdir -p KO_dir/
    #mkdir -p new-params/$job_no/
    #mkdir -p n_points/$job_no/
    #mkdir -p diagnostics/$job_no

fi

# Maximum jobs that Cirrus allows at any given time
user_max_jobs=$(sacctmgr -n -P show qos name="$qos" format=MaxSubmitJobs  | awk -F'|' 'NF{print $1; exit}')
user_max_jobs=$(( user_max_jobs - buffer ))
#echo "$user_max_jobs"

# This will be used in the while loop below to control when the waves stop
EARLY_STOP=FALSE

# IF STATEMENT, SO STEPS1-5 ONLY HAPPEN IF NEITHER FLAGS ARE PROVIDED:
if [ "$RESTART" = "yes" ]; then

  echo "Restarting pipeline from job $job_no"
  REST_LOG="${TEMP_FILES}/restart-files/restart-log.csv"
  if [ ! -f "$REST_LOG" ]; then
      echo "Error: restart log not found: $REST_LOG"
      exit 1
  fi
  # Last row of CSV: column 1 = wave_no, column 2 = step / POSITION (see write_restart_log)
  last_line=$(tail -n 1 "$REST_LOG")
  WAVE_NO=$(echo "$last_line" | cut -d',' -f1 | tr -d ' \r')
  POSITION=$(echo "$last_line" | cut -d',' -f2 | tr -d ' \r')
  if ! [[ "$WAVE_NO" =~ ^[0-9]+$ ]] || ! [[ "$POSITION" =~ ^[0-9]+$ ]]; then
      echo "Error: could not parse WAVE_NO and POSITION from last line of $REST_LOG (got: $last_line)"
      exit 1
  fi
  echo "Resume from restart-log, last completed wave: WAVE_NO=$WAVE_NO POSITION=$POSITION"
  if [ "$POSITION" -eq 5 ]; then
    echo "Last completed step was POSITION=5, resetting POSITION to 1 and incrementing WAVE_NO to restart the main part of the pipeline for the current wave."
    POSITION=1
    WAVE_NO=$((WAVE_NO + 1))
  fi

else

   WAVE_NO=0
   # Position in the pipeline:
   POSITION=0

   # Create folders
   mkdir -p "${TEMP_FILES}/diagnostics/$WAVE_NO"
   mkdir -p "${TEMP_FILES}/point-generation/$WAVE_NO"

   check_max_jobs 10
  
   if [ "$POSITION" -eq 0 ]; then
       echo "Submitting step1.sh with: sbatch $TEMP_SCRIPTS/step1.sh"
       job1=$(sbatch "${TEMP_SCRIPTS}/step1.sh" | awk '{ print $4 }')
       [[ -z "$job1" ]] && { echo "Submission of step1 failed."; exit 1; }
       sleep 2
       wait_for_job_by_id "$job1"
       POSITION=$((POSITION + 1))
       write_restart_log "$job_no" "$WAVE_NO" "$POSITION"

   fi

   check_max_jobs 10

fi

echo "MAX_WAVES = $MAX_WAVES"
echo "EARLY_STOP = $EARLY_STOP"

RESTART_SWITCH=FALSE
if [ "$RESTART" = "yes" ]; then
  RESTART_SWITCH=TRUE
fi

# While loop to iterate through the wave numbers
while [ "$WAVE_NO" -lt "$MAX_WAVES" ] && [ "$EARLY_STOP" == "FALSE" ]; do
  
  echo "WAVE_NO = $WAVE_NO"
  echo "POSITION = $POSITION"

  echo "The wave number is $WAVE_NO of $MAX_WAVES (max number of waves)"
  mkdir -p "${TEMP_FILES}/diagnostics/$WAVE_NO"
  mkdir -p "${TEMP_FILES}/point-generation/$WAVE_NO"

    # If the wave number is 0, then we need to generate initial points
  if [ "$POSITION" -eq 1 ] && [ "$WAVE_NO" -eq 0 ]; then
     echo "Submitting step2a.sh with: sbatch --dependency=afterok:\$job1 ${TEMP_SCRIPTS}/step2a.sh ${WAVE_NO}"
     job2=$(sbatch --dependency=afterok:$job1 "${TEMP_SCRIPTS}/step2a.sh" ${WAVE_NO} | awk '{ print $4 }')
     [[ -z "$job2" ]] && { echo "Submission of step2a.sh failed."; exit 1; }
     sleep 2
     wait_for_job_by_id "$job2"
     POSITION=$((POSITION + 1))
     write_restart_log "$job_no" "$WAVE_NO" "$POSITION"

  fi

  first_line2=$(head -n 1 "${TEMP_FILES}/restart-files/n-points.txt")
  # Convert this value to a numeric variable
   n_points=$(echo "$first_line2" | awk '{print int($0)}')
  #echo "n_points = $n_points"

  n_point_sets=$((n_points/100))
  n_point_sets=$((n_point_sets+2))
  #echo "n_point_sets = $n_point_sets" # This is the number of point sets to generate


  # If the wave number is greater than 0, then we need to train emulators and generate points
  if [ "$POSITION" -eq 1 ] && [ "$WAVE_NO" -gt 0 ]; then

    echo "Generating points for wave number $WAVE_NO"
      
    # If the parallel point generation flag is set to yes, then we need to train emulators and generate points in parallel
    if [ "$PARALLEL_PG" = "yes" ]; then

      echo "... with parallel point generation"
      dependency_ids=""
      # Loop to submit the run jobs:
      for j in $(seq 1 $n_point_sets); do

        check_max_jobs 3

        if [ "$RESTART_SWITCH" = "FALSE" ]; then
          echo "Submitting step2b_parallel_a.sh with: sbatch --dependency=afterok:\$job5 ${TEMP_SCRIPTS}/step2b_parallel_a.sh ${WAVE_NO} $j"
          job2=$(sbatch --dependency=afterok:$job5 "${TEMP_SCRIPTS}/step2b_parallel_a.sh" ${WAVE_NO} $j | awk '{ print $4 }')
          [[ -z "$job2" ]] && { echo "Submission of step2b_parallel_a.sh failed."; exit 1; }
          sleep 2
          if [ -z "$dependency_ids" ]; then
            dependency_ids="$job2"
          else
            dependency_ids="$dependency_ids:$job2"
          fi
        else
          echo "Submitting step2b_parallel_a.sh with: sbatch ${TEMP_SCRIPTS}/step2b_parallel_a.sh ${WAVE_NO} $j"
          job2=$(sbatch "${TEMP_SCRIPTS}/step2b_parallel_a.sh" ${WAVE_NO} $j | awk '{ print $4 }')
          [[ -z "$job2" ]] && { echo "Submission of step2b_parallel_a.sh failed."; exit 1; }
          sleep 2
          if [ -z "$dependency_ids" ]; then
            dependency_ids="$job2"
          else
            dependency_ids="$dependency_ids:$job2"
          fi
        fi

      done

      wait_for_multiple_jobs "$dependency_ids"  

      echo "Submitting step2b_parallel_b.sh with: sbatch --dependency=afterok:\$dependency_ids ${TEMP_SCRIPTS}/step2b_parallel_b.sh ${WAVE_NO}"
      job2=$(sbatch --dependency=afterok:${dependency_ids} "${TEMP_SCRIPTS}/step2b_parallel_b.sh" ${WAVE_NO} | awk '{ print $4 }')
      [[ -z "$job2" ]] && { echo "Submission of step2b_parallel_b.sh failed."; exit 1; }
 
      sleep 2
      wait_for_job_by_id "$job2"
      RESTART_SWITCH=FALSE
      POSITION=$((POSITION + 1))
      write_restart_log "$job_no" "$WAVE_NO" "$POSITION"

    else

      echo "... without parallel point generation"

      if [ "$RESTART_SWITCH" = "FALSE" ]; then
        echo "Submitting step2b_single.sh with: sbatch --dependency=afterok:\$job5 ${TEMP_SCRIPTS}/step2b_single.sh ${WAVE_NO}"
        job2=$(sbatch --dependency=afterok:$job5 "${TEMP_SCRIPTS}/step2b_single.sh" ${WAVE_NO} | awk '{ print $4 }')
        [[ -z "$job2" ]] && { echo "Submission of step2b_single.sh failed."; exit 1; }
        sleep 2
        wait_for_job_by_id "$job2"
        POSITION=$((POSITION + 1))
        write_restart_log "$job_no" "$WAVE_NO" "$POSITION"
      else
        echo "Submitting step2b_single.sh with: sbatch ${TEMP_SCRIPTS}/step2b_single.sh ${WAVE_NO}"
        job2=$(sbatch "${TEMP_SCRIPTS}/step2b_single.sh" ${WAVE_NO} | awk '{ print $4 }')
        [[ -z "$job2" ]] && { echo "Submission of step2b_single.sh failed."; exit 1; }
        sleep 2
        wait_for_job_by_id "$job2"
        POSITION=$((POSITION + 1))
        write_restart_log "$job_no" "$WAVE_NO" "$POSITION"
        RESTART_SWITCH=FALSE
      fi

    fi

  fi

  check_max_jobs 10

  if [ "$EQUATION" = "yes" ]; then
     # Reusing job2: the $job2 in afterok is expanded first (step2a/step2b id), then this assignment
     # replaces job2 with the step2c id so step3's afterok:$job2 chains after the equation job.
     echo "Submitting step2c.sh with: sbatch --dependency=afterok:\$job2 ${TEMP_SCRIPTS}/step2c.sh ${WAVE_NO}"
     job2=$(sbatch --dependency=afterok:$job2 "${TEMP_SCRIPTS}/step2c.sh" ${WAVE_NO} | awk '{ print $4 }')
     [[ -z "$job2" ]] && { echo "Submission of step2c failed."; exit 1; }
     sleep 2
     wait_for_job_by_id "$job2"
     sleep 2
  fi

  check_max_jobs 10

  # The number of points to generate:
  if [ ! -f "${TEMP_FILES}/restart-files/n-points.txt" ]; then
      echo "Error: ${TEMP_FILES}/restart-files/n-points.txt does not exist. step2 must have failed."
      exit 1
  fi

  # Create temporary directory where the individual run outputs will go:
  TEMP_DIR=$(echo "temp_${job_no}_$WAVE_NO")
  echo "Creating directory $TEMP_DIR"
  mkdir -p "${TEMP_FILES}/output/${TEMP_DIR}"
# Job 3: Model runs
# Initialize an empty string to collect job IDs
  dependency_ids=""

  # If the position is 2, then we need to run the model runs
  if [ "$POSITION" -eq 2 ]; then

    # If the parallel job size is set, then we need to batch the model runs
    if [ -n "$PARALLEL_JOB_SIZE" ]; then
      echo "Batching HMER_pipeline3_runModel_batch.R: $n_points model runs with up to $PARALLEL_JOB_SIZE runs per job"

      batch_num=1
      start_run=1
  
      while [ $start_run -le $n_points ]; do
        end_run=$(( start_run + PARALLEL_JOB_SIZE - 1 ))
        if [ $end_run -gt $n_points ]; then
          end_run=$n_points
        fi

        check_max_jobs 5
        if [ "$RESTART_SWITCH" = "FALSE" ]; then
          echo "Submitting step3_batch.sh with: sbatch --dependency=afterok:\$job2 ${TEMP_SCRIPTS}/step3_batch.sh $start_run $end_run $WAVE_NO"
          job3=$(sbatch --dependency=afterok:$job2 ${TEMP_SCRIPTS}/step3_batch.sh $start_run $end_run $WAVE_NO | awk '{ print $4 }')
          [[ -z "$job3" ]] && { echo "Submission of step3 batch $batch_num failed."; exit 1; }
          sleep 1
          if [ -z "$dependency_ids" ]; then
            dependency_ids="$job3"
          else
            dependency_ids="$dependency_ids:$job3"
          fi
        else
          echo "Submitting step3_batch.sh with: sbatch ${TEMP_SCRIPTS}/step3_batch.sh $start_run $end_run $WAVE_NO"
          job3=$(sbatch "${TEMP_SCRIPTS}/step3_batch.sh" $start_run $end_run $WAVE_NO | awk '{ print $4 }')
          [[ -z "$job3" ]] && { echo "Submission of step3 batch $batch_num failed."; exit 1; }
          sleep 1
          if [ -z "$dependency_ids" ]; then
            dependency_ids="$job3"
          else
            dependency_ids="$dependency_ids:$job3"
          fi
        fi

        start_run=$(( end_run + 1 ))
        batch_num=$(( batch_num + 1 ))

      done
      # end of if statement on whether or not to batch the model runs
    else
      # If the parallel job size is not set, then we need to submit the run jobs one-by-one
      for i in $(seq 1 $n_points); do

        check_max_jobs 5

        if [ "$RESTART_SWITCH" = "FALSE" ]; then
          echo "Submitting step3.sh with: sbatch --dependency=afterok:\$job2 ${TEMP_SCRIPTS}/step3.sh $i $WAVE_NO"
          job3=$(sbatch --dependency=afterok:$job2 ${TEMP_SCRIPTS}/step3.sh $i $WAVE_NO | awk '{ print $4 }')
          [[ -z "$job3" ]] && { echo "Submission of step3, iteration $i failed."; exit 1; }
          sleep 1
          if [ -z "$dependency_ids" ]; then
            dependency_ids="$job3"
          else
            dependency_ids="$dependency_ids:$job3"
          fi
        else
          echo "Submitting step3.sh with: sbatch ${TEMP_SCRIPTS}/step3.sh $i $WAVE_NO"
          job3=$(sbatch "${TEMP_SCRIPTS}/step3.sh" $i $WAVE_NO | awk '{ print $4 }')
          [[ -z "$job3" ]] && { echo "Submission of step3, iteration $i failed."; exit 1; }
          sleep 1
          if [ -z "$dependency_ids" ]; then
            dependency_ids="$job3"
          else
            dependency_ids="$dependency_ids:$job3"
          fi
          RESTART_SWITCH=FALSE
        fi

      done
      # end of if statement on whether or not to run the model runs in parallel
    fi
    
    wait_for_multiple_jobs "$dependency_ids"
    POSITION=$((POSITION + 1))
    write_restart_log "$job_no" "$WAVE_NO" "$POSITION"
  # end of if statement for position 2
  fi

  check_max_jobs 10

  # Job 4: Combine output from the model runs
  if [ "$POSITION" -eq 3 ]; then
    if [ "$RESTART_SWITCH" = "FALSE" ]; then
      echo "Submitting step4.sh with: sbatch --dependency=afterok:\$dependency_ids ${TEMP_SCRIPTS}/step4.sh ${WAVE_NO}"
      job4=$(sbatch --dependency=afterok:${dependency_ids} "${TEMP_SCRIPTS}/step4.sh" ${WAVE_NO} | awk '{ print $4 }')
      [[ -z "$job4" ]] && { echo "Submission of step4 failed."; exit 1; }
      sleep 2
      wait_for_job_by_id "$job4"
      POSITION=$((POSITION + 1))
      write_restart_log "$job_no" "$WAVE_NO" "$POSITION"
    else
      echo "Submitting step4.sh with: sbatch ${TEMP_SCRIPTS}/step4.sh ${WAVE_NO}"
      job4=$(sbatch "${TEMP_SCRIPTS}/step4.sh" ${WAVE_NO} | awk '{ print $4 }')
      [[ -z "$job4" ]] && { echo "Submission of step4 failed."; exit 1; }
      sleep 2
      wait_for_job_by_id "$job4"
      POSITION=$((POSITION + 1))
      write_restart_log "$job_no" "$WAVE_NO" "$POSITION"
      RESTART_SWITCH=FALSE
    fi

  fi
  check_max_jobs 10

  # Job 5: Train emulators and diagnostics
  if [ "$POSITION" -eq 4 ]; then
    if [ "$RESTART_SWITCH" = "FALSE" ]; then
      echo "Submitting step5.sh with: sbatch --dependency=afterok:\$job4 ${TEMP_SCRIPTS}/step5.sh ${WAVE_NO}"
      job5=$(sbatch --dependency=afterok:$job4 "${TEMP_SCRIPTS}/step5.sh" ${WAVE_NO} | awk '{ print $4 }')
      [[ -z "$job5" ]] && { echo "Submission of step5 failed."; exit 1; }
      sleep 2
      wait_for_job_by_id "$job5"
      POSITION=$((POSITION + 1))
      write_restart_log "$job_no" "$WAVE_NO" "$POSITION"
    else
      echo "Submitting step5.sh with: sbatch ${TEMP_SCRIPTS}/step5.sh ${WAVE_NO}"
      job5=$(sbatch "${TEMP_SCRIPTS}/step5.sh" ${WAVE_NO} | awk '{ print $4 }')
      [[ -z "$job5" ]] && { echo "Submission of step5 failed."; exit 1; }
      sleep 2
      wait_for_job_by_id "$job5"
      POSITION=$((POSITION + 1))
      write_restart_log "$job_no" "$WAVE_NO" "$POSITION"
      RESTART_SWITCH=FALSE
    fi
  fi

  check_max_jobs 10

  # Next wave: step2a (wave 0) or step2b (wave > 0) both expect POSITION==1 at loop top.
  WAVE_NO=$((WAVE_NO + 1))
  POSITION=1

done
