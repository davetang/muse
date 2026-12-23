#!/usr/bin/env bash

set -euo pipefail

version=4.6.2
rstudio_image=davetang/rstudio:${version}
container_name=rstudio_muse
port=7777
path=$(realpath $(dirname $0)/..)
package_dir=${path}/r_packages_${version}

if [[ ! -d ${package_dir} ]]; then
   mkdir ${package_dir}
fi

# Keep the host paths used by cellranger.sh and the notebook identical.
# Create the directory as the host user so RStudio can download missing inputs.
cellranger_dir=/mnt/data/cellranger
cellranger_mount=()
if [[ -d "$cellranger_dir" ]] || { [[ -w /mnt/data ]] && mkdir -p "$cellranger_dir"; }; then
   cellranger_mount=(--mount "type=bind,src=$cellranger_dir,dst=$cellranger_dir")
else
   echo "Skipping Cell Ranger data. To use that notebook, create $cellranger_dir on the host and restart the container." >&2
fi

docker run -d \
   --rm \
   -p ${port}:8787 \
   --name ${container_name} \
   -v ${package_dir}:/packages \
   -v ${HOME}/data:/data \
   -v /data:/data2 \
   -v /mnt/data/10x/:/data3 \
   -v ${path}:/home/rstudio/muse \
   "${cellranger_mount[@]}" \
   -e PASSWORD=password \
   -e USERID=$(id -u) \
   -e GROUPID=$(id -g) \
   ${rstudio_image}

>&2 echo ${container_name} listening on port ${port}
exit 0
