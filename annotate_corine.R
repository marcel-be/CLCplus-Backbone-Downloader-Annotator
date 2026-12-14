##########################################################################################################
# Annotate GPS data with the land cover (CLCplus Backbone, 10 m)
#
# The land-cover files must be downloaded first (see request_corine.R).
# Every GPS point gets the class of the 10 m cell in which it lies.

library(data.table, warn.conflicts = FALSE)   # only for fread() / fwrite(): much faster than read.csv() for large files
source("corine_function_libs.r")              # path to the function file


#### 1. Settings ####

# >>> ADJUST:
# Your GPS data (CSV) and the file for the result.
input_csv <- "path/to/your/tracking_data.csv"
output_csv <- "path/to/your/tracking_data_landcover.csv"

# >>> ADJUST:
# Names of your longitude and latitude column (WGS84), in this order.
coords_cols <- c(
  "location_long",
  "location_lat"
)

# >>> ADJUST:
# Land-cover map: the FOLDER with the downloaded files (one year only) or ONE GeoTIFF.
landcover_source <- "path/to/your/data/clcplus_2023"

# >>> ADJUST:
# OPTIONAL: combine the classes into your own groups.
# LEFT: the CLCplus class (do not change these names).
# RIGHT: your group name (any name you like, NA = no group).
# The groups below are only an example.
# No groups needed? Use: landcover_groups <- NULL
landcover_groups <- c(
  sealed = "sealed",
  needle_leaved_trees = "forest",
  broadleaved_deciduous_trees = "forest",
  broadleaved_evergreen_trees = "forest",
  low_growing_woody_plants = "open_land",
  permanent_herbaceous = "open_land",
  periodically_herbaceous = "open_land",
  lichens_and_mosses = "open_land",
  non_and_sparsely_vegetated = "open_land",
  water = "water",
  snow_and_ice = NA
)


#### 2. Read the GPS data and open the map ####

track_data <- fread(input_csv)

lc <- read_land_cover(landcover_source)
lc

## Optional: look at the map (shown at reduced resolution)
# terra::plot(lc)


#### 3. Annotate ####

## New columns: landcover_code (raster value), landcover_class (class name, see clcplus_classes)
## and landcover_group (your groups). The rows keep their order; no points are removed.
track_data_landcover <- add_land_cover(
  track_data,
  lc,
  coords_cols = coords_cols,
  groups      = landcover_groups
)

## Check the result: number of points per class
track_data_landcover %>%
  count(landcover_class, sort = TRUE)


#### 4. Save ####

fwrite(track_data_landcover, output_csv)
