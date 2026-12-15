# helpers-cerrado.R -- shared by the Cerrado mask scripts (mask-base-*.R and
# mask-post-processing-v17.R). Sourced, never run.
# Use when: a mask script of the Cerrado needs its folders, a source file or a staged cube.
#
# Folders under CERRADO_MASKS_DIR (default <restoreutils::project_masks_dir()>/cerrado):
#   inputs/       lulcbr_<N>.tif 2016-2025, mapbiomas_<N>.tif 2016 and 2017,
#                 terraclass_<N>.tif 2018, 2020, 2022 and 2024, prodes.gpkg,
#                 prodes.qml, prodes.tif, ghsl_2015.tif (or .vrt): links to the sources
#   stage/        the folders restoreutils loaders read, one per source
#   terraclass/   the harmonized TerraClass
#   fitofisionomias/, crop_correction/, corrected/, work/, maps_raw/, maps/
#
# Environment variables read here:
#   CERRADO_MASKS_DIR    the folder above
#   CERRADO_SOURCES_DIR  the outside data, as the server `in/` (mapbiomas/, terraclass/,
#                        prodes/, ghsl/) or flat as a test window (default data/raw)
#   CERRADO_MANIFEST     tab list "sha256 bytes path ..." of the files in the sources folder
#                        (default <sources>/MANIFEST.tsv, if it exists)

cer_env <- function(name, default) {
  value <- Sys.getenv(name, unset = "")
  if (nzchar(value)) value else default
}
cer_int <- function(name, default) as.integer(cer_env(name, as.character(default)))
cer_say <- function(...) message(format(Sys.time(), "%Y-%m-%d %H:%M:%S"), " | ", ...)

cer_masks_dir <- function() {
  fs::path(cer_env("CERRADO_MASKS_DIR", as.character(fs::path(restoreutils::project_masks_dir()) / "cerrado")))
}
cer_inputs_dir <- function() cer_masks_dir() / "inputs"
cer_stage_dir <- function() cer_masks_dir() / "stage"
cer_sources_dir <- function() fs::path(cer_env("CERRADO_SOURCES_DIR", "data/raw"))

# the folders the restoreutils loaders read (RESTOREPLUS_MASK_*_BASE_DIR), one per source
cer_set_stage_dirs <- function() {
  base <- cer_stage_dir()
  Sys.setenv(
    RESTOREPLUS_MASK_LULCBR_CERRADO_BASE_DIR = base / "lulcbr_cerrado",
    RESTOREPLUS_MASK_MAPBIOMAS_CERRADO_BASE_DIR = base / "mapbiomas_cerrado",
    RESTOREPLUS_MASK_TERRACLASS_BASE_DIR = base / "terraclass",
    RESTOREPLUS_MASK_PRODES_CERRADO_BASE_DIR = base / "prodes_cerrado",
    RESTOREPLUS_MASK_FITOFISIONOMIAS_CERRADO_BASE_DIR = base / "fitofisionomias_cerrado"
  )
  invisible(base)
}

# cer_link SRC DEST: DEST is a link to SRC, replaced if it exists
cer_link <- function(src, dest) {
  fs::dir_create(fs::path_dir(dest))
  unlink(dest)
  if (!file.symlink(fs::path_abs(src), dest)) stop("cannot link ", dest)
  invisible(dest)
}

# cer_find CANDIDATES WHAT: the one existing file of CANDIDATES (paths or globs)
cer_find <- function(candidates, what) {
  hits <- unique(unlist(lapply(candidates, Sys.glob)))
  if (length(hits) != 1L) {
    stop(what, ": expected one file, found ", length(hits), " in ", paste(candidates, collapse = " | "))
  }
  hits
}

# cer_check_sha256 FILE: stops when FILE is in the manifest with another sha256;
# silent when there is no manifest or the file is not in it
cer_check_sha256 <- function(file) {
  sources <- cer_sources_dir()
  manifest <- cer_env("CERRADO_MANIFEST", as.character(sources / "MANIFEST.tsv"))
  if (!file.exists(manifest)) return(invisible(NA))
  rel <- as.character(fs::path_rel(fs::path_abs(file), fs::path_abs(sources)))
  rows <- strsplit(grep("^[0-9a-f]{64}\t", readLines(manifest, warn = FALSE), value = TRUE), "\t")
  want <- vapply(Filter(function(r) length(r) >= 3L && r[[3]] == rel, rows), function(r) r[[1]], "")
  if (length(want) == 0L) return(invisible(NA))
  got <- strsplit(system2("sha256sum", shQuote(file), stdout = TRUE), " ")[[1]][[1]]
  if (!identical(got, want[[1]])) stop("sha256 of ", file, " is ", got, ", the manifest has ", want[[1]])
  cer_say("sha256 ok: ", rel)
  invisible(TRUE)
}

# cer_stage_one BASE SRC TAG YEAR VERSION: SRC as the file the loaders of restoreutils
# read, <tag>_FIX_MOSAIC_<year>-01-01_<year>-12-31_class_<version>.tif under BASE/VERSION/YEAR
cer_stage_one <- function(base, src, tag, year, version) {
  dest_dir <- fs::path(base) / version / as.character(year)
  dest <- dest_dir / sprintf("%s_FIX_MOSAIC_%d-01-01_%d-12-31_class_%s.tif", tag, year, year, version)
  cer_link(src, dest)
}

# cer_input NAME: a file of inputs/, stopping when it is missing
cer_input <- function(name) {
  file <- cer_inputs_dir() / name
  if (!file.exists(file)) stop("missing ", file, ": run the mask-base script of that source")
  file
}
