# CLCplus Backbone Downloader & Annotator

This repository contains R scripts designed to automate the downloading, processing, and annotation (of point coordinates) of **CLCplus Backbone** land cover data from the Copernicus Land Monitoring Service. 

Because the CLCplus Backbone raster has a high resolution (10m), the files are too large to download for large geographic areas (e.g., Europe) in a single request. These scripts solve this by splitting the area of interest into manageable "chunks" (tiles), downloading them sequentially via the WEkEO API, and creating a memory-efficient workflow to annotate GPS tracking data with land use types. For further information, also check the WEkEO [hands-on introduction](https://github.com/wekeo/wekeo4land/tree/main) to Copernicus Land Monitoring Service (CLMS) data access.

##  About the Data
**CLCplus Backbone** is the new baseline land cover product for Europe. It provides comprehensive, seamless, and accurate land cover information for multiple domains, including environmental monitoring, land use planning, and climate change assessment. It complements the well-known CORINE Land Cover time series by offering higher thematic detail and consistency.

##  Key Features
*   **Smart Chunking:** Automatically splits a user-defined Bounding Box (BBox) into smaller tiles to prevent server timeouts and download failures.
*   **Robust Downloading:** Uses the `hdar` package to interface with the WEkEO API, featuring built-in retry logic for failed tiles.
*   **Memory Efficient:** Uses `terra::vrt` (Virtual Rasters) to process hundreds of raster files without loading them all into RAM.
*   **Point Annotation:** Extracts land cover classes for specific GPS coordinates (Latitude/Longitude) and reclassifies numeric raster codes into human-readable labels (e.g., "Sealed", "Woody needle-leaved trees").

## 🛠 Prerequisites

### 1. WEkEO Account
To interact with the Harmonized Data Access (HDA) service, you must have a valid account.
*   [Register for WEkEO here](https://www.wekeo.eu/)
*   You will need your **Username** and **Password** for the scripts.

### 2. R Dependencies
You will need the following R packages. Note that `hdar` is specific to WEkEO services.

```r
# Standard CRAN packages
install.packages(c("terra", "sf", "data.table", "dplyr"))

# The hdar package (Follow WEkEO documentation if not on CRAN)
if(!require("hdar")){install.packages("hdar")}
```

*Recommended Reading:* [How to use the hdar package for accessing the WEkEO HDA API in R](https://help.wekeo.eu/en/articles/7035318-how-to-use-the-hdar-package-for-accessing-the-wekeo-hda-api-in-r)

##  File Structure

*   **`corine_function_libs.R`**: Contains the internal helper functions:
    *   `bbox_create()`: Calculus to split the main area into a grid of sub-tiles with overlap.
    *   `download_wekeo_data()`: Manages the batch download process and retries.
*   **`request_corine.R`**: The main execution script for downloading. You define your area of interest and credentials here.
*   **`annotate_corine.R`**: The processing script. It builds a Virtual Raster from the downloaded files and matches your GPS data (CSV) to the land cover classes.

##  Usage Guide

### Step 1: Download Data (`request_corine.R`)
1.  Open `request_corine.R`.
2.  Set your working directory and source the library file (`corine_function_libs.R`).
3.  Define your **Main Bounding Box** (`main_bbox`) coordinates (West, South, East, North).
4.  Adjust `num_cols` and `num_rows`. *Tip: Higher numbers create smaller tiles, which are safer to download but take longer.*
5.  Input your **WEkEO Username** and **Password**.
6.  Run the script. It will download `.tif` files into your specified output folder.

### Step 2: Annotate Data (`annotate_corine.R`)
1.  Open `annotate_corine.R`.
2.  Point the `data_folder` variable to the directory where you downloaded the TIF files.
3.  The script will generate a **VRT (Virtual Raster)** file named `europe_mosaic.vrt`.
4.  Load your GPS tracking data (CSV format expected).
5.  The script will:
    *   Reproject your data to match the raster CRS.
    *   Extract raster values for every point.
    *   Map the numeric values (1-255) to text labels (see class mapping below).

##  CLCplus Backbone Class Mapping
The `annotate_corine.R` script automatically reclassifies the raw raster values into the following categories (as an example):

| Value | Label |
| :--- | :--- |
| 1 | Sealed |
| 2 | Woody needle-leaved trees |
| 3 | Woody broadleaved deciduous trees |
| 4 | Woody broadleaved evergreen trees |
| 5 | Low-growing woody plants |
| 6 | Permanent herbaceous |
| 7 | Periodically herbaceous |
| 8 | Lichens and mosses |
| 9 | Non and sparsely vegetated |
| 10 | Water |
| 11 | Snow and ice |
| ... | ... |

## 📝 References
https://land.copernicus.eu/en/products/clc-backbone
```
