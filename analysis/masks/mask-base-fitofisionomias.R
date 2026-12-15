# mask-base-fitofisionomias.R -- the Fitofisionomias synthesis, from the LULCBR as the classification made it.
# Use when: before mask-post-processing-v17.R, after mask-base-lulcbr.R, once per set of class mosaics.
#
# Votes the natural classes of the ten LULCBR years 2016 to 2025 (the raw
# mosaics, never the crop-corrected ones) into <masks>/fitofisionomias/fito_<version>.tif.
#
# Environment variables (each replaces the literal below it):
#   CERRADO_MASKS_DIR  see helpers-cerrado.R
#   CERRADO_CORES      number of workers (default 4)
#   CERRADO_MEMSIZE    memory in GB (default 8)

library(sits)
library(restoreutils)

this_dir <- dirname(normalizePath(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[[1]])))
source(file.path(this_dir, "helpers-cerrado.R"))

#
# General definitions
#
fito_years <- 2016:2025

# Hardware - Multicores
multicores <- cer_int("CERRADO_CORES", 4)

# Hardware - Memory size
memsize <- cer_int("CERRADO_MEMSIZE", 8)


#
# 1. Synthesis
#
fito_file <- restoreutils::reclassify_cer_fitofisionomias(
  lulcbr_files = vapply(fito_years, function(y) as.character(cer_input(sprintf("lulcbr_%d.tif", y))), character(1)),
  output_dir = cer_masks_dir() / "fitofisionomias",
  multicores = multicores,
  memsize = memsize
)
cer_say("fitofisionomias: ", fito_file)
