# packages
library(dplyr)
library(ggplot2)
library(sf)
library(rnaturalearth)
library(rnaturalearthdata)
library(countrycode)
library(patchwork)

# data
df <- WVS_TimeSeries_1981_2020_spss_v2_0

# ---- year
year_var <- "S020"

# country codes
if ("B_COUNTRY_ALPHA" %in% names(df)) {
  df <- df %>% mutate(iso3 = B_COUNTRY_ALPHA)
} else if ("Country" %in% names(df)) {
  df <- df %>% mutate(iso3 = countrycode(Country, "country.name", "iso3c"))
} else if ("S003" %in% names(df)) {
  df <- df %>%
    mutate(country_name = countrycode(S003, "un", "country.name", warn = FALSE),
           iso3 = countrycode(country_name, "country.name", "iso3c", warn = FALSE))
} else {
  stop("Ülke bilgisi bulunamadı (B_COUNTRY_ALPHA / Country / S003).")
}

# creating weighting column
w_var <- if ("W_WEIGHT" %in% names(df)) {
  "W_WEIGHT"
} else if ("S017" %in% names(df)) {
  "S017"
} else {
  NA_character_
}

# cleaning e040
df_e040 <- df %>%
  mutate(E040 = suppressWarnings(as.numeric(E040))) %>%
  filter(!is.na(E040), E040 >= 1, E040 <= 10,
         !is.na(iso3), !is.na(.data[[year_var]]))

# country-year means
if (!is.na(w_var) && w_var %in% names(df_e040)) {
  country_year <- df_e040 %>%
    filter(!is.na(.data[[w_var]])) %>%
    group_by(iso3, .data[[year_var]]) %>%
    summarise(
      mean_E040 = sum(E040 * .data[[w_var]], na.rm = TRUE) / sum(.data[[w_var]], na.rm = TRUE),
      n = n(),
      .groups = "drop"
    )
} else {
  country_year <- df_e040 %>%
    group_by(iso3, .data[[year_var]]) %>%
    summarise(mean_E040 = mean(E040, na.rm = TRUE), n = n(), .groups = "drop")
}

# selecting target year (recent years)
if (is.null(YEAR_TARGET)) {
  last_by_country <- country_year %>%
    group_by(iso3) %>%
    slice_max(order_by = .data[[year_var]], n = 1, with_ties = FALSE) %>%
    ungroup() %>%
    rename(year = !!year_var)
  map_data <- last_by_country
} else {
  map_data <- country_year %>%
    filter(.data[[year_var]] == YEAR_TARGET) %>%
    rename(year = !!year_var)
}

# visualization
world <- ne_countries(scale = "medium", returnclass = "sf") |>
  st_transform(4326) |>
  filter(iso_a3 != "ATA") |>
  select(iso_a3, admin, geometry)

map_sf <- world %>%
  left_join(map_data, by = c("iso_a3" = "iso3"))

# visualization with question text
question_text <- "Question E040 in WVS - 'Hard work brings success'
How would you place your views on this scale?
1 = In the long run, hard work usually brings a better life
10 = Hard work doesn't generally bring success - it's more a matter of luck and connections"

p_map <- ggplot(map_sf) +
  geom_sf(aes(fill = mean_E040), color = "grey30", size = 0.1) +
  scale_fill_viridis_c(option = "plasma", na.value = "grey90") +
  labs(title = question_text,
       subtitle = NULL,
       fill = "Average (1=Work, 10=Luck)") +
  theme_minimal()

# adding top 10 & bottom 10 to the map
ranked <- map_data %>%
  arrange(desc(mean_E040)) %>%
  mutate(
    rank = row_number(),
    country_name = countrycode(iso3, "iso3c", "country.name", warn = FALSE)
  )

top10 <- ranked %>% slice_head(n = 10)
bottom10 <- ranked %>% slice_tail(n = 10)

top_plot <- ggplot(top10, aes(x = reorder(country_name, mean_E040), y = mean_E040)) +
  geom_col(fill = "darkred") +
  coord_flip() +
  labs(title = "Top 10 (Luck/Connections)", x = NULL, y = "Mean E040") +
  theme_minimal(base_size = 10)

bottom_plot <- ggplot(bottom10, aes(x = reorder(country_name, mean_E040), y = mean_E040)) +
  geom_col(fill = "darkblue") +
  coord_flip() +
  labs(title = "Bottom 10 (Hard Work)", x = NULL, y = "Mean E040") +
  theme_minimal(base_size = 10)

# merging
final_plot <- p_map + (top_plot / bottom_plot) +
  plot_layout(widths = c(3, 1))

print(final_plot)
