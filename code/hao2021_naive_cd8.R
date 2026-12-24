# Can LogNormalize and SCTransform separate naive CD8+ T cells in eight donors?
# Used by analysis/lognormalize_vs_sctransform.Rmd
#
# Data: day 0 cells from GSE164378 (Hao et al. 2021), a 1.2 GB download
# Usage, from the project root:
#   Rscript code/hao2021_naive_cd8.R [data directory] [output CSV] [donors, e.g. P1,P2]
# One donor at a time needs about 6 GB of memory. All eight take over half an hour.

suppressPackageStartupMessages({
  library(tidyverse)
  library(Seurat)
})

args <- commandArgs(trailingOnly = TRUE)
data_dir <- if (length(args) >= 1) args[1] else "data/GSE164378"
out_file <- if (length(args) >= 2) args[2] else "data/hao2021_naive_cd8.csv"
donors <- if (length(args) >= 3) strsplit(args[3], ",")[[1]] else paste0("P", 1:8)

# download ---------------------------------------------------------------------
dir.create(data_dir, showWarnings = FALSE, recursive = TRUE)
options(timeout = 3600)
geo <- "https://ftp.ncbi.nlm.nih.gov/geo"
fetch <- function(url){
  dest <- file.path(data_dir, basename(url))
  if (!file.exists(dest)) {
    download.file(url, paste0(dest, ".part"), mode = "wb")
    file.rename(paste0(dest, ".part"), dest)
  }
  dest
}
parts <- c("barcodes.tsv.gz", "features.tsv.gz", "matrix.mtx.gz")
rna <- sapply(paste0(geo, "/samples/GSM5008nnn/GSM5008737/suppl/GSM5008737_RNA_3P-", parts), fetch)
adt <- sapply(paste0(geo, "/samples/GSM5008nnn/GSM5008738/suppl/GSM5008738_ADT_3P-", parts), fetch)
meta <- read.csv(fetch(paste0(geo, "/series/GSE164nnn/GSE164378/suppl/GSE164378_sc.meta.data_3P.csv.gz")))
names(meta)[1] <- "barcode"
stopifnot(identical(readLines(rna[1]), meta$barcode), identical(readLines(adt[1]), meta$barcode))

# read one donor at a time -----------------------------------------------------
# awk keeps only the donor's cells, so the full matrix is never loaded
read_cells <- function(files, cells){
  id_file <- tempfile()
  triplets <- tempfile()
  on.exit(unlink(c(id_file, triplets)))
  writeLines(as.character(cells), id_file)
  # the first line that isn't a comment holds the dimensions
  awk <- "NR==FNR{d[$1];next} /^%/{next} !h{h=1;next} ($2 in d)"
  system(sprintf("gzip -dc '%s' | awk '%s' '%s' - > '%s'", files[3], awk, id_file, triplets))
  x <- data.table::fread(triplets)
  genes <- make.unique(read.table(files[2], sep = "\t")[, 1])
  Matrix::sparseMatrix(
    x$V1, match(x$V2, cells), x = as.numeric(x$V3),
    dims = c(length(genes), length(cells)), dimnames = list(genes, meta$barcode[cells])
  )
}

# workflows --------------------------------------------------------------------
run_log <- function(x, n){
  NormalizeData(x, verbose = FALSE) |>
    FindVariableFeatures(nfeatures = n, verbose = FALSE) |>
    ScaleData(verbose = FALSE) |>
    RunPCA(verbose = FALSE)
}
run_sct <- function(x, n){
  SCTransform(x, variable.features.n = n, verbose = FALSE) |>
    RunPCA(verbose = FALSE)
}
without_cd8b <- function(x){
  VariableFeatures(x) <- setdiff(VariableFeatures(x), "CD8B")
  RunPCA(x, verbose = FALSE)
}

# the cluster with the highest F1 score
score <- function(clusters, truth, name){
  size <- table(clusters)
  hits <- table(clusters, factor(truth, c(FALSE, TRUE)))[, "TRUE"]
  best <- which.max(2 * hits / (size + sum(truth)))
  setNames(data.frame(hits[[best]] / sum(truth), hits[[best]] / size[[best]]),
           paste0(name, c("_found", "_pure")))
}

score_donor <- function(counts, protein, label, donor, abundance){
  if (abundance == "2%") {
    # randomly remove naive CD8+ T cells until they are about 2% of the cells
    set.seed(20200712)
    naive <- which(protein | label)
    n_keep <- min(length(naive), round(0.02 * sum(!(protein | label)) / 0.98))
    keep <- setdiff(seq_along(protein), setdiff(naive, sample(naive, n_keep)))
    counts <- counts[, keep]
    protein <- protein[keep]
    label <- label[keep]
  }
  x <- CreateSeuratObject(counts, min.cells = 3)
  runs <- list(log_2000 = run_log(x, 2000), log_3000 = run_log(x, 3000),
               sct_2000 = run_sct(x, 2000), sct_3000 = run_sct(x, 3000))

  expand_grid(run = names(runs), cd8b = c(TRUE, FALSE)) |>
    pmap(function(run, cd8b){
      y <- if (cd8b) runs[[run]] else without_cd8b(runs[[run]])
      y <- FindNeighbors(y, dims = 1:30, verbose = FALSE)
      map(c(0.5, 0.8, 1.2, 2), function(res){
        clusters <- Idents(FindClusters(y, resolution = res, verbose = FALSE))
        cbind(
          data.frame(donor, abundance, run, cd8b, resolution = res, cells = ncol(x),
                     median_umis = median(x$nCount_RNA), naive_protein = sum(protein), naive_label = sum(label)),
          score(clusters, protein, "protein"), score(clusters, label, "label")
        )
      }) |> list_rbind()
    }) |>
    list_rbind()
}

results <- map(donors, function(d){
  message(d)
  cells <- which(meta$donor == d & meta$time == 0)
  counts <- read_cells(rna, cells)
  stopifnot(all(Matrix::colSums(counts) == meta$nCount_RNA[cells]))
  p <- log10(as.matrix(read_cells(adt, cells)) + 1)
  protein <- p["CD3-1", ] > 1.3 & p["CD8", ] > 1.7 & p["CD27", ] > 1.7 &
    p["CD45RA", ] > 1.25 & p["CD45RO", ] < 1.2
  label <- meta$celltype.l2[cells] == "CD8 Naive"
  map(c("all", "2%"), \(a) score_donor(counts, protein, label, d, a)) |> list_rbind()
}) |>
  list_rbind() |>
  mutate(across(ends_with(c("_found", "_pure")), \(x) round(x, 4)))

write.csv(results, out_file, row.names = FALSE)
