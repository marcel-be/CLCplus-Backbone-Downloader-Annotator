###################################################################################################
## Functions to download CLCplus Backbone land cover and to annotate GPS data with it
##
## CLCplus Backbone is a European land-cover map of the Copernicus Land Monitoring Service with
## 10 m resolution (reference years 2018, 2021, 2023). WEkEO delivers it in two forms:
## - 2023: fixed tiles of 100 x 100 km of the European reference grid (EPSG:3035), one zip file
##   (2-15 MB) per tile. "..._E42N29_..." is the tile whose lower-left corner is at
##   x = 4,200,000 m, y = 2,900,000 m.
## - 2018 and 2021: ONE zip file for the whole of Europe (7-9 GB). It is downloaded once and
##   cut to the bounding box.
##
## The same method is used in the tutorial
## https://marcel-be.github.io/movement-data-prep-tutorial/ (chapter "Land cover")
###################################################################################################

## Check packages:
required_pkgs <- c("dplyr", "terra", "hdar", "httr2", "jsonlite")
missing_pkgs <- required_pkgs[!vapply(required_pkgs, requireNamespace, logical(1), quietly = TRUE)]
if (length(missing_pkgs) > 0) {
  stop(
    "The following packages are required but not installed: ",
    paste(missing_pkgs, collapse = ", "),
    call. = FALSE
  )
}
library(dplyr, warn.conflicts = FALSE)


###################################################################################################
## Class table
###################################################################################################

#' The land-cover classes of CLCplus Backbone
#'
#' Raster values (codes) and class names: 11 classes plus three technical codes (253-255), which
#' are not land cover.
clcplus_classes <- tribble(
  ~code, ~class,                        ~description,
  1,     "sealed",                      "Sealed (buildings, roads, other artificial surfaces)",
  2,     "needle_leaved_trees",         "Woody - needle-leaved trees",
  3,     "broadleaved_deciduous_trees", "Woody - broadleaved deciduous trees",
  4,     "broadleaved_evergreen_trees", "Woody - broadleaved evergreen trees",
  5,     "low_growing_woody_plants",    "Low-growing woody plants (bushes, shrubs)",
  6,     "permanent_herbaceous",        "Permanent herbaceous (grassland, meadows)",
  7,     "periodically_herbaceous",     "Periodically herbaceous (mainly arable land)",
  8,     "lichens_and_mosses",          "Lichens and mosses",
  9,     "non_and_sparsely_vegetated",  "Non- and sparsely vegetated",
  10,    "water",                       "Water",
  11,    "snow_and_ice",                "Snow and ice",
  253,   "coastal_seawater_buffer",     "Coastal seawater buffer (technical)",
  254,   "outside_area",                "Outside area (technical)",
  255,   "no_data",                     "No data (technical)"
)


###################################################################################################
## PART 1: Download
###################################################################################################

#' Log in to WEkEO
#'
#' Reads user name and password from the file `.Renviron` (`WEKEO_USER`, `WEKEO_PASSWORD`, see
#' README), so that they never appear in a script.
#'
#' @return An authenticated `hdar` client.
wekeo_client <- function() {
  user <- Sys.getenv("WEKEO_USER")
  password <- Sys.getenv("WEKEO_PASSWORD")
  if (user == "" || password == "") {
    stop("WEKEO_USER / WEKEO_PASSWORD not found. Add them to .Renviron and restart R (see README).",
         call. = FALSE)
  }
  client <- hdar::Client$new(user, password)
  client$get_token()
  client
}


#' Bounding box around all GPS points
#'
#' @param data Data frame with the GPS points. Points without coordinates are ignored.
#' @param coords_cols Names of the longitude and the latitude column (WGS84), in this order.
#' @param buffer_km Buffer around the points in km.
#' @return Named vector `c(west, south, east, north)` in degrees.
get_bbox <- function(data, coords_cols = c("location_long", "location_lat"), buffer_km = 30) {
  check_coords(data, coords_cols)
  lon <- range(data[[coords_cols[1]]], na.rm = TRUE)
  lat <- range(data[[coords_cols[2]]], na.rm = TRUE)

  # km -> degrees: 1 degree latitude = about 111.32 km; 1 degree longitude gets shorter towards
  # the poles, so use the latitude closest to the pole (largest buffer in degrees)
  buffer_lat <- buffer_km / 111.32
  max_lat <- min(89, max(abs(lat)) + buffer_lat)
  buffer_lon <- buffer_km / (111.32 * cos(max_lat * pi / 180))

  bbox <- c(west  = max(-180, lon[1] - buffer_lon),
            south = max(-90, lat[1] - buffer_lat),
            east  = min(180, lon[2] + buffer_lon),
            north = min(90, lat[2] + buffer_lat))
  message(sprintf("Bounding box: longitude %.2f to %.2f, latitude %.2f to %.2f",
                  bbox[["west"]], bbox[["east"]], bbox[["south"]], bbox[["north"]]))
  bbox
}


#' Check the coordinate columns (internal helper)
check_coords <- function(data, coords_cols) {
  missing_cols <- setdiff(coords_cols, names(data))
  if (length(missing_cols) > 0) {
    stop("Column(s) not found in the GPS data: ", paste(missing_cols, collapse = ", "), call. = FALSE)
  }
  lon <- data[[coords_cols[1]]]
  lat <- data[[coords_cols[2]]]
  if (all(is.na(lon) | is.na(lat))) {
    stop("The GPS data contain no coordinates.", call. = FALSE)
  }
  if (any(abs(lon) > 180, na.rm = TRUE) || any(abs(lat) > 90, na.rm = TRUE)) {
    stop("Coordinates must be longitude / latitude in degrees (WGS84), in this order.", call. = FALSE)
  }
  invisible(TRUE)
}


#' Bounding box in the coordinate system of CLCplus (EPSG:3035)
#'
#' The outline of the box is projected with many intermediate points, because straight lines in
#' longitude / latitude are curved in EPSG:3035.
#'
#' @param bbox Named vector `c(west, south, east, north)` in degrees.
#' @return A `terra` extent in EPSG:3035 (rounded outwards to 10 m).
bbox_3035 <- function(bbox) {
  lon <- seq(bbox[["west"]], bbox[["east"]], length.out = 100)
  lat <- seq(bbox[["south"]], bbox[["north"]], length.out = 100)
  outline <- rbind(cbind(lon, bbox[["south"]]),
                   cbind(lon, bbox[["north"]]),
                   cbind(bbox[["west"]], lat),
                   cbind(bbox[["east"]], lat))
  xy <- terra::project(outline, from = "EPSG:4326", to = "EPSG:3035")
  terra::ext(floor(min(xy[, 1]) / 10) * 10,
             ceiling(max(xy[, 1]) / 10) * 10,
             floor(min(xy[, 2]) / 10) * 10,
             ceiling(max(xy[, 2]) / 10) * 10)
}


#' Search the CLCplus Backbone files that overlap the bounding box
#'
#' @param client An authenticated `hdar` client (see `wekeo_client()`).
#' @param bbox Named vector `c(west, south, east, north)` in degrees.
#' @param year Reference year (2018, 2021 or 2023).
#' @return List of search results (one element per file).
search_clcplus <- function(client, bbox, year) {
  query <- list(
    dataset_id   = "EO:EEA:DAT:CLC-PLUS",
    productType  = "Raster Layer",     # older WEkEO versions: "product_type"
    resolution   = "10m",
    year         = as.character(year),
    bbox         = unname(bbox[c("west", "south", "east", "north")]),
    itemsPerPage = 200,
    startIndex   = 0
  )
  query <- jsonlite::toJSON(query, auto_unbox = TRUE, digits = NA)
  matches <- suppressMessages(client$search(query))
  if (length(matches$results) == 0) {
    stop("No CLCplus data found for year ", year, " in this bounding box.", call. = FALSE)
  }
  matches$results
}


#' Download CLCplus Backbone from WEkEO
#'
#' Searches all files of the requested year that overlap the bounding box and downloads them:
#' - tiles (2023): every tile is downloaded and its GeoTIFF unpacked;
#' - one file for Europe (2018, 2021; 7-9 GB): the file is downloaded once, and only the bounding
#'   box is cut out and saved as `CLCplus_<year>_bbox.tif`.
#'
#' Files that are already in `output_dir` are skipped, so the function can simply be run again
#' after an interruption. Failed files are tried again after a pause.
#'
#' @param client An authenticated `hdar` client (see `wekeo_client()`).
#' @param bbox Named vector `c(west, south, east, north)` in degrees (see `get_bbox()`).
#' @param output_dir Folder for the files (created if needed). Use one folder per year.
#' @param year Reference year of CLCplus Backbone (2018, 2021 or 2023).
#' @param retries How often failed files are tried again.
#' @param delay_seconds Pause in seconds before failed files are tried again.
#' @param keep_zip Keep the downloaded zip files?
#' @return Data frame with one row per file and its status.
download_clcplus <- function(client, bbox, output_dir, year = 2023, retries = 2,
                             delay_seconds = 120, keep_zip = FALSE) {
  dir.create(output_dir, showWarnings = FALSE, recursive = TRUE)
  results <- search_clcplus(client, bbox, year)

  # one row per file: name, size, GeoTIFF that it produces, status
  files <- tibble(
    id      = vapply(results, function(x) as.character(x$id), character(1)),
    size_mb = vapply(results, function(x) round(sum(as.numeric(x$properties$size)) / 1e6), numeric(1))
  ) %>%
    mutate(europe = !grepl("_E[0-9]+N[0-9]+_", id),     # no tile name = file for the whole of Europe
           tif    = if_else(europe,
                            file.path(output_dir, paste0("CLCplus_", year, "_bbox.tif")),
                            file.path(output_dir, paste0(id, ".tif"))),
           status = if_else(file.exists(tif), "already there", "to do"))

  message(nrow(files), " file(s) found for ", year, " (", sum(files$size_mb), " MB), ",
          sum(files$status == "already there"), " already there.")
  if (any(files$europe & files$status == "to do")) {
    message("Year ", year, " is delivered as ONE file for the whole of Europe. ",
            "The download can take hours.")
  }
  if (any(files$europe & files$status == "already there")) {
    check_clcplus_extent(files$tif[files$europe][1], bbox)
  }

  for (attempt in 0:retries) {
    todo <- which(files$status %in% c("to do", "failed"))
    if (length(todo) == 0) break
    if (attempt > 0) {
      message("Trying ", length(todo), " failed file(s) again in ", delay_seconds, " s ...")
      Sys.sleep(delay_seconds)
    }
    for (i in todo) {
      files$status[i] <- tryCatch({
        zip <- wekeo_download(client, "EO:EEA:DAT:CLC-PLUS", results[[i]], output_dir)
        if (files$europe[i]) {
          clcplus_crop_zip(zip, bbox_3035(bbox), files$tif[i])
        } else {
          utils::unzip(zip, exdir = output_dir)
        }
        if (!keep_zip) unlink(zip)
        if (!file.exists(files$tif[i])) stop("no GeoTIFF found after the download")
        message("  ", files$id[i], ": done")
        "downloaded"
      }, error = function(e) {
        message("  ", files$id[i], ": FAILED (", conditionMessage(e), ")")
        "failed"
      })
    }
  }

  n_failed <- sum(files$status == "failed")
  message("Files: ", nrow(files) - n_failed, " available, ", n_failed, " failed.")
  if (n_failed > 0) {
    warning(n_failed, " file(s) could not be downloaded. Run the download again later.", call. = FALSE)
  }
  files %>%
    select(id, size_mb, status, tif)
}


#' Does an existing cut-out (2018, 2021) cover the bounding box? (internal helper)
#'
#' The cut-out is always called `CLCplus_<year>_bbox.tif`. If it was made for a smaller bounding
#' box, it must be deleted before the new download.
check_clcplus_extent <- function(tif, bbox) {
  have <- terra::ext(terra::rast(tif))
  need <- bbox_3035(bbox)
  covers <- have$xmin <= need$xmin && have$xmax >= need$xmax &&
    have$ymin <= need$ymin && have$ymax >= need$ymax
  if (!covers) {
    warning(basename(tif), " does not cover the whole bounding box. If it was made for another ",
            "area, delete or rename it and run the download again.", call. = FALSE)
  }
  invisible(covers)
}


#' Download one file from WEkEO straight to disk (internal helper)
#'
#' Same steps as in `hdar` (order the file, wait until the server has prepared it, download it),
#' but the file is written to disk while it is downloaded. `hdar` keeps the whole file in memory
#' first, which fails for files of several GB.
#'
#' @param client An authenticated `hdar` client.
#' @param dataset_id WEkEO data set.
#' @param result One element of the search results (see `search_clcplus()`).
#' @param output_dir Target folder.
#' @param max_wait_min Maximum time to wait for the server (minutes).
#' @return Path of the downloaded file. An existing file is not downloaded again.
wekeo_download <- function(client, dataset_id, result, output_dir, max_wait_min = 60) {
  location <- result$properties$location
  file_name <- if (is.null(location)) paste0(result$id, ".zip") else basename(location)
  file <- file.path(output_dir, file_name)
  if (file.exists(file)) return(file)

  # 1. order the file
  order <- httr2::request(paste0(client$apiUrl, "/dataaccess/download")) %>%
    httr2::req_method("POST") %>%
    httr2::req_body_json(list(cachable = "true", dataset_id = dataset_id,
                              product_id = result$id, location = location))
  download_id <- client$send_request(order)$data$download_id
  url <- paste0(client$apiUrl, "/dataaccess/download/", download_id)

  # 2. wait until the server has prepared it
  start_time <- Sys.time()
  ready <- httr2::request(url) %>%
    httr2::req_method("HEAD")
  while (client$send_request(ready)$status_code != 200) {
    if (difftime(Sys.time(), start_time, units = "mins") > max_wait_min) {
      stop("the server did not prepare the file within ", max_wait_min, " min")
    }
    Sys.sleep(10)
  }

  # 3. download to a temporary name, rename when complete
  part <- paste0(file, ".part")
  httr2::request(url) %>%
    httr2::req_headers(Authorization = paste("Bearer", client$token())) %>%
    httr2::req_timeout(24 * 3600) %>%
    httr2::req_perform(path = part)
  file.rename(part, file)
  file
}


#' Cut the bounding box out of the zipped Europe-wide CLCplus file (internal helper)
#'
#' Reads the GeoTIFF directly from the zip file (no need to unpack it).
#'
#' @param zip Zip file downloaded from WEkEO.
#' @param extent Extent in EPSG:3035 (see `bbox_3035()`).
#' @param tif GeoTIFF to write.
#' @return `tif` (invisibly).
clcplus_crop_zip <- function(zip, extent, tif) {
  inner <- utils::unzip(zip, list = TRUE)$Name
  inner <- inner[grepl("\\.tif$", inner, ignore.case = TRUE)]
  if (length(inner) == 0) stop("no GeoTIFF in ", basename(zip))
  r <- terra::rast(paste0("/vsizip/", normalizePath(zip, winslash = "/"), "/", inner[1]))
  message("  cutting the bounding box out of ", basename(inner[1]), " ...")

  # write to a temporary name, rename when complete
  part <- sub("\\.tif$", "_part.tif", tif)
  terra::crop(r, extent, filename = part, overwrite = TRUE,
              datatype = "INT1U", gdal = "COMPRESS=DEFLATE")
  file.rename(part, tif)
  invisible(tif)
}


###################################################################################################
## PART 2: Reading and annotation
###################################################################################################

#' Open the CLCplus land-cover raster
#'
#' Accepts a folder with the downloaded files or one GeoTIFF. For a folder with several tiles, a
#' virtual raster (VRT) is created: a small text file that lists all tiles, so that they can be
#' used like one big map without merging them or loading them into memory. The VRT is written to
#' the temporary folder of the R session, not into the folder with the tiles.
#'
#' @param path A folder with GeoTIFF files (of ONE year) or a GeoTIFF file.
#' @return A `SpatRaster` with the layer `landcover_code`.
read_land_cover <- function(path) {
  if (!file.exists(path)) {
    stop("Land-cover file or folder not found: ", path, call. = FALSE)
  }
  files <- path
  if (dir.exists(path)) {
    files <- list.files(path, pattern = "\\.tif$", full.names = TRUE, ignore.case = TRUE)
  }
  if (length(files) == 0) {
    stop("No GeoTIFF files (.tif) in ", path, call. = FALSE)
  }

  if (length(files) == 1) {
    r <- terra::rast(files)
  } else {
    # - new file name for every call: overwriting the VRT of a map that is still in use would
    #   silently give wrong values for that map
    # - "-vrtnodata 0": areas without a tile become NA (0 is not a CLCplus code)
    vrt_file <- tempfile("clcplus_mosaic_", fileext = ".vrt")
    r <- terra::vrt(files, vrt_file, options = c("-vrtnodata", "0"))
    message("Virtual raster of ", length(files), " tiles created.")
  }
  names(r) <- "landcover_code"
  # downloaded tiles contain class names; use the numeric codes instead
  if (terra::is.factor(r)) levels(r) <- NULL
  r
}


#' Add the land cover at the position of every GPS point
#'
#' The land-cover class is read from the 10 m cell in which the point lies (no interpolation:
#' classes are categories, an "average" of forest and water makes no sense). Optionally, the
#' classes are combined into your own groups.
#'
#' @param data Data frame with the GPS points.
#' @param lc Land-cover raster (see `read_land_cover()`).
#' @param coords_cols Names of the longitude and the latitude column (WGS84), in this order.
#' @param groups Optional named vector: class name (see `clcplus_classes`) = group name. Classes
#' that are not listed get `NA`. `NULL` = no groups.
#' @param classes Class table (default `clcplus_classes`).
#' @return The data (same rows, same order) with the new columns `landcover_code`,
#' `landcover_class` and, if `groups` is given, `landcover_group`.
add_land_cover <- function(data, lc, coords_cols = c("location_long", "location_lat"),
                           groups = NULL, classes = clcplus_classes) {
  check_coords(data, coords_cols)
  check_landcover_groups(groups, classes)

  xy <- terra::project(cbind(data[[coords_cols[1]]], data[[coords_cols[2]]]),
                       from = "EPSG:4326", to = terra::crs(lc))
  code <- terra::extract(lc, xy, method = "simple")[[1]]
  data <- as_tibble(data) %>%
    mutate(landcover_code  = as.integer(code),
           landcover_class = classes$class[match(landcover_code, classes$code)])

  message("Land cover added to ", nrow(data), " points. Outside the map or without coordinates: ",
          sum(is.na(data$landcover_code)),
          "; on technical codes (no data / outside area / sea buffer): ",
          sum(data$landcover_code %in% 253:255), ".")

  if (!is.null(groups)) {
    data <- data %>%
      mutate(landcover_group = unname(groups[landcover_class]))
    message("Points without group: ", sum(is.na(data$landcover_group)), ".")
  }
  data
}


#' Check the class -> group table (internal helper)
#'
#' Stops if a class name is unknown; lists classes that are not assigned to any group.
check_landcover_groups <- function(groups, classes) {
  if (is.null(groups)) return(invisible(TRUE))
  unknown <- setdiff(names(groups), classes$class)
  if (length(unknown) > 0) {
    stop("Unknown class name(s) in landcover_groups: ", paste(unknown, collapse = ", "),
         "\nValid names: ", paste(classes$class, collapse = ", "), call. = FALSE)
  }
  land_classes <- classes$class[!classes$code %in% 253:255]
  not_listed <- setdiff(land_classes, names(groups))
  if (length(not_listed) > 0) {
    message("Classes missing in landcover_groups (they get no group): ",
            paste(not_listed, collapse = ", "))
  }
  invisible(TRUE)
}
