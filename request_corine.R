##########################################################################################################
# Download CLCplus Backbone land cover (raster, 10 m) from WEkEO
#
# Before the first download (see README):
# - create a free WEkEO account (https://www.wekeo.eu)
# - store user name and password in the file .Renviron (never in this script)
# - accept the licences once (see below)

library(data.table, warn.conflicts = FALSE)   # only for fread(): much faster than read.csv() for large files
source("corine_function_libs.r")              # path to the function file


#### 1. Settings ####

# >>> ADJUST:
# Your GPS data (CSV). Only used to find the area to download.
gps_csv <- "path/to/your/tracking_data.csv"

# >>> ADJUST:
# Names of your longitude and latitude column (WGS84), in this order.
coords_cols <- c(
  "location_long",
  "location_lat"
)

# >>> ADJUST:
# Buffer around the GPS points in km.
buffer_km <- 30

# >>> ADJUST:
# Reference year of the map: 2018, 2021 or 2023.
# 2023 is delivered as small tiles (fast, recommended).
# 2018 and 2021 are delivered as ONE file for the whole of Europe (7-9 GB).
# They need hours and at least 10 GB of free disk space.
year <- 2023

# >>> ADJUST:
# Folder for the downloaded files. Use one folder per year.
output_dir <- paste0("path/to/your/data/clcplus_", year)


#### 2. Area to download (bounding box) ####

## Default: the box around all GPS points plus the buffer.
## Check the printed box: a few wrong GPS points (e.g. at 0/0) make it much too large.
track_data <- fread(gps_csv, select = coords_cols)
bbox <- get_bbox(track_data, coords_cols = coords_cols, buffer_km = buffer_km)

## Optional: enter the box by hand instead (degrees, WGS84).
## Then the two lines above are not needed. Example: Hesse (Germany)
# bbox <- c(west = 7.5, south = 49.2, east = 10.5, north = 51.8)


#### 3. Download ####

client <- wekeo_client()   # logs in with WEKEO_USER / WEKEO_PASSWORD from .Renviron

## ONCE per WEkEO account: read and accept the licences. Run these two lines in the console:
# client$show_terms()
# client$terms_and_conditions(term_id = "all")

## Files that are already in the folder are skipped. After an interruption, simply run it again.
file_status <- download_clcplus(
  client,
  bbox          = bbox,
  output_dir    = output_dir,
  year          = year,
  retries       = 2,     # how often failed files are tried again
  delay_seconds = 120    # pause before failed files are tried again
)
file_status
