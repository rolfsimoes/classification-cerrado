# classify-datacubes-bdc.R -- LULCBR Cerrado v16b: classify, smooth and label the
# BDC cubes with the model tempcnn-cer-v16b, then one mosaic per year on the BDC grid.
# Use when: making the class maps of a Cerrado edition; no training happens here.
#
# For each year Y the cube is the merge of the monthly cubes of Y-1 and Y
# (24 dates), classified in chunks of tiles: sits_classify (GPU when torch
# finds one), sits_smooth with the C++ smoother, sits_label_classification.
# A chunk whose class files are all on disk is skipped, so a run can be
# repeated. The mosaic of a year is written with sits_mosaic on the BDC CRS at
# 30 m, cut to the limit inside the tiles given; it is written to mosaic.part and renamed.
#
# Output: <classifications dir>/<version>/<year>/ holds the probs, bayes and
# class tiles, labels.rds and mosaic/ (one class tif per year).
#
# Steps (CERRADO_STEPS): classify, mosaic.
#
# Environment variables (each replaces the literal below it):
#   CERRADO_TILES               comma list of BDC tiles (default: the 78 tiles of the Cerrado)
#   CERRADO_YEARS               years to classify, "2016:2025" or "2016,2017" (default 2016:2025)
#   CERRADO_STEPS               comma list of steps (default classify,mosaic)
#   CERRADO_START_YEAR_OFFSET   1 for the two-year cube (Y-1, Y), 0 for one year (default 1)
#   CERRADO_CUBES_DIR           folder with one cube folder per year (default restoreutils::project_cubes_dir())
#   CERRADO_CLASSIFICATIONS_DIR output folder (default restoreutils::project_classifications_dir())
#   CERRADO_MODEL_FILE          the model file (default <restoreutils::project_model_file()>/model-tempcnn-cer-v16b.rds)
#   CERRADO_CLASS_VERSION       version in the file names (default tempcnn-cer-v16b-raster)
#   CERRADO_ROI_FILE            polygon of the Cerrado domain, buffered 300 m, that limits the blocks read
#                               (default data/raw/region/cer_domain_300m.gpkg)
#   CERRADO_LIMIT_FILE          limit the mosaic is cut to, inside the tiles given (default empty: the Cerrado biome,
#                               restoreutils::roi_cerrado_biome(), as the Amazon cuts to its regions)
#   CERRADO_CHUNK_SIZE          tiles per sits_cube call (default 7)
#   CERRADO_GPU_WORKERS         torch readers of sits_classify (default 16)
#   CERRADO_CPU_WORKERS         workers of the cube load (default 64)
#   CERRADO_POST_WORKERS        workers of smoothing, labeling and mosaic (default 32)
#   CERRADO_MEMSIZE             GB of RAM for sits_classify (default 250)
#   CERRADO_POST_MEMSIZE        GB of RAM for smoothing and labeling (default 60)
#   CERRADO_GPU_MEMORY          GB of GPU memory for the batches (default 90)
#   CERRADO_BATCH_SIZE          pixels per GPU batch; empty keeps the sits default
#   CERRADO_BLOCK_NROWS         rows of a block; empty keeps the sits plan
#   CERRADO_BLOCK_NCOLS         columns of a block; empty keeps the sits plan
#   CERRADO_VERBOSE             TRUE writes the sits debug log of sits_classify, one file per process under
#                               <output_dir>/.sits (default FALSE)

set.seed(777)

library(sits)
library(restoreutils)

this_dir <- dirname(normalizePath(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[[1]])))
source(file.path(this_dir, "helpers-mosaic.R"))

env <- function(name, default) {
  value <- Sys.getenv(name, unset = "")
  if (nzchar(value)) value else default
}
env_int <- function(name, default) {
  value <- env(name, "")
  if (nzchar(value)) as.integer(value) else default
}
parse_years <- function(text) {
  parts <- strsplit(text, "[,:]")[[1]]
  if (grepl(":", text, fixed = TRUE)) seq(as.integer(parts[[1]]), as.integer(parts[[2]])) else as.integer(parts)
}
say <- function(...) message(format(Sys.time(), "%Y-%m-%d %H:%M:%S"), " | ", ...)

# EMPTY_DIR: the cubes are flat folders of thousands of files, and GDAL would list
# the folder at every open
if (!nzchar(Sys.getenv("GDAL_DISABLE_READDIR_ON_OPEN"))) {
  Sys.setenv(GDAL_DISABLE_READDIR_ON_OPEN = "EMPTY_DIR")
}
# the C++ smoother, not the torch one: it is faster here and leaves the GPU alone
Sys.setenv(SITS_SMOOTH_FORCE_CPP = "TRUE")


#
# General definitions
#

# Local directories
base_cubes_dir <- env("CERRADO_CUBES_DIR", as.character(restoreutils::project_cubes_dir()))
base_classifications_dir <- env(
  "CERRADO_CLASSIFICATIONS_DIR", as.character(restoreutils::project_classifications_dir())
)

# Model
model_file <- env(
  "CERRADO_MODEL_FILE",
  as.character(restoreutils::project_model_file(version = "model-tempcnn-cer-v16b"))
)

# Classification - version
classification_version <- env("CERRADO_CLASS_VERSION", "tempcnn-cer-v16b-raster")

# Classification - years and steps
classification_years <- parse_years(env("CERRADO_YEARS", "2016:2025"))
steps <- strsplit(env("CERRADO_STEPS", "classify,mosaic"), ",")[[1]]
start_year_offset <- env_int("CERRADO_START_YEAR_OFFSET", 1L)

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
chunk_size <- env_int("CERRADO_CHUNK_SIZE", 7L)

# Regions
roi_file <- env("CERRADO_ROI_FILE", "data/raw/region/cer_domain_300m.gpkg")
limit_file <- env("CERRADO_LIMIT_FILE", "")

# Hardware - Multicores
gpu_workers <- env_int("CERRADO_GPU_WORKERS", 16L)
cpu_workers <- env_int("CERRADO_CPU_WORKERS", 64L)
post_workers <- env_int("CERRADO_POST_WORKERS", 32L)

# Hardware - Memory size
memsize <- env_int("CERRADO_MEMSIZE", 250L)
post_memsize <- env_int("CERRADO_POST_MEMSIZE", 60L)

# Hardware - GPU
gpu_memory <- env_int("CERRADO_GPU_MEMORY", 90L)
batch_size <- env_int("CERRADO_BATCH_SIZE", NA_integer_)
block_nrows <- env_int("CERRADO_BLOCK_NROWS", NA_integer_)
block_ncols <- env_int("CERRADO_BLOCK_NCOLS", NA_integer_)
verbose <- as.logical(env("CERRADO_VERBOSE", "FALSE"))
stopifnot(!is.na(verbose))
if (is.na(batch_size)) batch_size <- 1000L * gpu_memory # the sits default
block_size <- if (is.na(block_nrows) || is.na(block_ncols)) {
  NULL
} else {
  c(nrows = block_nrows, ncols = block_ncols)
}

if (!all(steps %in% c("classify", "mosaic"))) {
  stop("CERRADO_STEPS is a comma list of classify and mosaic")
}


#
# 1. Classify, smooth and label
#
class_dir_of <- function(year) {
  restoreutils::create_data_dir(fs::path(base_classifications_dir) / classification_version, year)
}

# tiles whose class file is in the year folder
class_done <- function(tiles, dir) {
  files <- list.files(dir)
  pattern <- paste0("_class_", gsub(".", "\\.", classification_version, fixed = TRUE), "\\.tif$")
  vapply(tiles, function(tile) any(grepl(paste0("^LANDSAT_OLI_", tile, "_"), files) & grepl(pattern, files)), logical(1))
}

if ("classify" %in% steps) {
  model <- readRDS(model_file)

  # blocks outside the ROI are not read; the file is already buffered
  if (!file.exists(roi_file)) stop("no ROI file ", roi_file)
  roi <- sf::st_read(roi_file, quiet = TRUE)

  chunks <- split(cerrado_tiles, ceiling(seq_along(cerrado_tiles) / chunk_size))

  for (classification_year in classification_years) {
    classification_dir <- class_dir_of(classification_year)
    start_year <- classification_year - start_year_offset

    for (tile_chunk in chunks) {
      say("year ", classification_year, " | tiles ", paste(tile_chunk, collapse = ", "))

      if (all(class_done(tile_chunk, classification_dir))) {
        say("class files exist; skipped")
        next
      }

      # Load cube: the year and the year before
      load_cube <- function(year) {
        sits_cube(
          source     = "BDC",
          collection = "LANDSAT-OLI-16D",
          tiles      = tile_chunk,
          data_dir   = file.path(base_cubes_dir, as.character(year)),
          multicores = cpu_workers,
          progress   = FALSE
        )
      }
      cube <- load_cube(start_year)
      if (start_year != classification_year) {
        cube <- sits_merge(cube, load_cube(classification_year))
      }

      roi_cube <- sf::st_transform(roi, cube[["crs"]][[1]])

      # Classify cube
      probs <- sits_classify(
        data       = cube,
        ml_model   = model,
        multicores = gpu_workers,
        memsize    = memsize,
        gpu_memory = gpu_memory,
        batch_size = batch_size,
        block_size = block_size,
        verbose    = verbose,
        roi        = roi_cube,
        output_dir = classification_dir,
        progress   = TRUE,
        version    = classification_version
      )

      # Smooth cube
      bayes <- sits_smooth(
        cube       = probs,
        multicores = post_workers,
        memsize    = post_memsize,
        output_dir = classification_dir,
        progress   = TRUE,
        version    = classification_version
      )

      # Define classification labels
      class <- sits_label_classification(
        cube       = bayes,
        multicores = post_workers,
        memsize    = post_memsize,
        output_dir = classification_dir,
        progress   = TRUE,
        version    = classification_version
      )

      # the mosaic step reads the class tiles back and needs the label codes
      saveRDS(sits_labels(class), classification_dir / "labels.rds")

      rm(cube, probs, bayes, class)
      invisible(gc())
    }
  }
}


#
# 2. Mosaic, one file per year on the BDC grid
#
if ("mosaic" %in% steps) {
  limit <- if (nzchar(limit_file)) {
    if (!file.exists(limit_file)) stop("no limit file ", limit_file)
    sf::st_read(limit_file, quiet = TRUE)
  } else {
    restoreutils::roi_cerrado_biome(crs = restoreutils::crs_bdc(), as_union = TRUE)
  }

  for (classification_year in classification_years) {
    classification_dir <- class_dir_of(classification_year)
    mosaic_dir <- classification_dir / "mosaic"

    if (length(list.files(mosaic_dir, pattern = "\\.tif$")) > 0) {
      say("mosaic of ", classification_year, " exists; skipped")
      next
    }

    done <- class_done(cerrado_tiles, classification_dir)
    if (!all(done)) {
      stop(classification_year, ": no class file for tiles ", paste(cerrado_tiles[!done], collapse = ", "))
    }
    labels_file <- classification_dir / "labels.rds"
    if (!file.exists(labels_file)) stop("no ", labels_file, "; run the classify step first")

    class_cube <- sits_cube(
      source     = "BDC",
      collection = "LANDSAT-OLI-16D",
      data_dir   = classification_dir,
      tiles      = cerrado_tiles,
      bands      = "class",
      labels     = readRDS(labels_file),
      version    = classification_version,
      multicores = post_workers,
      progress   = FALSE
    )

    mosaic_part <- classification_dir / "mosaic.part"
    unlink(mosaic_part, recursive = TRUE)
    dir.create(mosaic_part)

    say("mosaic of ", classification_year, ": ", nrow(class_cube), " class tiles")
    sits_mosaic(
      cube       = class_cube,
      crs        = restoreutils::crs_bdc(),
      res        = 30,
      roi        = cer_mosaic_limit(limit, sits::sits_as_sf(class_cube)),
      multicores = post_workers,
      output_dir = mosaic_part,
      version    = classification_version,
      progress   = FALSE
    )

    if (!file.rename(mosaic_part, mosaic_dir)) stop("rename failed: ", mosaic_part)
    say("mosaic of ", classification_year, " written to ", mosaic_dir)
  }
}
