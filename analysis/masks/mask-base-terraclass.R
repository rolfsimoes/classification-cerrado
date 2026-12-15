# mask-base-terraclass.R -- TerraClass Cerrado editions and the harmonized TerraClass of 2024.
# Use when: before mask-post-processing-v17.R, once per TerraClass edition; needs mask-base-lulcbr.R.
#
# Links <sources>/terraclass/CER.<year>.M.tif (or <sources>/terraclass_<year>.tif) of
# 2018, 2020, 2022 and 2024 to inputs/terraclass_<year>.tif and checks their sha256.
# Then it writes <masks>/terraclass/tc_harmonized_<last year>.tif, the last edition
# on the grid of the LULCBR of that year, which the crop correction reads. A missing
# edition is fetched by restoreutils::download_terraclass_cerrado().
#
# Environment variables (each replaces the literal below it):
#   CERRADO_MASKS_DIR, CERRADO_SOURCES_DIR, CERRADO_MANIFEST   see helpers-cerrado.R
#   CERRADO_CORES      number of workers (default 4)
#   CERRADO_MEMSIZE    memory in GB (default 8)

library(sits)
library(restoreutils)

this_dir <- dirname(normalizePath(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[[1]])))
source(file.path(this_dir, "helpers-cerrado.R"))

#
# General definitions
#
terraclass_years <- c(2018, 2020, 2022, 2024)
sources_dir <- cer_sources_dir()

# Hardware - Multicores
multicores <- cer_int("CERRADO_CORES", 4)

# Hardware - Memory size
memsize <- cer_int("CERRADO_MEMSIZE", 8)


#
# 1. Link the editions, fetching what is missing
#
for (year in terraclass_years) {
  candidates <- c(
    as.character(sources_dir / "terraclass" / sprintf("CER.%d.M.tif", year)),
    as.character(sources_dir / sprintf("terraclass_%d.tif", year))
  )
  if (!any(file.exists(candidates))) {
    restoreutils::download_terraclass_cerrado(
      years = year, output_dir = sources_dir / "terraclass"
    )
  }
  src <- cer_find(candidates, sprintf("TerraClass %d", year))
  cer_check_sha256(src)
  cer_link(src, cer_inputs_dir() / sprintf("terraclass_%d.tif", year))
}


#
# 2. Harmonize the last edition on the LULCBR grid
#
tc_year <- max(terraclass_years)
restoreutils::prepare_terraclass_cerrado_harmonized(
  file = cer_input(sprintf("terraclass_%d.tif", tc_year)),
  reference_file = cer_input(sprintf("lulcbr_%d.tif", tc_year)),
  output_file = cer_masks_dir() / "terraclass" / sprintf("tc_harmonized_%d.tif", tc_year),
  multicores = multicores,
  memsize = memsize
)
