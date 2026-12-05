-- Analysis queries against the star schema. Each result is exported to results/<name>.csv.

-- name: exclusive_parts_method_check
-- The common approach counts a part as unique when it has exactly ONE inventory row.
-- That breaks when the same part comes in two colours in one set, or when a set has two inventory versions.
-- Correct rule: the part appears in exactly one distinct set.
WITH row_based AS (                       -- original method: COUNT(*) = 1 over all inventory rows
    SELECT ip.part_num
    FROM core.inventory_parts ip
    JOIN core.inventories i ON i.inventory_id = ip.inventory_id
    GROUP BY ip.part_num HAVING count(*) = 1
), set_based AS (                         -- fixed method (spares included, like the original)
    SELECT part_num FROM mart.fact_set_parts
    GROUP BY part_num HAVING count(DISTINCT set_num) = 1
)
SELECT
    (SELECT count(*) FROM row_based)                                            AS unique_by_row_count,
    (SELECT count(*) FROM set_based)                                            AS unique_by_distinct_sets,
    (SELECT count(*) FROM set_based s WHERE NOT EXISTS
        (SELECT 1 FROM row_based r WHERE r.part_num = s.part_num))              AS missed_by_row_method,
    (SELECT count(*) FROM row_based r WHERE NOT EXISTS
        (SELECT 1 FROM set_based s WHERE s.part_num = r.part_num))              AS wrongly_flagged_by_row_method;

-- name: set_size_by_year
SELECT year,
       count(*)                                                     AS sets,
       percentile_cont(0.5) WITHIN GROUP (ORDER BY pieces_in_inventory) AS median_pieces,
       round(avg(pieces_in_inventory), 1)                           AS avg_pieces,
       round(avg(distinct_colors), 1)                               AS avg_colors_per_set
FROM mart.dim_set
WHERE has_part_list AND pieces_in_inventory > 0
GROUP BY year ORDER BY year;

-- name: palette_by_year
SELECT s.year, count(DISTINCT f.color_id) AS distinct_colors_in_use
FROM mart.fact_set_parts f JOIN mart.dim_set s USING (set_num)
WHERE NOT f.is_spare
GROUP BY s.year ORDER BY s.year;

-- name: exclusive_parts_by_theme
-- Share of each root theme's distinct parts that appear in no other set (themes with 50+ sets).
WITH theme_parts AS (
    SELECT DISTINCT s.root_theme, f.part_num
    FROM mart.fact_set_parts f JOIN mart.dim_set s USING (set_num)
    WHERE NOT f.is_spare
)
SELECT tp.root_theme,
       (SELECT count(*) FROM mart.dim_set d WHERE d.root_theme = tp.root_theme) AS sets,
       count(*)                                    AS distinct_parts,
       count(*) FILTER (WHERE u.n_sets = 1)        AS exclusive_parts,
       round(100.0 * count(*) FILTER (WHERE u.n_sets = 1) / count(*), 1) AS exclusive_pct
FROM theme_parts tp JOIN mart.part_usage u USING (part_num)
GROUP BY tp.root_theme
HAVING (SELECT count(*) FROM mart.dim_set d WHERE d.root_theme = tp.root_theme) >= 50
ORDER BY exclusive_pct DESC
LIMIT 12;

-- name: top_colors_by_pieces
SELECT c.color_name, c.rgb, sum(f.quantity) AS pieces,
       round(100.0 * sum(f.quantity) / sum(sum(f.quantity)) OVER (), 1) AS pct_of_pieces
FROM mart.fact_set_parts f JOIN mart.dim_color c USING (color_id)
WHERE NOT f.is_spare
GROUP BY c.color_name, c.rgb
ORDER BY pieces DESC LIMIT 10;

-- name: warehouse_summary
SELECT (SELECT count(*) FROM mart.dim_set)              AS sets,
       (SELECT count(*) FROM mart.dim_theme)            AS themes,
       (SELECT count(*) FROM mart.dim_part)             AS parts,
       (SELECT count(*) FROM mart.dim_color)            AS colors,
       (SELECT count(*) FROM mart.fact_set_parts)       AS fact_rows,
       (SELECT sum(quantity) FROM mart.fact_set_parts WHERE NOT is_spare) AS pieces,
       (SELECT min(year) FROM mart.dim_set)             AS first_year,
       (SELECT max(year) FROM mart.dim_set)             AS last_year;
