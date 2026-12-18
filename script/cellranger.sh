#!/usr/bin/env bash

# Inputs for analysis/cell_ranger_2026.Rmd
set -euo pipefail

data_dir=/mnt/data/cellranger

usage() {
    cat <<EOF
Usage: script/cellranger.sh [--baseline-only]

Download directory: $data_dir
Download the published Cell Ranger 7.0.1 PBMC matrices and QC reports (58 MB).
By default also download the Chromium FASTQs and GRCh38-2020-A (26.5 GB).
To include Cell Ranger itself, set CELLRANGER_URL to a fresh 11.0.0 .tar.gz
download link from https://www.10xgenomics.com/support/software/cell-ranger/downloads
EOF
}

case "$*" in
    --help|-h) usage; exit 0 ;;
    ""|--baseline-only) ;;
    *) usage >&2; exit 2 ;;
esac

mkdir -p "$data_dir"
cd "$data_dir"

# Keep incomplete downloads under a different name so R never opens them.
download() {
    local url=$1 file=$2 expected=${3:-} source=$2
    if [[ -s "$file" ]]; then
        echo "Using existing $file" >&2
    else
        source="$file.part"
        echo "Downloading $file" >&2
        curl --fail --location --retry 3 --continue-at - --progress-bar \
            --output "$source" "$url"
    fi
    if [[ ! -s "$source" ]] || [[ -n "$expected" && $(wc -c < "$source") -ne "$expected" ]]; then
        echo "Unexpected size for $source. Move it aside and retry." >&2
        exit 1
    fi
    if [[ "$source" != "$file" ]]; then
        mv "$source" "$file"
    fi
}

# https://www.10xgenomics.com/datasets/5k-human-pbmcs-3-v3-1-chromium-controller-3-1-standard
sample=SC3pv3_GEX_Human_PBMC
base="https://cf.10xgenomics.com/samples/cell-exp/7.0.1/$sample"
download_sample() {
    local file="${sample}_$1"
    download "$base/$file" "$file" "$2"
}

download_sample filtered_feature_bc_matrix.h5 21005842
download_sample raw_feature_bc_matrix.h5 34092412
download_sample metrics_summary.csv 652
download_sample web_summary.html 3318762

if [[ ${1:-} == --baseline-only ]]; then
    exit 0
fi

fastqs="${sample}_fastqs.tar"
reference=refdata-gex-GRCh38-2020-A.tar.gz
fastq_bytes=15049472000
reference_bytes=11448662640

# Count cached archives and resumable transfers towards the space required.
needed=$((fastq_bytes + reference_bytes))
for file in "$fastqs" "$reference"; do
    if [[ -s "$file" ]]; then
        needed=$((needed - $(stat -c %s "$file")))
    elif [[ -f "$file.part" ]]; then
        needed=$((needed - $(stat -c %s "$file.part")))
    fi
done
if (( needed > $(df -B1 --output=avail . | tail -n 1) )); then
    echo "Insufficient space for the FASTQs and reference. The baseline files are ready." >&2
    exit 1
fi

download "$base/$fastqs" "$fastqs" "$fastq_bytes"
download "https://cf.10xgenomics.com/supp/cell-exp/$reference" "$reference" "$reference_bytes"

if [[ -n ${CELLRANGER_URL:-} ]]; then
    download "$CELLRANGER_URL" cellranger-11.0.0.tar.gz
elif [[ ! -s cellranger-11.0.0.tar.gz ]] && ! command -v cellranger >/dev/null; then
    echo "Data ready. See --help to download Cell Ranger itself." >&2
fi
