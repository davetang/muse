# GSE250411 single-cell PBMC counts

[GEO study design](https://www.ncbi.nlm.nih.gov/geo/query/acc.cgi?acc=GSE250411) · [Sample metadata](https://ftp.ncbi.nlm.nih.gov/geo/series/GSE250nnn/GSE250411/matrix/GSE250411_series_matrix.txt.gz) · [File list](https://ftp.ncbi.nlm.nih.gov/geo/series/GSE250nnn/GSE250411/suppl/filelist.txt)

Single-cell RNA-seq of peripheral blood mononuclear cells (PBMCs) from fraternal twin brothers, one of whom has an IARS1 disorder. The notebook [analysis/gse250411.Rmd](../../analysis/gse250411.Rmd) ([rendered page](https://davetang.github.io/muse/gse250411.html)) uses these counts to compare the brothers' CD14+ monocytes.

## Why these samples

The GEO series is titled *Isoleucyl-tRNA synthetase 1 novel mutation promotes deposition of pulmonary surfactant through stabilizing Cathepsin Z [scRNA-seq]*. IARS1 encodes isoleucyl-tRNA synthetase, the enzyme that attaches isoleucine to its transfer RNA. The study summary describes four families with seven IARS1 variants, associated with growth retardation, fatty liver, intellectual disability and severe pulmonary alveolar proteinosis, a lung disease in which surfactant builds up because alveolar macrophages fail to clear it. The affected brother is patient 4 in the study.

The summary reports that these PBMC data, together with lung metabolomics in mutant mice, pointed to disrupted phagosome, lysosome, cholesterol and fatty acid metabolism pathways. In a paper from the same group, [Zhou et al. (2026)](https://doi.org/10.1186/s12931-026-03792-2) found that IARS1 mutation impairs the lysosomal breakdown of surfactant in mouse alveolar macrophages, partly through cathepsin Z (CTSZ). The paper's abstract does not mention these PBMC data.

Monocytes are the macrophages' closest relatives in blood, which is why the notebook focuses on them. These samples contain blood cells only, so they cannot show how well lung macrophages clear surfactant.

## Samples

The two donors are fraternal twin brothers, and GEO reports no treatment for either sample. PBMCs were isolated by density gradient centrifugation, and both libraries were made with 10x Chromium 5′ kits and sequenced on an Illumina NovaSeq 6000. With one donor per group, donor and disease status are confounded, so any comparison describes this pair only.

| Directory | GEO sample | Original prefix | Donor | Barcodes | Median UMIs | Median genes detected |
|---|---|---|---|---:|---:|---:|
| control | [GSM7978791](https://www.ncbi.nlm.nih.gov/geo/query/acc.cgi?acc=GSM7978791) | GSM7978791_P2 | Healthy brother | 11,468 | 4,837 | 1,684 |
| disease | [GSM7978790](https://www.ncbi.nlm.nih.gov/geo/query/acc.cgi?acc=GSM7978790) | GSM7978790_P1 | Brother with an IARS1 disorder (patient 4) | 13,400 | 4,758 | 1,682 |

These summaries use the deposited integer counts before additional QC. Both matrices have the same 36,601 features in the same order. GEO lists the genome assembly as hg18, but the features are Ensembl gene IDs and 36,601 is the gene count of 10x's GRCh38-2020-A reference, so the hg18 entry looks like a metadata error. The submitters labelled cells with SingleR, but the archive provides no cell-type labels. Check QC and annotate both samples before comparing expression within a shared population such as classical monocytes; the notebook does both.

## Download from GEO

Run the [download script](../../script/download_gse250411.sh) from the project root.

```sh
./script/download_gse250411.sh
```

The script uses Bash, curl, tar and sha256sum. It checks all six files and skips the download if they match. If any file is missing or has changed, it downloads the [GEO archive](https://ftp.ncbi.nlm.nih.gov/geo/series/GSE250nnn/GSE250411/suppl/GSE250411_RAW.tar) and verifies the replacement files before installing them. The count directories are excluded from Git.

## Load from the project root

The named directories tell Seurat to prefix barcodes by sample. This matters because 212 barcode sequences occur in both libraries.

```r
paths <- c(control = "data/GSE250411/control", disease = "data/GSE250411/disease")
counts <- Seurat::Read10X(data.dir = paths)
stopifnot(identical(dim(counts), c(36601L, 24868L)), !anyDuplicated(colnames(counts)))
pbmc <- Seurat::CreateSeuratObject(counts = counts, project = "GSE250411")
pbmc$condition <- sub("_.*", "", colnames(pbmc))
table(pbmc$condition)
```
