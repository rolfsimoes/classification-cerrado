# mask-base-ghsl.R -- GHSL built-up surface of 2015, the Urban of 2016 and 2017.
# Use when: before mask-post-processing-v17.R, once per GHSL release.
#
# One file <sources>/ghsl_2015.tif is linked as inputs/ghsl_2015.tif. The tiles
# <sources>/ghsl/GHS_BUILT_S_E2015_*.tif of the server are joined in a VRT,
# inputs/ghsl_2015.vrt. Each file is checked against the manifest. Tiles that are
# missing are fetched by restoreutils::download_ghsl_cerrado().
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
ghsl_epoch <- 2015
sources_dir <- cer_sources_dir()
tiles_pattern <- as.character(sources_dir / "ghsl" / sprintf("GHS_BUILT_S_E%d_*.tif", ghsl_epoch))
flat_file <- as.character(sources_dir / sprintf("ghsl_%d.tif", ghsl_epoch))


#
# 1. Link or join
#
unlink(as.character(cer_inputs_dir() / sprintf("ghsl_%d.%s", ghsl_epoch, c("tif", "vrt"))))
if (file.exists(flat_file)) {
  cer_check_sha256(flat_file)
  cer_link(flat_file, cer_inputs_dir() / sprintf("ghsl_%d.tif", ghsl_epoch))
} else {
  if (length(Sys.glob(tiles_pattern)) == 0L) {
    restoreutils::download_ghsl_cerrado(epoch = ghsl_epoch, output_dir = sources_dir / "ghsl")
  }
  tiles <- Sys.glob(tiles_pattern)
  if (length(tiles) == 0L) stop("no GHSL tile for ", ghsl_epoch, " in ", tiles_pattern)
  for (tile in tiles) cer_check_sha256(tile)
  fs::dir_create(cer_inputs_dir())
  vrt <- cer_inputs_dir() / sprintf("ghsl_%d.vrt", ghsl_epoch)
  sf::gdal_utils(
    util = "buildvrt", source = tiles, destination = as.character(vrt), quiet = TRUE
  )
  cer_say("ghsl ", ghsl_epoch, ": ", length(tiles), " tiles in ", vrt)
}
