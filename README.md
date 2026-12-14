# CLCplus Backbone Downloader & Annotator

This repository contains R scripts to download the **CLCplus Backbone** land-cover map of the Copernicus Land Monitoring Service (Europe, 10 m resolution) via the WEkEO API and to annotate GPS tracking data with it: every GPS point gets the land-cover class of the 10 m map cell in which it lies.

The scripts work with **plain CSV files / data frames** (longitude and latitude in WGS84). The same method is used in the tutorial [Preparing GPS tracking data for movement analyses](https://marcel-be.github.io/movement-data-prep-tutorial/).

> **Update (December 2026):** the scripts were largely rewritten.
> - The download works again: WEkEO renamed the search parameter `product_type` to `productType`, so the old scripts no longer found any data.
> - The area is no longer split into chunks. One search finds all tiles, and every tile is downloaded only once (much faster).
> - The downloaded zip files are unpacked automatically.
> - The years 2018 and 2021 can be selected in addition to 2023.
> - The annotation adds the new columns directly to your data.

## Features

- **Area from your GPS data:** the download area (bounding box) is the box around all GPS points plus a buffer. You can also enter it by hand.
- **Resume capability:** files that are already there are skipped, so you can interrupt and resume the download. Failed files are tried again automatically.
- **Memory efficient:** the tiles are combined into a virtual raster (VRT, a small text file that lists all tiles). They are neither merged nor loaded into memory.
- **Class names and your own groups:** the raster values are translated into class names and, optionally, combined into your own groups (e.g. forest / open land / sealed / water).

## Which year?

| Year | Delivered as | Download |
| :--- | :--- | :--- |
| **2023** (default) | tiles of 100 x 100 km, 2-15 MB each | about 25 s per tile. Hesse (Germany): 15 tiles, 200 MB, 6 min. Spain to Germany: 357 tiles, 2-3 h |
| 2021 | **one file for the whole of Europe**, 7 GB | can take hours |
| 2018 | **one file for the whole of Europe**, 9 GB | can take hours |

For 2018 and 2021, the script downloads the big file once, cuts out your bounding box, saves it as `CLCplus_<year>_bbox.tif` and deletes the big file. At least 10 GB of free disk space are needed. If you need a larger area later, delete or rename `CLCplus_<year>_bbox.tif` first.

> **Note (December 2026):** in our tests, the WEkEO server could not deliver the Europe-wide file ("HTTP 500: Task Error"), so the download of 2018 and 2021 has not been tested with the real files yet. If you get this error, try again later.

## Prerequisites

### 1. WEkEO account

1. Create a free account at [wekeo.eu](https://www.wekeo.eu/).
2. Store your user name and password in a file called `.Renviron` in the folder of the scripts. This is a small text file that R reads every time it starts. Your password therefore never appears in a script. The easiest way to create and open the file:

   ```r
   usethis::edit_r_environ(scope = "project")   # needs the package 'usethis'
   ```

   Type these two lines with your own values (no quotes, no spaces around `=`) and save the file:

   ```
   WEKEO_USER=your_wekeo_username
   WEKEO_PASSWORD=your_wekeo_password
   ```

3. Restart R in this folder (RStudio: open `CLCplus-Backbone-Downloader-Annotator.Rproj`, then *Session > Restart R*). `Sys.getenv("WEKEO_USER")` should now print your user name.

Never share `.Renviron` or upload it to GitHub (it is listed in `.gitignore`).

### 2. R packages

```r
install.packages(c("hdar", "httr2", "jsonlite", "terra", "dplyr", "data.table"))
```

## File structure

1. **`corine_function_libs.r`**: all functions for downloading, reading and annotating. It is sourced by the other two scripts; you generally do not need to edit it.
2. **`request_corine.R`**: downloads the land-cover map.
3. **`annotate_corine.R`**: adds the land cover to your GPS data.

## Usage

Save all scripts in the same folder and use this folder as working directory (e.g. by opening the `.Rproj` file). In both scripts, the settings you have to change are at the top, marked with `# >>> ADJUST:`.

### Step 1: Prepare your data

Your tracking data should be a CSV file with, at a minimum, one column for the **longitude** and one for the **latitude** (WGS84, degrees). All other columns are kept.

If your data are a `move2` or `move` object, save them as a CSV file first, see [Working with move2 or move objects](https://github.com/marcel-be/ERA5-Data-Annotation#working-with-move2-or-move-objects) in the sister repository.

### Step 2: Download the map (`request_corine.R`)

1. **GPS data:** set `gps_csv` and the names of your coordinate columns (`coords_cols`).
2. **Buffer:** `buffer_km` around the GPS points (default 30 km).
3. **Year:** `year` (default 2023, see above).
4. **Folder:** `output_dir`. Use one folder per year.
5. **Licences:** once per WEkEO account, run the two lines that show and accept the licences.

Run the script. Check the printed bounding box: a few wrong GPS points (e.g. at 0/0) make it much too large. If files still fail after the retries, simply run the script again later.

### Step 3: Annotate the GPS data (`annotate_corine.R`)

1. **Files:** set `input_csv`, `output_csv` and `coords_cols`.
2. **Map:** set `landcover_source` to the folder with the downloaded files (or to a single GeoTIFF).
3. **Groups (optional):** combine the classes into the categories of *your* analysis in `landcover_groups`, or set it to `NULL`. The groups in the script are only an example.

Run the script. It adds these columns and saves the result as a CSV file:

| Column | Meaning |
| :--- | :--- |
| `landcover_code` | raster value (see below) |
| `landcover_class` | name of the land-cover class |
| `landcover_group` | your group (only if `landcover_groups` is set) |

No points are removed, and the rows keep their order. The number of points outside the map is printed; they get `NA`.

## Land-cover classes

| Code | `landcover_class` | Description |
| :--- | :--- | :--- |
| 1 | `sealed` | Sealed (buildings, roads, other artificial surfaces) |
| 2 | `needle_leaved_trees` | Woody - needle-leaved trees |
| 3 | `broadleaved_deciduous_trees` | Woody - broadleaved deciduous trees |
| 4 | `broadleaved_evergreen_trees` | Woody - broadleaved evergreen trees |
| 5 | `low_growing_woody_plants` | Low-growing woody plants (bushes, shrubs) |
| 6 | `permanent_herbaceous` | Permanent herbaceous (grassland, meadows) |
| 7 | `periodically_herbaceous` | Periodically herbaceous (mainly arable land) |
| 8 | `lichens_and_mosses` | Lichens and mosses |
| 9 | `non_and_sparsely_vegetated` | Non- and sparsely vegetated |
| 10 | `water` | Water |
| 11 | `snow_and_ice` | Snow and ice |
| 253 | `coastal_seawater_buffer` | technical code, not land cover |
| 254 | `outside_area` | technical code, not land cover |
| 255 | `no_data` | technical code, not land cover |

## Good to know

- **No interpolation:** classes are categories, so every point simply gets the class of its map cell.
- **Position error:** near edges (e.g. a forest edge), a GPS point may fall into the neighbouring cell. A more robust measure is the share of each group within a radius around the point. This and the comparison of used and available land cover are part of the [tutorial](https://marcel-be.github.io/movement-data-prep-tutorial/).
- **Map year:** the map shows one reference year; your tracking data may cover others.
- **Europe only:** CLCplus Backbone does not cover other regions.

## Credits

Land-cover data: Copernicus Land Monitoring Service, 2025. CLCplus Backbone 2023 (raster 10 m), Europe, 3-yearly. <https://land.copernicus.eu/en/products/clc-backbone>. Please cite the data set (with the year you used) in publications and comply with the Copernicus terms of use.

The download uses the WEkEO Harmonised Data Access API and the R package [hdar](https://cran.r-project.org/package=hdar).

**Related:** [ERA5-Data-Annotation](https://github.com/marcel-be/ERA5-Data-Annotation) annotates GPS data with weather data in the same way.

## How to cite

Becker, M. (2026). CLCplus-Backbone-Downloader-Annotator: CLCplus Backbone land cover for GPS tracking data. https://github.com/marcel-be/CLCplus-Backbone-Downloader-Annotator

## License

This repository is licensed under the **GNU General Public License v3.0** (see `LICENSE`).
