# test_mosaic_limit.R -- cer_mosaic_limit() of helpers-mosaic.R: the polygon
# the mosaic of a year is cut to is the limit inside the tiles classified.
#
# Oracle: areas and corners worked out by hand on rectangles in metres of the
# BDC CRS (restoreutils::crs_bdc()), not from the function.
#
# Cases:
#   two tiles inside a larger limit give the two tiles: area 800, box
#   10 10 50 30;
#   a limit that cuts the second tile gives the cut area: area 600, box
#   10 10 40 30;
#   tiles that cover the whole limit give the limit: area 3600, box
#   10 10 100 50;
#   a limit that misses every tile is refused (an error), not an empty mosaic.
#
# Prints nothing when every case passes; prints each failing case and exits 1.
# It cannot see sits_mosaic() itself; the grid it writes is checked on the
# server with probes/probe_raster_facts.sh of restore-plus-cerrado.
#
# Usage: Rscript analysis/classifications/test_mosaic_limit.R

this_dir <- dirname(normalizePath(sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)[[1]])))
source(file.path(this_dir, "helpers-mosaic.R"))

crs <- restoreutils::crs_bdc()
box <- function(xmin, ymin, xmax, ymax) {
    sf::st_polygon(list(matrix(c(xmin, ymin, xmax, ymin, xmax, ymax, xmin, ymax, xmin, ymin),
                               ncol = 2, byrow = TRUE)))
}
as_sf <- function(...) sf::st_sf(geometry = sf::st_sfc(list(...), crs = crs))

fails <- 0L
check <- function(name, got, want_area, want_box) {
    area <- as.numeric(sum(sf::st_area(got)))
    bb <- unname(as.numeric(sf::st_bbox(got)))
    if (abs(area - want_area) > 1e-6 || any(abs(bb - want_box) > 1e-6)) {
        fails <<- fails + 1L
        cat(sprintf("FAIL %s\n  want area %s box %s\n  got  area %s box %s\n", name,
            want_area, paste(want_box, collapse = " "), area, paste(bb, collapse = " ")))
    }
}

tiles <- as_sf(box(10, 10, 30, 30), box(30, 10, 50, 30))
check("tiles inside the limit", cer_mosaic_limit(as_sf(box(0, 0, 100, 100)), tiles), 800, c(10, 10, 50, 30))
check("limit cuts a tile", cer_mosaic_limit(as_sf(box(0, 0, 40, 100)), tiles), 600, c(10, 10, 40, 30))
check("tiles cover the limit",
      cer_mosaic_limit(as_sf(box(10, 10, 100, 50)), as_sf(box(0, 0, 60, 60), box(60, 0, 120, 60))),
      3600, c(10, 10, 100, 50))

refused <- tryCatch({ cer_mosaic_limit(as_sf(box(200, 200, 300, 300)), tiles); FALSE },
                    error = function(e) TRUE)
if (!refused) {
    fails <- fails + 1L
    cat("FAIL a limit outside the tiles is refused\n")
}

if (fails > 0L) quit(status = 1L)
