#!/bin/bash
#SBATCH --job-name=cleo_perf_cpu
#SBATCH --partition=compute
#SBATCH --nodes=1
#SBATCH --ntasks-per-node=1
#SBATCH --cpus-per-task=128
#SBATCH --hint=nomultithread
#SBATCH --exclusive
#SBATCH --mem=0
#SBATCH --time=08:00:00
#SBATCH --mail-user=<YOUR_EMAIL>
#SBATCH --mail-type=FAIL
#SBATCH --account=<YOUR_ACCOUNT>
#SBATCH --output=./cleo_perf_cpu.%j.out
#SBATCH --error=./cleo_perf_cpu.%j.out

### ============================================================ ###
###              Levante CPU performance job script              ###
### ============================================================ ###
###
### Usage:
###   sbatch scripts/levante/performance_cpu.sh [steps] [configs]
###   e.g. sbatch scripts/levante/performance_cpu.sh "" "8192mib 16384mib"
###
###   Submit from the CLEO root directory, or export CLEO_PATH2CLEO.
###
### Runs constthermo2d once per memory-sized config in 'configs' below,
### each in its own build folder, <CLEO_BUILDROOT>/build_const2d_<config>_cpu/,
### by default on scratch: /scratch/<first letter of $USER>/$USER/cleo_perf.
### The Kokkos kernel timer writes its <hostname>-<pid>.dat into that
### build folder. Read it with kp_reader from the Kokkos Tools install.
###
### The vanilla configs set num_threads: 8 (for the Mac). Each config is
### copied into its build folder with num_threads set to CLEO_NUM_THREADS
### (default: the job's cpus-per-task, 128); nothing else is changed.
###
### Steps (comma-separated, always done in this order;
### default: configure,compile,inputs,run):
###   configure  cmake configure
###   compile    compile the executable(s)
###   inputs     generate the input files
###   run        run the executable(s)
###   (no plot: profiling builds turn the observers off, so there is no output)
###
### Paths: edit the 'paths' section below before first use.
### ============================================================ ###

set -e

### ------------- paths (EDIT THESE FOR YOUR SITE) ---------- ###
# Resolve paths from the submission directory while allowing site-specific overrides.
# Replace the <...> placeholders (or export the variables before running/submitting).
export CLEO_PATH2CLEO="${CLEO_PATH2CLEO:-/home/m/m301159/CLEO}"
export CLEO_PYTHON="${CLEO_PYTHON:-/home/m/m301159/CLEO_profiling/CLEO/.venv/bin/python3}"
export CLEO_YACYAXTROOT="${CLEO_YACYAXTROOT:-/home/m/m301159/yacyaxt}"
export KOKKOS_TOOLS_LIBS="${KOKKOS_TOOLS_LIBS:-/home/m/m301159/CLEO_profiling/kokkos-tools/kokkos-tools-install/lib64/libkp_kernel_timer.so}"
if [[ ! -f "${KOKKOS_TOOLS_LIBS}" ]]; then
  echo "Error: Kokkos kernel timer not found: ${KOKKOS_TOOLS_LIBS}"
  echo "Build and install Kokkos Tools or export KOKKOS_TOOLS_LIBS."
  exit 1
fi
# build folders go here (scratch by default; keep the timer .dat files elsewhere)
export CLEO_BUILDROOT="${CLEO_BUILDROOT:-/scratch/${USER:0:1}/${USER}/cleo_perf}"
### -------------------------------------------------------- ###

### ----------- optional settings (defaults are fine) ------- ###
# Edit here, or export before running/submitting. Empty uses the machine default.
export CLEO_ENABLEDEBUG="${CLEO_ENABLEDEBUG:-false}"   # true: debug build (-O0 -g)
export CLEO_MAKE_JOBS="${CLEO_MAKE_JOBS:-}"            # parallel make jobs
export CLEO_STACKSIZE_LIMIT="${CLEO_STACKSIZE_LIMIT:-}" # ulimit -s for runs (kB)
num_threads="${CLEO_NUM_THREADS:-${SLURM_CPUS_PER_TASK:-128}}" # Kokkos OpenMP threads
### -------------------------------------------------------- ###

### ---------------------- environment --------------------- ###
source /etc/profile
module purge
spack unload --all
### -------------------------------------------------------- ###

### --------------------- configuration -------------------- ###
export CLEO_MACHINE="levante"

steps="${1:-configure,compile,inputs,run}"
example="constthermo2d"
buildtype="openmp"
compilername="gcc"
config_dir="${CLEO_PATH2CLEO}/examples/constthermo2d/src/config/vanilla"

# memory-sized configs: ${config_dir}/const2d_<config>.yaml
configs=(
  "500mib"
  "1000mib"
  "2000mib"
  "4096mib"
  "8192mib"
  "16384mib"
  "32768mib"
)
# 65536mib needs a large-memory node to generate its inputs, so run it as its own job:
#   sbatch --constraint=1024G scripts/levante/performance_cpu.sh "" "65536mib"
# a space-separated list as the 2nd argument replaces the list above
if [[ -n "${2:-}" ]]; then
  read -r -a configs <<< "${2}"
fi
### -------------------------------------------------------- ###

source "${CLEO_PATH2CLEO}/scripts/common/run_jobs.sh"

echo "KOKKOS_TOOLS_LIBS=${KOKKOS_TOOLS_LIBS}"
echo "num_threads=${num_threads}"

for config in "${configs[@]}"; do
  export CLEO_PATH2BUILD="${CLEO_BUILDROOT}/build_const2d_${config}_cpu/"
  mkdir -p "${CLEO_PATH2BUILD}"
  export CLEO_CONFIG="${CLEO_PATH2BUILD}/const2d_${config}.yaml"
  sed -E "s/^([[:space:]]*num_threads[[:space:]]*:[[:space:]]*)[0-9]+/\1${num_threads}/" \
    "${config_dir}/const2d_${config}.yaml" > "${CLEO_CONFIG}"
  echo
  echo "=== config: ${CLEO_CONFIG} ==="
  echo "=== build:  ${CLEO_PATH2BUILD} ==="
  # run from the build folder so each config's timer output lands there
  (cd "${CLEO_PATH2BUILD}" && run_cleo_jobs "${steps}" "${example}" "${buildtype}" "${compilername}")
done
