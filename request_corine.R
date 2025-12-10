#### Download Corine data: CLCplus Backbone (raster 10 m) ####
## Download from WEkEO
## Tutorial to use the hdar package for accessing the WEkEO HDA API in R: https://help.wekeo.eu/en/articles/7035318-how-to-use-the-hdar-package-for-accessing-the-wekeo-hda-api-in-r
## Raster has resolution of 10m --> due to the huge size the data has to be downloaded in chunks

if(!require("hdar")){install.packages("hdar")}
library(hdar)

setwd("...")
source(paste0(getwd(), "/path/to/your/data/corine_function_libs"))

#### Subset Europe into chunks that are processed seperately ####
## split Area of interest (Spain to Germany) into many subset-raster, otherwise the download will fail (raster gets to big)

# main bounding box for e.g. Europe
# set coordinates as you wish
main_bbox <- list(
  west = -10.056291020998607,
  south = 36.305014806711625,
  east = 16.994934141601263,
  north = 54.42462181720477
)
# create df with many tiles that will be downloaded separately (reduce overall download size)
# to more cols and rows the smaller each chunk
bbox_df <-bbox_create(
  main_bbox = main_bbox,
  num_cols = 24,
  num_rows = 16
) #dataframe that has a column for the tile ID (number of tiles are num_cols * num_rows) and the respective boundaries (north, south, west, east) for each tile. This df will be passed on to download function


#### Download the data ####
## Download from WEkEO
## check WEkEO Help Center
username <- "YourUsername"
password <- "*********" # Redacted
client <- Client$new(username, password)
client$get_token()
client$terms_and_conditions(term_id = 'all')
options(wekeo_accept_disclaimer = TRUE)

output_directory <- paste0(getwd(),"/path/to/your/data/")

# Perform the initial download and one retry for any failures.
final_failures <- download_wekeo_data(
  bbox_df = bbox_df,
  client = client,
  output_dir = output_directory,
  retries = 1, # change if number of failed downloads remain high
  delay_seconds = 120
)


if (length(final_failures) == 0) {
  cat("\nFinal status: All downloads were successful.\n")
} else {
  cat("\nFinal status: There are", length(final_failures), "unresolved failed downloads.\n")
}