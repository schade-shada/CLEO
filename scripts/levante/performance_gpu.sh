#!/bin/bash
#SBATCH --job-name=cleo_perf_gpu
#SBATCH --partition=gpu
#SBATCH --nodes=1
#SBATCH --gpus=1
#SBATCH --constraint=a100_80
#SBATCH --ntasks-per-node=1
#SBATCH --cpus-per-task=32
#SBATCH --hint=nomultithread
#SBATCH --mem=100G
#SBATCH --time=04:00:00
#SBATCH --mail-user=<YOUR_EMAIL>
#SBATCH --mail-type=FAIL
#SBATCH --account=<YOUR_ACCOUNT>
#SBATCH --output=./cleo_perf_gpu.%j.out
#SBATCH --error=./cleo_perf_gpu.%j.out

### ============================================================ ###
###              Levante GPU performance job script              ###
### ============================================================ ###
###
### Usage:
###   sbatch scripts/levante/performance_gpu.sh [steps] [configs]
###   e.g. sbatch scripts/levante/performance_gpu.sh "" "8192mib 16384mib"
###
###   Submit from the CLEO root directory, or export CLEO_PATH2CLEO.
###
### Runs constthermo2d once per memory-sized config in 'configs' below,
### each in its own build folder, <CLEO_BUILDROOT>/build_const2d_<config>_gpu/,
### by default on scratch: /scratch/<first letter of $USER>/$USER/cleo_perf.
### CUDA build on one A100 80 GB (every run on the same GPU model); same configs as the CPU runs, unchanged
### (num_threads only affects the host backend, not the GPU kernels).
### The Kokkos kernel timer writes its <hostname>-<pid>.dat into that
### build folder. Read it with kp_reader from the Kokkos Tools install.
###
### Inputs: by default the GPU runs reuse the input files the CPU job
### (performance_cpu.sh) wrote into build_const2d_<config>_cpu/, so run the
### CPU job first. Its tmp/const2d_config.yaml is copied here with only the
### bin/ (output) paths pointed at the GPU build folder. Add 'inputs' to the
### steps to generate this build's own input files instead.
###
### Steps (comma-separated, always done in this order;
### default: configure,compile,run):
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
### -------------------------------------------------------- ###

### ---------------------- environment --------------------- ###
source /etc/profile
module purge
spack unload --all
### -------------------------------------------------------- ###

### --------------------- configuration -------------------- ###
export CLEO_MACHINE="levante"

steps="${1:-configure,compile,run}"
example="constthermo2d"
buildtype="cuda"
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
# 65536mib: CLEO needs more than the A100's 80 GB at this size
# a space-separated list as the 2nd argument replaces the list above
if [[ -n "${2:-}" ]]; then
  read -r -a configs <<< "${2}"
fi
### -------------------------------------------------------- ###

source "${CLEO_PATH2CLEO}/scripts/common/run_jobs.sh"

echo "KOKKOS_TOOLS_LIBS=${KOKKOS_TOOLS_LIBS}"

for config in "${configs[@]}"; do
  export CLEO_CONFIG="${config_dir}/const2d_${config}.yaml"
  export CLEO_PATH2BUILD="${CLEO_BUILDROOT}/build_const2d_${config}_gpu/"
  mkdir -p "${CLEO_PATH2BUILD}"
  if [[ "${steps}" == *run* && "${steps}" != *inputs* ]]; then
    cpu_config="${CLEO_BUILDROOT}/build_const2d_${config}_cpu/tmp/const2d_config.yaml"
    if [[ ! -f "${cpu_config}" ]]; then
      echo "Error: ${cpu_config} not found. Run performance_cpu.sh for ${config} first,"
      echo "or add 'inputs' to the steps to generate this build's own input files."
      exit 1
    fi
    mkdir -p "${CLEO_PATH2BUILD}/tmp" "${CLEO_PATH2BUILD}/bin"
    # keep the CPU job's share/ input files, send outputs to this build's bin/
    sed "s|build_const2d_${config}_cpu/bin|build_const2d_${config}_gpu/bin|g" \
      "${cpu_config}" > "${CLEO_PATH2BUILD}/tmp/const2d_config.yaml"
  fi
  echo
  echo "=== config: ${CLEO_CONFIG} ==="
  echo "=== build:  ${CLEO_PATH2BUILD} ==="
  # run from the build folder so each config's timer output lands there
  (cd "${CLEO_PATH2BUILD}" && run_cleo_jobs "${steps}" "${example}" "${buildtype}" "${compilername}")
done
