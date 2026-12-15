# mask-base-mapbiomas.R -- MapBiomas Collection 10 of 2016 and 2017, the Urban and Mining of the years with no TerraClass.
# Use when: before mask-post-processing-v17.R, once per MapBiomas collection.
#
# Links <sources>/mapbiomas/brazil_coverage_<year>.tif (or <sources>/mapbiomas_<year>.tif)
# to inputs/mapbiomas_<year>.tif and checks its sha256 against the manifest. A
# missing file is fetched by restoreutils::download_mapbiomas_cerrado().
#
# Environment variables (each replaces the literal below it):
#   CERRADO_MASKS_DIR, CERRADO_SOURCES_DIR, CERRADO_MANIFEST   see helpers-cerrado.R

library(sits)
library(restoreutils)

this_dir <- dirname(normalizePath(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[[1]])))
source(file.path(this_dir, "helpers-cerrado.R"))

#
# General definitions
#
mapbiomas_years <- c(2016, 2017)
sources_dir <- cer_sources_dir()


#
# 1. Link the files, fetching what is missing
#
for (year in mapbiomas_years) {
  candidates <- c(
    as.character(sources_dir / "mapbiomas" / sprintf("brazil_coverage_%d.tif", year)),
    as.character(sources_dir / sprintf("mapbiomas_%d.tif", year))
  )
  if (!any(file.exists(candidates))) {
    restoreutils::download_mapbiomas_cerrado(
      years = year, output_dir = sources_dir / "mapbiomas"
    )
  }
  src <- cer_find(candidates, sprintf("MapBiomas %d", year))
  cer_check_sha256(src)
  cer_link(src, cer_inputs_dir() / sprintf("mapbiomas_%d.tif", year))
}
