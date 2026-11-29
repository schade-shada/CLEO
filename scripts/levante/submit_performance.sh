#!/bin/bash

### ============================================================ ###
###          Levante performance runs: one job per size          ###
### ============================================================ ###
###
### Usage (on a login node, from the CLEO root directory):
###   ./scripts/levante/submit_performance.sh [devices] [configs]
###
###   devices  cpu | gpu | both (default: both)
###   configs  space-separated list (default: every config in the tables)
###   e.g. ./scripts/levante/submit_performance.sh both "500mib 1000mib"
###
### Submits performance_cpu.sh and/or performance_gpu.sh once per config,
### each with its own time limit from the tables below (the --time on the
### command line overrides the #SBATCH --time in the job scripts).
###
### With 'both', each GPU job waits for the CPU job of the same config
### (--dependency=afterok), because it reuses that job's input files.
### With 'gpu', the CPU input files must already exist.
###
### Time limits are generous first guesses; Levante charges the time a job
### uses, so a long limit only lowers queue priority. Tighten them once the
### first round has run.
### ============================================================ ###

set -e

devices="${1:-both}"
script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" &>/dev/null && pwd)

### ----------------- time limit per config ----------------- ###
declare -A cpu_time=(
  [500mib]=01:00:00
  [1000mib]=01:00:00
  [2000mib]=01:00:00
  [4096mib]=01:00:00
  [8192mib]=02:00:00
  [16384mib]=03:00:00
  [32768mib]=05:00:00
  [65536mib]=08:00:00
)
declare -A gpu_time=(
  [500mib]=01:00:00
  [1000mib]=01:00:00
  [2000mib]=01:00:00
  [4096mib]=01:00:00
  [8192mib]=01:00:00
  [16384mib]=02:00:00
  [32768mib]=02:00:00
  # no 65536mib: CLEO needs more than the A100's 80 GB at this size
)
# extra sbatch options per config (CPU only)
declare -A cpu_extra=(
  [65536mib]="--constraint=1024G" # input generation needs a large-memory node
)
default_configs="500mib 1000mib 2000mib 4096mib 8192mib 16384mib 32768mib 65536mib"
### -------------------------------------------------------- ###

read -r -a configs <<< "${2:-${default_configs}}"

case "${devices}" in
  cpu|gpu|both) ;;
  *) echo "Error: devices must be cpu, gpu or both, not '${devices}'"; exit 1 ;;
esac

for config in "${configs[@]}"; do
  cpu_jobid=""

  if [[ "${devices}" == "cpu" || "${devices}" == "both" ]]; then
    if [[ -z "${cpu_time[${config}]:-}" ]]; then
      echo "Error: no CPU time limit for '${config}' in ${BASH_SOURCE[0]}"; exit 1
    fi
    # shellcheck disable=SC2086
    cpu_jobid=$(sbatch --parsable --time="${cpu_time[${config}]}" \
      --job-name="cleo_cpu_${config}" ${cpu_extra[${config}]:-} \
      "${script_dir}/performance_cpu.sh" "" "${config}")
    echo "${config}: CPU job ${cpu_jobid} (time ${cpu_time[${config}]})"
  fi

  if [[ "${devices}" == "gpu" || "${devices}" == "both" ]]; then
    if [[ -z "${gpu_time[${config}]:-}" ]]; then
      echo "${config}: no GPU job (not in the GPU time table)"
      continue
    fi
    dependency=()
    if [[ -n "${cpu_jobid}" ]]; then
      dependency=(--dependency="afterok:${cpu_jobid}")
    fi
    gpu_jobid=$(sbatch --parsable --time="${gpu_time[${config}]}" \
      --job-name="cleo_gpu_${config}" "${dependency[@]}" \
      "${script_dir}/performance_gpu.sh" "" "${config}")
    echo "${config}: GPU job ${gpu_jobid} (time ${gpu_time[${config}]}${cpu_jobid:+, after ${cpu_jobid}})"
  fi
done
