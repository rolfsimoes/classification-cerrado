# mask-base-lulcbr.R -- the class mosaics of the classification as the LULCBR of the SPEC v1.7.
# Use when: the class mosaics of 2016 to 2025 exist (classify-datacubes-bdc.R, step mosaic), before the other mask-base scripts.
#
# Links the mosaic of each year to inputs/lulcbr_<year>.tif and stops unless the
# ten years have the same extent and size: the post-processing reads them as one
# grid. A year is looked for as <CERRADO_LULCBR_DIR>/lulcbr_<year>.tif (a flat
# folder, for a test window), else as the one tif of
# <classifications dir>/<version>/<year>/mosaic/.
#
# Environment variables (each replaces the literal below it):
#   CERRADO_MASKS_DIR            see helpers-cerrado.R
#   CERRADO_LULCBR_DIR           folder with lulcbr_<year>.tif (default none)
#   CERRADO_CLASSIFICATIONS_DIR  as classify-datacubes-bdc.R
#   CERRADO_CLASS_VERSION        as classify-datacubes-bdc.R

library(sits)
library(restoreutils)

this_dir <- dirname(normalizePath(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[[1]])))
source(file.path(this_dir, "helpers-cerrado.R"))

#
# General definitions
#
lulcbr_years <- 2016:2025
lulcbr_dir <- cer_env("CERRADO_LULCBR_DIR", "")
classifications_dir <- fs::path(cer_env(
  "CERRADO_CLASSIFICATIONS_DIR", as.character(restoreutils::project_classifications_dir())
))
classification_version <- cer_env("CERRADO_CLASS_VERSION", "tempcnn-cer-v16b-raster")


#
# 1. Link the mosaics
#
grids <- list()
for (year in lulcbr_years) {
  candidates <- if (nzchar(lulcbr_dir)) {
    file.path(lulcbr_dir, sprintf("lulcbr_%d.tif", year))
  } else {
    as.character(classifications_dir / classification_version / as.character(year) / "mosaic" / "*.tif")
  }
  src <- cer_find(candidates, sprintf("LULCBR %d", year))
  cer_link(src, cer_inputs_dir() / sprintf("lulcbr_%d.tif", year))
  r <- terra::rast(src)
  grids[[as.character(year)]] <- c(dim(r)[1:2], as.vector(terra::ext(r)))
  cer_say("lulcbr ", year, ": ", src)
}


#
# 2. One grid
#
if (length(unique(lapply(grids, signif, 12))) != 1L) {
  stop("the class mosaics do not share one grid")
}
