# helpers-mosaic.R -- the polygon the yearly mosaic of classify-datacubes-bdc.R is cut to.
# Sourced, never run.
# Use when: cutting a mosaic to a limit, so that a run of a few tiles writes their window and not the grid of the whole limit.

# Intersection of the limit with the footprints of the tiles classified, one geometry.
# The mosaic grid is the bbox of this polygon; with every tile of the limit it is the limit itself.
cer_mosaic_limit <- function(limit, footprints) {
  footprints <- sf::st_transform(footprints, sf::st_crs(limit))
  inside <- suppressWarnings(sf::st_intersection(sf::st_union(limit), sf::st_union(footprints)))
  # an empty mosaic would fail late in sits_mosaic, so stop here
  if (length(inside) == 0L || all(sf::st_is_empty(inside))) {
    stop("the limit has no area inside the tiles classified")
  }
  sf::st_sf(geometry = sf::st_sfc(inside, crs = sf::st_crs(limit)))
}
