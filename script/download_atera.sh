#!/usr/bin/env bash

# Inputs for analysis/seurat_atera.Rmd
#
# Download only the files that Seurat reads from the Atera FFPE human kidney bundle:
# 15.7 GB instead of 45.7 GB. The bundle is a zip file, but the files inside it are not
# compressed, so each one is a continuous range of bytes that can be requested separately.
# https://www.10xgenomics.com/datasets/atera-wta-ffpe-human-nd-kidney
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
data_dir=${1:-$root/data/atera_kidney}

sample=Atera_v1_WTA_Kidney_non_diseased_FFPE
url="https://cf.10xgenomics.com/samples/atera/1.0.4/$sample/${sample}_outs.zip"
bundle_bytes=45720445144

# file, position of its first byte in the bundle, size in bytes
files=(
    "experiment.spatial 5160509744 2896"
    "metrics_summary_RnD_S2_S2B_kidney_ND.csv 45711323836 4306"
    "cells.zarr.zip 3545559725 512038495"
    "csc_cell_feature_matrix.zarr.zip 4057598310 1066451400"
    "cell_feature_matrix.zarr.zip 2205126876 1340432777"
    "transcripts.zarr.zip 32917441219 12793882519"
)

size_of() {
    if [[ -f "$1" ]]; then stat -c %s "$1"; else echo 0; fi
}

mkdir -p "$data_dir"

# Count finished files and resumable transfers towards the space required.
needed=0
for entry in "${files[@]}"; do
    read -r file _ size <<< "$entry"
    if (( $(size_of "$data_dir/$file") != size )); then
        needed=$((needed + size - $(size_of "$data_dir/$file.part")))
    fi
done
if (( needed == 0 )); then
    echo "All files are already in $data_dir"
    exit 0
fi
if (( needed > $(df -B1 --output=avail "$data_dir" | tail -n 1) )); then
    echo "Not enough free space in $data_dir: need $((needed / 1000000000 + 1)) GB" >&2
    exit 1
fi

# The positions above are only correct for this version of the bundle.
current_bytes=$(curl --fail --silent --show-error --location --head "$url" |
    tr -d '\r' | awk 'tolower($1) == "content-length:" {size = $2} END {print size}')
if [[ "$current_bytes" != "$bundle_bytes" ]]; then
    echo "The bundle has changed since this script was written. Download it from" >&2
    echo "https://www.10xgenomics.com/datasets/atera-wta-ffpe-human-nd-kidney" >&2
    exit 1
fi

# Keep incomplete downloads under a different name so R never opens them.
download() {
    local file=$1 first=$2 size=$3 part="$data_dir/$1.part" have attempt
    if (( $(size_of "$data_dir/$file") == size )); then
        echo "Using existing $file" >&2
        return
    fi
    for attempt in {1..10}; do
        have=$(size_of "$part")
        if (( have >= size )); then break; fi
        echo "Downloading $file ($(( (size - have) / 1000000 )) MB left)" >&2
        # --max-filesize stops curl if the server ignores the range and sends everything
        curl --fail --location --progress-bar --max-filesize "$((size - have))" \
            --range "$((first + have))-$((first + size - 1))" "$url" >> "$part" || sleep "$attempt"
    done
    if (( $(size_of "$part") != size )); then
        echo "Unexpected size for $part. Run the script again to resume, or move it aside and retry." >&2
        exit 1
    fi
    if [[ "$file" == *.zip ]] && command -v unzip > /dev/null; then
        echo "Checking $file" >&2
        if ! unzip -tqq "$part" >&2; then
            echo "$part is damaged. Move it aside and retry." >&2
            exit 1
        fi
    fi
    mv "$part" "$data_dir/$file"
}

for entry in "${files[@]}"; do
    read -r file first size <<< "$entry"
    download "$file" "$first" "$size"
done
echo "The files are ready in $data_dir" >&2
