#######################################################################################################
#### extracting layer-label (land-use-type) from raster files (CLCplus Backbone) for each GPS-datapoint 
#### Add landscape type to each GPS-fix
#######################################################################################################

library(terra)
library(data.table)
library(sf)
library(dplyr)

setwd("...")

## create list of all corine raster files
data_folder <- paste0(getwd(),"/path/to/your/data/corine_CLCplus_Backbone/")
tif_files <- list.files(path = data_folder, pattern = "\\.tif$", full.names = TRUE, ignore.case = TRUE)

## creating a SpatRasterCollection to create a VRT (Virtual Raster). 
# This is much faster than combining all raster files into one big raster
# the VRT is not loaded into local memory
vrt_path <- file.path(data_folder, "europe_mosaic.vrt")
vrt(tif_files, vrt_path, overwrite=TRUE)

# europe_raster_vrt` is a lightweight SpatRaster object that points to all individual files without loading them all into memory.
europe_raster_vrt <- rast(vrt_path)
plot(europe_raster_vrt)
crs(europe_raster_vrt) # on some computers, there might be a warning, can be ignored as long as crs looks good
europe_raster_vrt$europe_mosaic

## Load Point-Coordinate data
# Make sure that track data and raster date have same projection
track_data <- fread("./path/to/your/data.csv")  # red kite data
track_data_sf <- st_as_sf(track_data, coords = c("Long", "Lat"), crs = 4326)  # change to spatial format
st_crs(europe_raster_vrt)
track_data_sf_repro <- st_transform(track_data_sf, crs = st_crs(europe_raster_vrt))
st_crs(track_data_sf_repro)
head(track_data_sf_repro$geometry)


## Extract data from corine raster
extracted_values <- terra::extract(europe_raster_vrt, track_data_sf_repro)
track_data_sf_corine <- cbind(track_data_sf_repro, extracted_values)

## check for missing values
nrow(track_data_sf_corine[is.na(track_data_sf_corine$europe_mosaic),])
#track_data_sf_corine<- track_data_sf_corine[!is.na(track_data_sf_corine$europe_mosaic),]


## Reclassifying the corine labels (check metadata cataloque of CLC Backboune)
# as an Example:
track_data_sf_corine <- track_data_sf_corine %>%
  mutate(corine_class = case_when(
    europe_mosaic == 1 ~ "Sealed",
    europe_mosaic == 2 ~ "Woody_needle_leaved_trees",
    europe_mosaic == 3 ~ "Woody_broadleaved_deciduous_trees",
    europe_mosaic == 4 ~ "Woody_broadleaved_evergreen_trees",
    europe_mosaic == 5 ~ "Low-growing_woody_plants",
    europe_mosaic == 6 ~ "Permanent_herbaceous",
    europe_mosaic == 7 ~ "Periodically_herbaceous",
    europe_mosaic == 8 ~ "Lichens_and_mosses",
    europe_mosaic == 9 ~ "Non_and_sparsely_vegetated",
    europe_mosaic == 10 ~ "Water",
    europe_mosaic == 11 ~ "Snow_and_ice",
    europe_mosaic == 253 ~ "Coastal_seawater_buffer",
    europe_mosaic == 254 ~ "Outside_area",
    europe_mosaic == 255 ~ "No_data",
    TRUE ~ "Other"
  )) 

# optional: merge with tracking (to get original longitude and latitude values)
track_data_corine <- track_data_sf_corine %>%
  select(individual_local_identifier, timestamp, corine_class, corine_lut, europe_mosaic) %>% 
  left_join(track_data,., by=c("ID_Variable", "timestamp_Variable"))

nrow(track_data_corine[is.na(track_data_corine$corine_class),]) #check for NA


