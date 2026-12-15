# mask-base-prodes.R -- PRODES Cerrado burned on the LULCBR grid, once.
# Use when: before mask-post-processing-v17.R, once per PRODES edition; needs mask-base-lulcbr.R.
#
# Links the vector, its legend and INPE raster of <sources>/prodes/ (or
# <sources>/prodes.gpkg, .qml, .tif) to inputs/prodes.*, checks their sha256 and
# runs restoreutils::prepare_prodes_cerrado() on the grid of the LULCBR of 2016
# (only its geometry is used). The result is the folder
# <stage>/prodes_cerrado/<version>, which load_prodes_cerrado() reads. A missing
# file is fetched by restoreutils::download_prodes_cerrado().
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
version <- "v1"
sources_dir <- cer_sources_dir()

# Hardware - Multicores
multicores <- cer_int("CERRADO_CORES", 4)

# Hardware - Memory size
memsize <- cer_int("CERRADO_MEMSIZE", 8)


#
# 1. Link the files, fetching what is missing
#
prodes_files <- list(
  prodes.gpkg = c(as.character(sources_dir / "prodes" / "prodes_biome_cerrado_*.gpkg"), as.character(sources_dir / "prodes.gpkg")),
  prodes.qml  = c(as.character(sources_dir / "prodes" / "prodes_cerrado_*.qml"), as.character(sources_dir / "prodes.qml")),
  prodes.tif  = c(as.character(sources_dir / "prodes" / "prodes_cerrado_*.tif"), as.character(sources_dir / "prodes.tif"))
)
if (length(Sys.glob(unlist(prodes_files))) < length(prodes_files)) {
  restoreutils::download_prodes_cerrado(output_dir = sources_dir / "prodes")
}
for (name in names(prodes_files)) {
  src <- cer_find(prodes_files[[name]], name)
  cer_check_sha256(src)
  cer_link(src, cer_inputs_dir() / name)
}


#
# 2. Burn PRODES on the LULCBR grid
#
cer_set_stage_dirs()
unlink(cer_stage_dir() / "prodes_cerrado", recursive = TRUE)

# a private folder for the reference: the maps stage stages the corrected LULCBR itself
reference_base <- cer_stage_dir() / "prodes_reference"
unlink(reference_base, recursive = TRUE)
Sys.setenv(RESTOREPLUS_MASK_LULCBR_CERRADO_BASE_DIR = reference_base)
cer_stage_one(reference_base, cer_input("lulcbr_2016.tif"), "LULCBR", 2016, version)
reference <- restoreutils::load_lulcbr_cerrado(
  2016, version = version, multicores = multicores, memsize = memsize
)

restoreutils::prepare_prodes_cerrado(
  reference = reference, gpkg = cer_input("prodes.gpkg"), qml = cer_input("prodes.qml"),
  raw_raster = cer_input("prodes.tif"), version = version,
  multicores = multicores, memsize = memsize
)
