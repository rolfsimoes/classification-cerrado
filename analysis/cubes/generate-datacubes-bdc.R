# generate-datacubes-bdc.R -- the BDC Landsat cube of the Cerrado, one folder per
# year, the cube the model tempcnn-cer-v16b reads (10 bands x 12 months).
# Use when: the monthly cube of a year is not on disk yet; the classification of
# year Y reads the cubes of Y-1 and Y.
#
# Each tile is regularized to P1M at 30 m from BDC LANDSAT-OLI-16D (bands BLUE,
# GREEN, RED, NIR08, SWIR16, SWIR22 and CLOUD), then NDVI, EVI, MNDWI and NBR
# are added: the 10 bands of the model. A tile that is already in the year
# folder is skipped, so a run can be repeated. It needs the BDC STAC service.
#
# Environment variables (each replaces the literal below it):
#   CERRADO_TILES       comma list of BDC tiles (default: the 78 tiles of the Cerrado)
#   CERRADO_CUBE_YEARS  years of the cubes, "2015:2025" or "2015,2016" (default 2015:2025)
#   CERRADO_CUBES_DIR   the folder of the cubes (default restoreutils::project_cubes_dir())
#   CERRADO_WORKERS     number of workers (default 32)
#   CERRADO_MEMSIZE     memory in GB (default 200)

set.seed(777)

library(sits)
library(restoreutils)

env <- function(name, default) {
  value <- Sys.getenv(name, unset = "")
  if (nzchar(value)) value else default
}
parse_years <- function(text) {
  parts <- strsplit(text, "[,:]")[[1]]
  if (grepl(":", text, fixed = TRUE)) seq(as.integer(parts[[1]]), as.integer(parts[[2]])) else as.integer(parts)
}

#
# General definitions
#

# Output dir
cubes_dir <- env("CERRADO_CUBES_DIR", as.character(restoreutils::project_cubes_dir()))

# Bands
cube_bands <- c("BLUE", "GREEN", "RED", "NIR08", "SWIR16", "SWIR22", "CLOUD")

# Processing years: 2016 to 2025 need the year before each
regularization_years <- parse_years(env("CERRADO_CUBE_YEARS", "2015:2025"))

# Tiles of the Cerrado, the list of the v16b classification
cerrado_tiles <- c(
  "007009", "008009", "008010", "009009", "009010", "009011", "009013", "009014", "010009",
  "010010", "010011", "010012", "010013", "010014", "010015", "011009", "011010", "011011",
  "011012", "011013", "011014", "011015", "012008", "012009", "012010", "012011", "012012",
  "012013", "012014", "012015", "013006", "013007", "013008", "013009", "013010", "013011",
  "013012", "013013", "013014", "013015", "014005", "014006", "014007", "014008", "014009",
  "014010", "014011", "014012", "014013", "014014", "014015", "015005", "015006", "015007",
  "015008", "015009", "015010", "015011", "015012", "015013", "015014", "016004", "016005",
  "016006", "016007", "016008", "016009", "016010", "016011", "016012", "016013", "017004",
  "017005", "017006", "017007", "017010", "017011", "017012"
)
cerrado_tiles <- strsplit(env("CERRADO_TILES", paste(cerrado_tiles, collapse = ",")), ",")[[1]]

# Hardware - Multicores
multicores <- as.integer(env("CERRADO_WORKERS", "32"))

# Hardware - Memory size
memsize <- as.integer(env("CERRADO_MEMSIZE", "200"))


#
# 1. Process cubes
#
for (regularization_year in regularization_years) {
  # Define cube dir
  cube_year_dir <- restoreutils::create_data_dir(cubes_dir, regularization_year)

  # Define cube ``start date`` and ``end date``
  cube_start_date <- paste0(regularization_year, "-01-01")
  cube_end_date <- paste0(regularization_year, "-12-31")

  # Create cube timeline (P1M)
  cube_timeline <- as.Date(paste0(regularization_year, "-", sprintf("%02d", 1:12), "-01"))

  # Tiles of this year that are not in the folder yet
  existing_cube <- tryCatch(
    sits_cube(
      source     = "BDC",
      collection = "LANDSAT-OLI-16D",
      data_dir   = cube_year_dir,
      progress   = FALSE
    ),
    error = function(e) NULL
  )
  existing_tiles <- if (is.null(existing_cube)) character(0) else unique(existing_cube[["tile"]])
  year_tiles <- setdiff(cerrado_tiles, existing_tiles)

  print(paste0(regularization_year, ": ", length(cerrado_tiles), " tiles, ",
               length(existing_tiles), " on disk, ", length(year_tiles), " to process"))

  # Regularize tile by tile
  for (tile in year_tiles) {
    print(tile)

    cube_year <- tryCatch(
      sits_cube(
        source      = "BDC",
        collection  = "LANDSAT-OLI-16D",
        tiles       = tile,
        start_date  = cube_start_date,
        end_date    = cube_end_date,
        bands       = cube_bands,
        progress    = FALSE
      ),
      error = function(e) NULL
    )

    if (is.null(cube_year) || nrow(cube_year) == 0) {
      next
    }

    # Regularize
    cube_year_reg <- sits_regularize(
      cube        = cube_year,
      period      = "P1M",
      res         = 30,
      multicores  = multicores,
      output_dir  = cube_year_dir,
      timeline    = cube_timeline
    )

    if (nrow(cube_year_reg) == 0) {
      next
    }

    # Generate indices
    restoreutils::cube_generate_indices_bdc(
      cube       = cube_year_reg,
      output_dir = cube_year_dir,
      multicores = multicores,
      memsize    = memsize
    )
  }
}
