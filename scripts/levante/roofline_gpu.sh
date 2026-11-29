#!/bin/bash
#SBATCH --job-name=cleo_roofline
#SBATCH --partition=gpu
#SBATCH --nodes=1
#SBATCH --gpus=1
#SBATCH --constraint=a100_80
#SBATCH --ntasks-per-node=1
#SBATCH --cpus-per-task=32
#SBATCH --hint=nomultithread
#SBATCH --mem=100G
#SBATCH --time=08:00:00
#SBATCH --mail-user=harshada.balasubramanian@mpimet.mpg.de
#SBATCH --mail-type=FAIL
#SBATCH --account=bk1341
#SBATCH --output=./cleo_roofline.%j.out
#SBATCH --error=./cleo_roofline.%j.out

### ============================================================ ###
###               Levante GPU roofline job script                ###
### ============================================================ ###
###
### Usage:
###   sbatch scripts/levante/roofline_gpu.sh [process] [config] [steps]
###
###   process  condensation | collisions | motion (default: condensation)
###   config   memory-sized config (default: 4096mib)
###   steps    default: configure,compile,run
###
###   e.g. one job per process for the 4 GiB run:
###     sbatch scripts/levante/roofline_gpu.sh condensation
###     sbatch scripts/levante/roofline_gpu.sh collisions
###     sbatch scripts/levante/roofline_gpu.sh motion
###
### Runs the CUDA constthermo2d build for all its timesteps under Nsight
### Compute (ncu) with the roofline set, profiling only the kernels inside
### one process's Kokkos region (passed to ncu as NVTX ranges by the Kokkos
### Tools NVTX connector). Writes <CLEO_NCU_OUTPUT>/constthermo2d_<process>_<config>.ncu-rep.
###
### Inputs: reuses the input files performance_cpu.sh wrote into
### <CLEO_BUILDROOT>/build_const2d_<config>_cpu/, so run that CPU job first.
### Each process builds in its own folder,
### <CLEO_BUILDROOT>/build_const2d_<config>_roofline_<process>/,
### so the three jobs can run at the same time.
###
### Needs Kokkos Tools built with CUDA (for libkp_nvtx_connector.so), kept
### separate from the timer build: <CLEO_PATH2CLEO>/kokkos-tools/kokkos-tools-install-cuda.
### ============================================================ ###

set -e

### ------------------------- paths ------------------------ ###
export CLEO_PATH2CLEO="${CLEO_PATH2CLEO:-/home/m/m301159/CLEO}"
export CLEO_PYTHON="${CLEO_PYTHON:-${CLEO_PATH2CLEO}/.venv/bin/python3}"
export CLEO_YACYAXTROOT="${CLEO_YACYAXTROOT:-${CLEO_PATH2CLEO}/yacyaxt}"
export KOKKOS_TOOLS_LIBS="${KOKKOS_TOOLS_LIBS:-${CLEO_PATH2CLEO}/kokkos-tools/kokkos-tools-install-cuda/lib64/libkp_nvtx_connector.so}"
export CLEO_BUILDROOT="${CLEO_BUILDROOT:-/scratch/${USER:0:1}/${USER}/cleo_perf}"
ncu_output="${CLEO_NCU_OUTPUT:-/scratch/${USER:0:1}/${USER}/ncu_output}"
ncu_bin="${NCU:-/sw/spack-levante/cuda-12.2.0-2ttufp/bin/ncu}" # CUDA used by the CLEO build
for f in "${KOKKOS_TOOLS_LIBS}" "${ncu_bin}"; do
  if [[ ! -f "${f}" ]]; then
    echo "Error: not found: ${f}"
    exit 1
  fi
done
### -------------------------------------------------------- ###

### ----------- optional settings (defaults are fine) ------- ###
export CLEO_ENABLEDEBUG="${CLEO_ENABLEDEBUG:-false}"
export CLEO_MAKE_JOBS="${CLEO_MAKE_JOBS:-}"
export CLEO_STACKSIZE_LIMIT="${CLEO_STACKSIZE_LIMIT:-}"
### -------------------------------------------------------- ###

### ---------------------- environment --------------------- ###
source /etc/profile
module purge
spack unload --all
### -------------------------------------------------------- ###

### --------------------- configuration -------------------- ###
export CLEO_MACHINE="levante"

process="${1:-condensation}"
config="${2:-4096mib}"
steps="${3:-configure,compile,run}"
example="constthermo2d"
buildtype="cuda"
compilername="gcc"
config_dir="${CLEO_PATH2CLEO}/examples/constthermo2d/src/config/vanilla"

# Kokkos region of each process (see SDMMethods in libs/runcleo/sdmmethods.hpp)
case "${process}" in
  condensation) region="timestep_sdm_microphysics_condensation" ;;
  collisions)   region="timestep_sdm_microphysics_collisions" ;;
  motion)       region="timestep_sdm_movement" ;;
  *) echo "Error: process must be condensation, collisions or motion, not '${process}'"; exit 1 ;;
esac

# roofline set plus the FLOP and DRAM counters from the JUPITER roofline job
metrics="sm__inst_executed_pipe_xu.avg.pct_of_peak_sustained_active,\
sm__inst_executed_pipe_fma.avg.pct_of_peak_sustained_active,\
sm__inst_executed_pipe_fp64.avg.pct_of_peak_sustained_active,\
sm__cycles_elapsed.avg,sm__cycles_elapsed.avg.per_second,\
sm__sass_thread_inst_executed_op_dadd_pred_on.sum,\
sm__sass_thread_inst_executed_op_dfma_pred_on.sum,\
sm__sass_thread_inst_executed_op_dmul_pred_on.sum,\
sm__sass_thread_inst_executed_op_fadd_pred_on.sum,\
sm__sass_thread_inst_executed_op_ffma_pred_on.sum,\
sm__sass_thread_inst_executed_op_fmul_pred_on.sum,\
dram__bytes.sum,dram__bytes.sum.per_second"

mkdir -p "${ncu_output}"
report="${ncu_output}/constthermo2d_${process}_${config}_feistel"
# all timesteps: no kernel count limit (-c) and no --kill
export CLEO_RUN_PREFIX="${ncu_bin} --nvtx --nvtx-include ${region}/ \
--replay-mode kernel --cache-control none --set roofline --metrics ${metrics} \
--target-processes all -f -o ${report}"
### -------------------------------------------------------- ###

source "${CLEO_PATH2CLEO}/scripts/common/run_jobs.sh"

export CLEO_CONFIG="${config_dir}/const2d_${config}.yaml"
build_name="build_const2d_${config}_roofline_${process}_feistel"
export CLEO_PATH2BUILD="${CLEO_BUILDROOT}/${build_name}/"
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
  sed "s|build_const2d_${config}_cpu/bin|${build_name}/bin|g" \
    "${cpu_config}" > "${CLEO_PATH2BUILD}/tmp/const2d_config.yaml"
fi

echo "=== roofline: ${process} (NVTX range ${region}/), config ${config} ==="
echo "=== build:    ${CLEO_PATH2BUILD} ==="
echo "=== report:   ${report}.ncu-rep ==="
echo "KOKKOS_TOOLS_LIBS=${KOKKOS_TOOLS_LIBS}"
(cd "${CLEO_PATH2BUILD}" && run_cleo_jobs "${steps}" "${example}" "${buildtype}" "${compilername}")

# export the report as CSV (one row per kernel launch, one column per metric)
if [[ -f "${report}.ncu-rep" ]]; then
  "${ncu_bin}" --import "${report}.ncu-rep" --csv --page raw > "${report}.csv"
  echo "=== csv:      ${report}.csv ==="
fi
