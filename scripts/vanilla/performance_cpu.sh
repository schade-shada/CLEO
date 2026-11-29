#!/bin/bash

### ============================================================ ###
###              Vanilla CPU performance job script              ###
### ============================================================ ###
###
### Usage:
###   ./scripts/vanilla/performance_cpu.sh [steps]
###
###   Run from the CLEO root directory, or export CLEO_PATH2CLEO.
###
### Runs constthermo2d once per memory-sized config in 'configs' below,
### each in its own build folder, <CLEO_PATH2CLEO>/build_const2d_<config>/.
### The Kokkos kernel timer writes its <hostname>-<pid>.dat into that
### build folder. Read it with kokkos-tools-install/bin/kp_reader.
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
export CLEO_PATH2CLEO="${CLEO_PATH2CLEO:-$(pwd)}"
export CLEO_PYTHON="${CLEO_PYTHON:-${CLEO_PATH2CLEO}/.venv/bin/python3}"
export CLEO_YACYAXTROOT="${CLEO_YACYAXTROOT:-${CLEO_PATH2CLEO}/.venv/CLEO_YACYAXTROOT}"
export KOKKOS_TOOLS_LIBS="${KOKKOS_TOOLS_LIBS:-${CLEO_PATH2CLEO}/kokkos-tools/kokkos-tools-install/lib/libkp_kernel_timer.dylib}"
### -------------------------------------------------------- ###

### ----------- optional settings (defaults are fine) ------- ###
# Edit here, or export before running/submitting. Empty uses the machine default.
export CLEO_ENABLEDEBUG="${CLEO_ENABLEDEBUG:-false}"   # true: debug build (-O0 -g)
export CLEO_MAKE_JOBS="${CLEO_MAKE_JOBS:-}"            # parallel make jobs
export CLEO_STACKSIZE_LIMIT="${CLEO_STACKSIZE_LIMIT:-}" # ulimit -s for runs (kB)
### -------------------------------------------------------- ###

### ---------------------- environment --------------------- ###
# no module system: mpic++, mpicc and cmake must already be on PATH
### -------------------------------------------------------- ###

### --------------------- configuration -------------------- ###
export CLEO_MACHINE="vanilla"

steps="${1:-configure,compile,inputs,run}"
example="constthermo2d"
buildtype="openmp"
compilername="gcc"
config_dir="${CLEO_PATH2CLEO}/examples/constthermo2d/src/config/vanilla"

# memory-sized configs: ${config_dir}/const2d_<config>.yaml
configs=(
  "100mib"
  "500mib"
  "1000mib"
  "2000mib"
  "4096mib"
)
### -------------------------------------------------------- ###

source "${CLEO_PATH2CLEO}/scripts/common/run_jobs.sh"

for config in "${configs[@]}"; do
  export CLEO_CONFIG="${config_dir}/const2d_${config}.yaml"
  export CLEO_PATH2BUILD="${CLEO_PATH2CLEO}/build_const2d_${config}/"
  mkdir -p "${CLEO_PATH2BUILD}"
  echo
  echo "=== config: ${CLEO_CONFIG} ==="
  echo "=== build:  ${CLEO_PATH2BUILD} ==="
  # run from the build folder so each config's timer output lands there
  (cd "${CLEO_PATH2BUILD}" && run_cleo_jobs "${steps}" "${example}" "${buildtype}" "${compilername}")
done
