#!/usr/bin/env bash

# Run the single-library PBMC analysis described in analysis/cell_ranger_2026.Rmd.
set -euo pipefail

data_dir=/mnt/data/cellranger
run_id=pbmc_cr11
cores=${CORES:-4}
mem_gb=${MEM_GB:-56}

if [[ ${1:-} == --help || ${1:-} == -h ]]; then
    cat <<EOF
Usage: [CORES=4 MEM_GB=56] ./script/run_cellranger.sh

Run after script/cellranger.sh has finished. Uses Cell Ranger 11.0.0
from $data_dir or PATH. Repeat the same command to resume a failed run.
Results: $data_dir/$run_id/outs/
Log:     $data_dir/$run_id.log
EOF
    exit 0
fi

fail() {
    echo "Error: $*" >&2
    exit 1
}

(( $# == 0 )) || fail "Unexpected arguments. See --help."
[[ $cores =~ ^[1-9][0-9]*$ && $mem_gb =~ ^[1-9][0-9]*$ ]] ||
    fail "CORES and MEM_GB must be positive integers."
[[ -d "$data_dir" ]] || fail "Missing $data_dir. Run script/cellranger.sh first."
cd "$data_dir"

# Protect extraction and configuration as well as the count run.
exec 9>"$run_id.lock"
flock -n 9 || fail "Another $run_id run is active."
exec > >(tee -a "$run_id.log") 2>&1
SECONDS=0
echo "Started $(date -Is) in $data_dir"
log_finish() {
    local status=$?
    echo "Finished $(date -Is) (exit $status, elapsed ${SECONDS}s)"
}
trap log_finish EXIT

check_outputs() {
    for matrix in raw filtered; do
        local file="$run_id/outs/${matrix}_feature_bc_matrix.h5"
        [[ -s "$file" ]] || fail "Missing or empty output: $file"
    done
}

if [[ -f "$run_id.done" ]]; then
    check_outputs
    echo "Run already complete. Results in $data_dir/$run_id/outs/"
    exit 0
fi

software=cellranger-11.0.0
reference=refdata-gex-GRCh38-2020-A
fastq_id=Chromium_3p_GEX_Human_PBMC
fastqs=${fastq_id}_fastqs
archive=SC3pv3_GEX_Human_PBMC_fastqs.tar

# The downloader renames .part files only after the transfer finishes.
check_archive() {
    local file=$1 expected=$2
    [[ -s "$file" && $(stat -c %s "$file") == "$expected" ]] ||
        fail "Missing or incomplete $file. Finish script/cellranger.sh first."
}

if [[ ! -d "$reference" ]]; then check_archive "$reference.tar.gz" 11448662640; fi
if [[ ! -d "$fastqs" ]]; then check_archive "$archive" 15049472000; fi

# Publish a directory only after tar succeeds, so a retry never uses half an extraction.
extract() (
    local file=$1 directory=$2 staging
    [[ ! -d "$directory" ]] || return 0
    echo "Extracting $file"
    staging=$(mktemp -d .extract.XXXXXXXX)
    trap 'rm -r -- "$staging"' EXIT
    tar -xf "$file" -C "$staging"
    [[ -d "$staging/$directory" ]] || fail "Expected $directory inside $file."
    mv -T "$staging/$directory" "$directory"
)

if [[ -s "$software.tar.gz" || -d "$software" ]]; then
    extract "$software.tar.gz" "$software"
    export PATH="$data_dir/$software:$PATH"
fi
command -v cellranger >/dev/null ||
    fail "Install Cell Ranger 11.0.0 on PATH or supply $data_dir/$software.tar.gz. See script/cellranger.sh --help."
version=$(cellranger --version)
echo "$version"
[[ $version =~ (^|[[:space:]-])11\.0\.0($|[[:space:]]) ]] ||
    fail "Expected Cell Ranger 11.0.0."

extract "$reference.tar.gz" "$reference"
extract "$archive" "$fastqs"
[[ -s "$reference/reference.json" && -s "$reference/star/Genome" ]] ||
    fail "Incomplete reference in $reference."
for r1 in "$fastqs"/"${fastq_id}"_S*_R1_*.fastq.gz; do
    [[ -s "$r1" && -s "${r1/_R1_/_R2_}" ]] || fail "Missing FASTQ pair for $r1."
done

config="$data_dir/$run_id.csv"
cat > "$config.tmp" <<EOF
[gene-expression]
reference,$data_dir/$reference
include-introns,true
create-bam,false

[libraries]
fastq_id,fastqs,feature_types
$fastq_id,$data_dir/$fastqs,Gene Expression
EOF

if [[ -f "$config" ]] && ! cmp -s "$config" "$config.tmp"; then
    fail "Existing $config differs. Compare with $config.tmp before resuming."
fi
mv "$config.tmp" "$config"

# Keep the run ID and directory stable so Cell Ranger can resume its own work.
echo "Running cellranger count with $cores cores and $mem_gb GB RAM"
cellranger count --id="$run_id" --csv="$config" \
    --localcores="$cores" --localmem="$mem_gb"

check_outputs
date -Is > "$run_id.done"
echo "Results in $data_dir/$run_id/outs/"
