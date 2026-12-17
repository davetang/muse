#!/usr/bin/env bash
# Download the two GSE250411 PBMC libraries in Seurat Read10X format.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
data_dir="$root/data/GSE250411"
url=https://ftp.ncbi.nlm.nih.gov/geo/series/GSE250nnn/GSE250411/suppl/GSE250411_RAW.tar

# SHA-256 hashes of the six compressed files from the original GEO deposit.
verify_counts() (
    cd "$1"
    sha256sum -c <<'CHECKSUMS'
674a6605ea370f1f6b5890afd4f4f5d11a5e9d0069f072d9882d0e2e5b38da9f  control/barcodes.tsv.gz
d16348c6050890770de0e80e7e19b359bde60e733339402877921cd4b49acb2a  control/features.tsv.gz
dcde758d8502a95dc202cbd8499db375a6b98919b2053a21870d7ff29ddd809e  control/matrix.mtx.gz
137f1c434b2c6fc9966219f777388145b99f81157081bc417e8d01934358719c  disease/barcodes.tsv.gz
8bae1b7cefdb395d40b28fb81d0adae37de0e0579f8f2a464278071fac9a5901  disease/features.tsv.gz
8b7d5375cec73a865a86ad150d56f48b3fea70041974bd8e704f662b91b5cf52  disease/matrix.mtx.gz
CHECKSUMS
)

mkdir -p "$data_dir"
if verify_counts "$data_dir" >/dev/null 2>&1; then
    echo "GSE250411 is already downloaded and verified."
    exit 0
fi

# Stage the download so a failed transfer leaves the existing counts intact.
stage=$(mktemp -d "$data_dir/.download.XXXXXXXX")
cleanup() {
    for file in "$stage/counts.tar" "$stage/"*/*.gz; do
        if [[ -f "$file" ]]; then unlink "$file"; fi
    done
    rmdir "$stage/control" "$stage/disease" "$stage"
}
trap cleanup EXIT
mkdir "$stage/control" "$stage/disease"
echo "Downloading GSE250411 from GEO..."
curl -fsSL --retry 3 -o "$stage/counts.tar" "$url"

for file in barcodes.tsv.gz features.tsv.gz matrix.mtx.gz; do
    tar -xOf "$stage/counts.tar" "GSM7978791_P2_$file" > "$stage/control/$file"
    tar -xOf "$stage/counts.tar" "GSM7978790_P1_$file" > "$stage/disease/$file"
done
verify_counts "$stage"

for sample in control disease; do
    mkdir -p "$data_dir/$sample"
    mv "$stage/$sample/"*.gz "$data_dir/$sample/"
done
echo "GSE250411 is ready in $data_dir."
