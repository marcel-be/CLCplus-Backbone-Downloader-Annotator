library(hdar)
############################################################################################################
#' @title Create geographical Bounding Box for which data is downloaded (Internal Helper)
#' @description Cut the data request into pieces: Creates a df with several "tiles" (subsets 
#' of whole geographic region). Downloads will run for each tile seperately. This prevents 
#' the download to crash due to server overload
#' @param main_bbox A list with the elements  `west`, 
#'   `south`, `east`, and `north`. This are the boundaries of the whole area that should be downloaded
#' @param num_cols Number of subdivisions of the total geographical area in north-south orientation
#' @param num_rows Number of subdivisions of the total geographical area in west-east orientation
#' @param overlap_percentage Overlapp between two tiles
#'
#' @return a dataframe that has a column for the tile ID (number of tiles are num_cols * num_rows) and the 
#' respective boundaries (north, south, west, east) for each tile. This df will be passed on to download function
bbox_create<- function (main_bbox, num_cols=1, num_rows=1, overlap_percentage=0.1){
  ## Calculate the total width and height of the main bounding box
  total_width <- main_bbox$east - main_bbox$west
  total_height <- main_bbox$north - main_bbox$south
  
  ## Calculate the width and height of a single tile without overlap
  tile_width_base <- total_width / num_cols
  tile_height_base <- total_height / num_rows
  
  ## Calculate the amount of overlap
  overlap_width <- tile_width_base * overlap_percentage
  overlap_height <- tile_height_base * overlap_percentage
  
  ## Create an empty list to store the bounding boxes
  bbox_list <- list()
  tile_counter <- 1
  # Loop through rows (from south to north)
  for (i in 0:(num_rows - 1)) {
    # Loop through columns (from west to east)
    for (j in 0:(num_cols - 1)) {
      # Calculate the coordinates for this specific tile
      west <- main_bbox$west + (j * tile_width_base)
      south <- main_bbox$south + (i * tile_height_base)
      east <- west + tile_width_base
      north <- south + tile_height_base
      
      # Add the overlap (except for the edges of the main box)
      # This logic expands each tile slightly to create the overlap
      current_west <- if (j == 0) west else west - overlap_width
      current_south <- if (i == 0) south else south - overlap_height
      current_east <- if (j == num_cols - 1) east else east + overlap_width
      current_north <- if (i == num_rows - 1) north else north + overlap_height
      
      # Store the calculated bounding box in our list
      bbox_list[[tile_counter]] <- data.frame(
        tile_id = tile_counter,
        west = current_west,
        south = current_south,
        east = current_east,
        north = current_north
      )
      tile_counter <- tile_counter + 1
    }
  }
  bbox_df <- do.call(rbind, bbox_list) 
  return(bbox_df)
}


############################################################################################################
#' @title Download a Batch of WEkEO Tiles (Internal Helper)
#' @description Performs a single, non-retrying pass to download a set of 
#'   data tiles. It is designed to be called by a wrapper function (like 
#'   `download_wekeo_data`) that manages the overall process and retries. 
#'   It uses `tryCatch` to handle individual download failures without 
#'   stopping the entire batch.
#'
#' @param tiles_to_download A data frame with at least the columns `tile_id`, `west`, 
#'   `south`, `east`, and `north`.
#' @param client An authenticated `hdar::Client` object.
#' @param output_dir A string representing the path to the directory where 
#'   files will be saved.
#' @param delay_seconds Numeric. The number of seconds to pause between 
#'   download attempts.
#'
#' @return A numeric vector containing the `tile_id`s of any downloads that 
#'   failed during this specific batch run.
.download_tile_batch <- function(tiles_to_download, client, output_dir, delay_seconds) {
  
  run_failed_tiles <- c()
  time_dif <- c()
  total_tiles <- nrow(tiles_to_download)
  
  if (total_tiles == 0) {
    return(run_failed_tiles) # Return an empty vector
  }
  
  for (i in 1:total_tiles) {
    start_time <- Sys.time()
    current_tile <- tiles_to_download[i, ]
    cat(paste0("\n- Processing Tile ID ", current_tile$tile_id, " (", i, "/", total_tiles, ") -\n"))
    
    query <- paste0(
      "{\n  \"dataset_id\": \"EO:EEA:DAT:CLC-PLUS\",\n  \"product_type\": \"Raster Layer\",\n  \"resolution\": \"10m\",\n  \"year\": \"2023\",\n  \"bbox\": [\n",
      current_tile$west, ",", current_tile$south, ",", current_tile$east, ",", current_tile$north,
      "\n  ],\n  \"itemsPerPage\": 200,\n  \"startIndex\": 0\n}"
    )
    
    tryCatch({
      matches <- client$search(query)
      if (length(matches$results) == 0) stop("No data found for this bounding box.")
      cat("Attempting download for tile:", current_tile$tile_id, "\n")
      matches$download(output_dir)
      cat("Tile", current_tile$tile_id, "downloaded successfully.\n")
      
    }, error = function(e) {
      cat("ERROR downloading Tile", current_tile$tile_id, ":", e$message, "\n")
      run_failed_tiles <<- c(run_failed_tiles, current_tile$tile_id)
      cat("Skipping this tile and continuing.\n")
    })
    
    time_spent <- as.numeric(difftime(Sys.time(), start_time, units = "mins"))
    time_dif[i] <- time_spent
    cat("Time spent:", round(time_spent, 2), "min\n")
    
    if (i < total_tiles) {
      time_est <- mean(time_dif, na.rm = TRUE) * (total_tiles - i)
      cat("Estimated time remaining for this batch:", round(time_est, 1), "min\n")
      cat("Pausing for", delay_seconds, "seconds...\n")
      Sys.sleep(delay_seconds)
    }
  }
  
  return(run_failed_tiles)
}


############################################################################################################
#' @title Download WEkEO Data with Automatic Retries
#' @description Downloads a list of tiles, automatically retries any failures,
#'              and provides a final report.
#'
#' @param bbox_df A data frame of all tiles to download, including a `tile_id` column.
#' @param client An authenticated hdar `Client` object.
#' @param output_dir The directory path where files should be saved.
#' @param retries The number of times to retry failed downloads. Default is 1.
#' @param delay_seconds The number of seconds to pause between downloads. Default is 120.
#'
#' @return A numeric vector containing the `tile_id`s of all downloads that
#'         failed after all attempts. Returns an empty vector on complete success.
download_wekeo_data <- function(bbox_df, client, output_dir, retries = 1, delay_seconds = 120) {
  
  # --- Initial Download Attempt ---
  cat("--- Starting Initial Download Attempt ---\n")
  failed_tiles <- .download_tile_batch(bbox_df, client, output_dir, delay_seconds)
  
  # --- Check for immediate success ---
  if (length(failed_tiles) == 0) {
    cat("\n\n--- SUCCESS! All tiles downloaded on the first attempt. ---\n")
    return(invisible(failed_tiles)) # Return empty vector, invisibly
  }
  
  cat("\n--- First pass complete. ---\n", length(failed_tiles), "tiles failed.\n")
  
  # --- Retry Loop ---
  for (i in 1:retries) {
    cat("\n--- Starting Retry Attempt", i, "of", retries, "---\n")
    
    # Create a new data frame containing only the rows for the currently failed tiles
    current_retry_df <- bbox_df[bbox_df$tile_id %in% failed_tiles, ]
    
    # Call the helper function again, but only with the failed tiles
    failed_tiles <- .download_tile_batch(current_retry_df, client, output_dir, delay_seconds)
    
    # If all retries succeeded, exit the loop early
    if (length(failed_tiles) == 0) {
      cat("\n\n--- SUCCESS! All previously failed tiles were downloaded on retry attempt", i, ". ---\n")
      break
    }
    
    cat("\n--- Retry attempt", i, "complete. ---\n", length(failed_tiles), "tiles still failed.\n")
  }
  
  # --- Final Report ---
  if (length(failed_tiles) > 0) {
    cat("\n\n--- Download process complete. ---\n")
    cat("The following", length(failed_tiles), "tiles FAILED TO DOWNLOAD after all attempts:\n")
    print(failed_tiles)
  }
  
  return(failed_tiles)
}