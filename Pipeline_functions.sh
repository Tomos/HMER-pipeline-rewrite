# Function to check and wait for available job slots
check_max_jobs() {

    local sleep_duration=$1

    # Ensure that a valid sleep duration is provided
    if ! [[ "$sleep_duration" =~ ^[0-9]+$ ]]; then
        echo "Invalid sleep duration provided, using default of 5 seconds."
        sleep_duration=5
    fi

    # Continuously check current job count (states that hold a queue slot / allocation;
    # exclude terminal states: COMPLETED, TIMEOUT, FAILED, OUT_OF_MEMORY, NODE_FAIL, CANCELLED)
    while true; do
        local current_user_jobs=$(squeue -u $USER -t PENDING,RUNNING,SUSPENDED,COMPLETING,CONFIGURING,RESIZING,STOPPED -o "%.8i %.9P %.20j %.8u %.12T %.10M %.6D %R" -h | wc -l)

        if [ $current_user_jobs -lt $user_max_jobs ]; then
            break  # Exit loop if under user limit
        else
            sleep $sleep_duration  # Wait before checking again
        fi
    done
}

# Record pipeline position for restarts: append wave_no,step_no to
# ./temp-files/$job_no/restart-files/restart-log.csv when GO.sh exports TEMP_FILES.
# Args: job_no, wave_no, step_no
write_restart_log() {
    local job_no=$1
    local wave_no=$2
    local step_no=$3
    local dir

    if [[ -z "${TEMP_FILES:-}" ]]; then
        echo "write_restart_log: TEMP_FILES is not set (source GO.sh or export temp-files/<job_no> first)." >&2
        return 1
    fi
    dir="${TEMP_FILES}/restart-files"

    local file="${dir}/restart-log.csv"

    mkdir -p "$dir"
    if [ ! -f "$file" ]; then
        echo "wave_no,step_no" > "$file"
    fi
    echo "${wave_no},${step_no}" >> "$file"
}

# After a job leaves squeue, verify SLURM accounting: job must be COMPLETED and
# ExitCode first field must be one of the allowed codes (default 0 only).
# Without this, FAILED/TIMEOUT/CANCELLED jobs still look "finished" and GO.sh continues.
require_slurm_job_ok() {
    local job_id=$1
    local label="${2:-Slurm job}"
    local allow_exit="${3:-0}"

    if [[ -z "$job_id" ]]; then
        return 0
    fi

    sleep 1
    local state exitcode ec1
    state=$(sacct -j "$job_id" -X -n -o State --noheader 2>/dev/null | head -1 | awk '{print $1}')
    exitcode=$(sacct -j "$job_id" -X -n -o ExitCode --noheader 2>/dev/null | head -1 | awk '{print $1}')

    if [[ -z "$state" ]]; then
        echo "ERROR: could not read sacct state for job $job_id ($label). Refusing to continue."
        exit 1
    fi
    if [[ "$state" != "COMPLETED" ]]; then
        echo "ERROR: $label (job $job_id) ended with State=$state (expected COMPLETED)."
        exit 1
    fi

    ec1=${exitcode%%:*}
    if [[ -z "$ec1" ]]; then
        echo "ERROR: could not read ExitCode for job $job_id ($label)."
        exit 1
    fi
    if [[ ",${allow_exit}," != *",${ec1},"* ]]; then
        echo "ERROR: $label (job $job_id) has ExitCode=$exitcode (allowed: ${allow_exit})."
        exit 1
    fi
    echo "Job $job_id ($label) OK: State=COMPLETED ExitCode=$exitcode"
}

# Function to verify that all jobs in the list have completed successfully
# Args: job_ids, allow_exit
# allow_exit: comma-separated acceptable sacct exit code first fields (default "0").
# mining_check2 uses "0,2" because exit 2 means threshold met (handled later in script).
require_slurm_jobs_ok() {
    local job_ids=$1
    local allow_exit="${2:-0}"
    local job_id

    IFS=':' read -ra ids <<< "$job_ids"
    for job_id in "${ids[@]}"; do
        [[ -z "$job_id" ]] && continue
        require_slurm_job_ok "$job_id" "job $job_id" "$allow_exit"
    done
}

# Function to wait for a specific job to complete by job ID
# Optional 2nd arg: comma-separated acceptable sacct exit code first fields (default "0").
# mining_check2 uses "0,2" because exit 2 means threshold met (handled later in script).
wait_for_job_by_id() {
    local job_id=$1
    local sacct_allow_exit="${2:-0}"

    echo "Waiting for job ID '$job_id' to complete..."

    # Loop until the job with the specified ID is no longer in the queue
    while squeue -u $USER -o "%A %T" | grep -P "^$job_id\s+(RUNNING|PENDING|COMPLETING|CONFIGURING|RESIZING|SUSPENDED|PREEMPTED)" > /dev/null; do
        sleep 3  # Wait before checking again
    done

    echo "Job ID '$job_id' has left the queue; verifying sacct..."
    require_slurm_job_ok "$job_id" "job $job_id" "$sacct_allow_exit"
}



# Function to wait for multiple jobs to leave the queue and verify sacct
wait_for_multiple_jobs() {
    local job_ids=$1  # String of job IDs separated by colons
    local all_completed=false

    echo "Waiting for jobs to complete: $job_ids"

    # Loop until all jobs are completed
    while [ "$all_completed" != "true" ]; do
        all_completed=true  # Assume all jobs are completed unless found otherwise

        # Split job IDs and check each job
        IFS=':' read -ra ids <<< "$job_ids"
        for job_id in "${ids[@]}"; do
            if squeue -u $USER -o "%A %T" | grep -P "^$job_id\s+(RUNNING|PENDING|COMPLETING|CONFIGURING|RESIZING|SUSPENDED|PREEMPTED)" > /dev/null; then
                all_completed=false  # Set to false if any job is still running or pending
                break
            fi
        done

        # Sleep only if not all jobs are completed
        if [ "$all_completed" != "true" ]; then
            sleep 1  # Wait before checking again
        fi
    done

    echo "All specified jobs have left the queue; verifying sacct..."
    require_slurm_jobs_ok "$job_ids" "0"
}


