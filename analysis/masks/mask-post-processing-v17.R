# mask-post-processing-v17.R -- SPEC v1.7 of LULCBR Cerrado: crop correction, the
# masks, the raw annual maps 2016 to 2025 and the temporal filter.
# Use when: the mask-base-* scripts have run; makes the maps that go to Zenodo.
#
# Stages (CERRADO_STAGES) and what each writes under CERRADO_MASKS_DIR:
#   corrected  corrected/lulcbr_<N>.tif for 2016 to 2023 (section 2.1.1; a hard link
#              to the file of reclassify_cer_crop_correction() in crop_correction/)
#   maps       aligned/ (TerraClass 2018, 2020, 2022, 2024, MapBiomas 2016, 2017 and
#              GHSL 2015 on the LULCBR grid, once, by align_cerrado_sources()),
#              work/ (masks and folds), maps_raw/lulcbr_cer_<N>_v1.tif for 2016 to
#              2025 in the product codes, NoData 255. The maps read the corrected
#              LULCBR for 2016 to 2023 and the LULCBR as given for 2024 and 2025;
#              the crops are united with TerraClass 2024 in 2024 and 2025 only.
#   filter     maps/lulcbr_cer_<N>_v1.tif, the temporal filter (9.1 with 9.1.2) on
#              the raw maps of the neighbours, never on filtered ones
# No Age and no mask is delivered. A stage that runs again removes what it wrote.
#
# Reads, from the mask-base scripts: inputs/, terraclass/tc_harmonized_<year>.tif,
# fitofisionomias/fito_v1.tif and stage/prodes_cerrado/v1.
#
# Environment variables (each replaces the literal below it):
#   CERRADO_MASKS_DIR  see helpers-cerrado.R
#   CERRADO_STAGES     comma list of corrected, maps, filter (default all three)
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
stages <- strsplit(cer_env("CERRADO_STAGES", "corrected,maps,filter"), ",")[[1]]
if (!all(stages %in% c("corrected", "maps", "filter"))) {
  stop("CERRADO_STAGES is a comma list of corrected, maps and filter")
}

# Crop correction: 2023 down to 2016, from the TerraClass of the year after
crop_years <- 2023:2016
tc_year <- crop_years[[1]] + 1L
all_years <- 2016:2025

# Hardware - Multicores
cores <- cer_int("CERRADO_CORES", 4)

# Hardware - Memory size
memsize <- cer_int("CERRADO_MEMSIZE", 8)

masks_dir <- as.character(cer_masks_dir())
tc_file <- file.path(masks_dir, "terraclass", sprintf("tc_harmonized_%d.tif", tc_year))

stage <- function(name, expr) {
  t0 <- Sys.time()
  value <- force(expr)
  cer_say(sprintf("mask: %s %.1f s", name, as.numeric(difftime(Sys.time(), t0, units = "secs"))))
  value
}


#
# 1. Crop correction (2.1.1)
#
if ("corrected" %in% stages) {
  lulcbr_files <- vapply(c(tc_year, crop_years), function(y) as.character(cer_input(sprintf("lulcbr_%d.tif", y))), character(1))
  names(lulcbr_files) <- c(tc_year, crop_years)
  unlink(file.path(masks_dir, c("crop_correction", "corrected")), recursive = TRUE)
  corrected <- stage("corrected", restoreutils::reclassify_cer_crop_correction(
    lulcbr_files = lulcbr_files,
    tc_harmonized = tc_file,
    years = crop_years,
    k = 13L,
    t = 0.24,
    multicores = cores,
    memsize = memsize,
    output_dir = file.path(masks_dir, "crop_correction"),
    version = "v17-corrected"
  ))
  dir.create(file.path(masks_dir, "corrected"), recursive = TRUE, showWarnings = FALSE)
  for (year in names(corrected)) {
    target <- file.path(masks_dir, "corrected", sprintf("lulcbr_%s.tif", year))
    unlink(target)
    if (!file.link(corrected[[year]], target)) stop("cannot link ", target)
  }
}


#
# 2. Masks and raw annual maps (3 to 9)
#
work <- file.path(masks_dir, "work")
raw_dir <- file.path(masks_dir, "maps_raw")

# the codes of the product (Table 2); sits numbers the labels of each year on its own
product_codes <- c(
  "Annual_Crop" = 1, "Cerradao_Primary" = 2, "Cerradao_Secondary" = 3,
  "Cerrado_Primary" = 4, "Cerrado_Secondary" = 5, "Mangrove_Primary" = 6,
  "Mangrove_Secondary" = 7, "Mining" = 8, "NatNonVeg_Primary" = 9,
  "NatNonVeg_Secondary" = 10, "OpenCerrado_Primary" = 11,
  "OpenCerrado_Secondary" = 12, "Pasture" = 13, "Perennial_Crop" = 14,
  "Silviculture" = 15, "Sugarcane" = 16, "Urban" = 17,
  "Veg_Supression" = 18, "Water" = 19, "Background" = 0
)

if ("maps" %in% stages) {
  # nothing of an earlier run is reused: some functions skip a file that exists
  unlink(c(work, raw_dir), recursive = TRUE)
  # the sits functions need their output_dir to exist
  dir.create(work, recursive = TRUE, showWarnings = FALSE)
  missing_corrected <- Filter(function(y) !file.exists(file.path(masks_dir, "corrected", sprintf("lulcbr_%d.tif", y))), 2016:2023)
  if (length(missing_corrected) > 0L) {
    stop("the maps need the corrected LULCBR of 2016 to 2023; missing ", paste(missing_corrected, collapse = " "))
  }

  # the folders the restoreutils loaders read; each source is staged again
  cer_set_stage_dirs()
  for (name in c("lulcbr_cerrado", "mapbiomas_cerrado", "terraclass", "fitofisionomias_cerrado")) {
    unlink(cer_stage_dir() / name, recursive = TRUE)
  }
  ghsl_file <- stage("stage inputs", {
    # the maps read the corrected LULCBR for 2016 to 2023 and the given one after
    for (year in all_years) {
      src <- if (year <= 2023L) file.path(masks_dir, "corrected", sprintf("lulcbr_%d.tif", year)) else cer_input(sprintf("lulcbr_%d.tif", year))
      cer_stage_one(cer_stage_dir() / "lulcbr_cerrado", src, "LULCBR", year, version)
    }
    # each source is put on the LULCBR grid once; the rules read it as it is
    tc_years <- c(2018L, 2020L, 2022L, 2024L)
    mb_years <- c(2016L, 2017L)
    src_names <- c(sprintf("terraclass_%d", tc_years), sprintf("mapbiomas_%d", mb_years))
    src_files <- vapply(
      paste0(src_names, ".tif"), function(f) as.character(cer_input(f)), character(1)
    )
    names(src_files) <- src_names
    ghsl_src <- cer_find(file.path(as.character(cer_inputs_dir()), "ghsl_2015.*"), "GHSL 2015")
    src_files <- c(src_files, ghsl_2015 = ghsl_src)
    aligned_dir <- file.path(masks_dir, "aligned")
    unlink(aligned_dir, recursive = TRUE)
    aligned <- restoreutils::align_cerrado_sources(
      src_files, cer_input("lulcbr_2025.tif"), aligned_dir
    )
    for (year in mb_years) {
      cer_stage_one(
        cer_stage_dir() / "mapbiomas_cerrado", aligned[[sprintf("mapbiomas_%d", year)]],
        "MAPBIOMAS", year, version
      )
    }
    for (year in tc_years) {
      cer_stage_one(
        cer_stage_dir() / "terraclass", aligned[[sprintf("terraclass_%d", year)]],
        "TERRACLASS", year, version
      )
    }
    aligned[["ghsl_2015"]]
  })

  set.seed(777)
  sits_parallel(workers = cores)

  # Fitofisionomias votes on the LULCBR as given, not on the corrected one
  fito <- restoreutils::load_fitofisionomias_cerrado(
    cer_find(file.path(masks_dir, "fitofisionomias", "fito_*.tif"), "Fitofisionomias"),
    version = version, multicores = cores, memsize = memsize
  )

  # Table 3: the TerraClass edition each year reads
  tc_edition_for_year <- function(year) {
    c(`2016` = 2018, `2017` = 2018, `2018` = 2018, `2019` = 2018,
      `2020` = 2020, `2021` = 2020, `2022` = 2022, `2023` = 2022,
      `2024` = 2024, `2025` = 2024)[[as.character(year)]]
  }
  load_terraclass_edition <- function(edition) {
    get(sprintf("load_terraclass_cerrado_%d", edition))(
      version = version, multicores = cores, memsize = memsize
    )
  }

  # 7.2 Urban, a decreasing recursion
  urban_by_year <- list()
  stage("urban", {
    lulcbr_2025 <- restoreutils::load_lulcbr_cerrado(
      2025, version = version, multicores = cores, memsize = memsize
    )
    urban_by_year[["2025"]] <- restoreutils::reclassify_cer_urban_seed(
      terraclass = load_terraclass_edition(tc_edition_for_year(2025)),
      reference = lulcbr_2025, output_dir = work, version = "urban-2025",
      multicores = cores, memsize = memsize
    )
    for (year in 2024:2018) {
      urban_by_year[[as.character(year)]] <- restoreutils::reclassify_cer_urban_step(
        urban_next = urban_by_year[[as.character(year + 1L)]],
        terraclass = load_terraclass_edition(tc_edition_for_year(year)),
        output_dir = work, version = sprintf("urban-%d", year),
        multicores = cores, memsize = memsize
      )
    }
    for (year in c(2016L, 2017L)) {
      urban_by_year[[as.character(year)]] <- restoreutils::reclassify_cer_urban_1617(
        urban_2018 = urban_by_year[["2018"]],
        mapbiomas = restoreutils::load_mapbiomas_cerrado(
          year, version = version, multicores = cores, memsize = memsize
        ),
        ghsl_file = ghsl_file, output_dir = work,
        version = sprintf("urban-%d", year), multicores = cores, memsize = memsize
      )
    }
  })

  # the raw map of each year
  annual_maps <- list()
  for (year in all_years) {
    t0 <- Sys.time()
    lulcbr <- restoreutils::load_lulcbr_cerrado(
      year, version = version, multicores = cores, memsize = memsize
    )
    prodes <- restoreutils::load_prodes_cerrado(
      version = version, multicores = cores, memsize = memsize
    )
    mining <- if (year <= 2017L) {
      restoreutils::reclassify_cer_mining(
        year = year, reference = lulcbr,
        mapbiomas = restoreutils::load_mapbiomas_cerrado(
          year, version = version, multicores = cores, memsize = memsize
        ),
        output_dir = work, version = sprintf("mining-%d", year),
        multicores = cores, memsize = memsize
      )
    } else {
      restoreutils::reclassify_cer_mining(
        year = year, reference = lulcbr,
        terraclass = load_terraclass_edition(tc_edition_for_year(year)),
        output_dir = work, version = sprintf("mining-%d", year),
        multicores = cores, memsize = memsize
      )
    }
    water <- restoreutils::reclassify_cer_water(
      lulcbr = lulcbr, prodes = prodes, output_dir = work,
      version = sprintf("water-%d", year), multicores = cores, memsize = memsize
    )
    primary <- restoreutils::reclassify_cer_primary(
      fito = fito, prodes = prodes, year = year, output_dir = work,
      version = sprintf("primary-%d", year), multicores = cores, memsize = memsize
    )
    annual_maps[[as.character(year)]] <- restoreutils::reclassify_cer_annual_map(
      year = year, lulcbr = lulcbr, fito = fito, prodes = prodes,
      urban = urban_by_year[[as.character(year)]], mining = mining,
      water = water, primary = primary,
      terraclass = if (year >= 2018L) load_terraclass_edition(tc_edition_for_year(year)) else NULL,
      tc_union_years = c(2024L, 2025L),
      output_dir = work, version = as.character(year),
      multicores = cores, memsize = memsize
    )
    cer_say(sprintf("mask: raw map %d %.1f s", year,
                    as.numeric(difftime(Sys.time(), t0, units = "secs"))))
  }

  # write every year in the product codes before the filter compares and copies values
  dir.create(raw_dir, recursive = TRUE, showWarnings = FALSE)
  stage("product codes", for (year in all_years) {
    cube <- annual_maps[[as.character(year)]]
    labels <- sits::sits_labels(cube)
    target <- unname(product_codes[unname(labels)])
    if (anyNA(target)) {
      stop("label(s) of the map of ", year, " not in the product codes: ",
           paste(unname(labels)[is.na(target)], collapse = ", "))
    }
    rules <- tibble::tibble(source = as.integer(names(labels)), target = target)
    tmp_dir <- file.path(work, "product_codes", year)
    dir.create(tmp_dir, recursive = TRUE, showWarnings = FALSE)
    coded <- restoreutils::reclassify_remap_pixels(
      file = cube[["file_info"]][[1L]][["path"]][1L],
      file_out = file.path(tmp_dir, sprintf("lulcbr_cer_%d_v1.tif", year)),
      rules = rules, multicores = cores, memsize = memsize, output_dir = tmp_dir
    )
    file.copy(coded, file.path(raw_dir, sprintf("lulcbr_cer_%d_v1.tif", year)), overwrite = TRUE)
  })
}


#
# 3. Temporal filter (9.1 with 9.1.2)
#
if ("filter" %in% stages) {
  raw_files <- lapply(setNames(all_years, all_years), function(y) {
    file <- file.path(raw_dir, sprintf("lulcbr_cer_%d_v1.tif", y))
    if (!file.exists(file)) stop("no raw map of ", y, ": run the maps stage first")
    file
  })
  map_dir <- file.path(masks_dir, "maps")
  unlink(c(map_dir, file.path(work, "temporal_filter")), recursive = TRUE)
  dir.create(map_dir, recursive = TRUE, showWarnings = FALSE)
  stage("temporal filter", for (year in all_years) {
    filtered <- restoreutils::reclassify_cer_temporal_filter(
      year = year,
      file_cur = raw_files[[as.character(year)]],
      file_prev = if (year > 2016L) raw_files[[as.character(year - 1L)]] else NULL,
      file_next = if (year < 2025L) raw_files[[as.character(year + 1L)]] else NULL,
      crop_gap = TRUE,
      multicores = cores, memsize = memsize,
      output_dir = file.path(work, "temporal_filter", year),
      version = as.character(year)
    )
    file.copy(filtered, file.path(map_dir, sprintf("lulcbr_cer_%d_v1.tif", year)), overwrite = TRUE)
  })
}
