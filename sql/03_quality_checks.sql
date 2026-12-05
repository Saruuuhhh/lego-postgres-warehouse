-- Data-quality checks. Each block returns one number: how many rows break the rule.
-- severity "error" must be 0 or the pipeline stops; "warn" is reported and documented.

-- name: dup_sets | error | duplicate set numbers in staging
SELECT count(*) - count(DISTINCT set_num) FROM staging.sets;

-- name: negative_num_parts | warn | sets reporting num_parts = -1 in the source (stored as NULL)
SELECT count(*) FROM staging.sets WHERE num_parts::int < 0;

-- name: parts_missing_from_catalogue | warn | parts used in inventories but absent from parts.csv (kept as placeholders)
SELECT count(*) FROM core.parts WHERE is_placeholder;

-- name: sets_with_multiple_inventories | warn | sets with more than one inventory version (latest used)
SELECT count(*) FROM (SELECT set_num FROM core.inventories GROUP BY set_num HAVING count(*) > 1) x;

-- name: inventories_without_parts | warn | inventories that list no parts (mostly sets made only of other sets)
SELECT count(*) FROM core.inventories i
WHERE NOT EXISTS (SELECT 1 FROM core.inventory_parts ip WHERE ip.inventory_id = i.inventory_id);

-- name: sets_reporting_zero_parts | warn | sets whose num_parts is 0 (books, gear, bundles)
SELECT count(*) FROM core.sets WHERE num_parts = 0;

-- name: num_parts_mismatch | warn | sets where reported num_parts differs from the non-spare pieces in their inventory
SELECT count(*) FROM mart.dim_set WHERE has_part_list AND num_parts_reported <> pieces_in_inventory;

-- name: fact_rows_lost | error | inventory rows of latest inventories that did not reach the fact table
SELECT (SELECT count(*) FROM core.inventory_parts ip JOIN mart.latest_inventory li USING (inventory_id))
     - (SELECT count(*) FROM mart.fact_set_parts);

-- name: orphan_themes | error | sets whose theme is missing from the flattened hierarchy
SELECT count(*) FROM core.sets s LEFT JOIN mart.dim_theme t USING (theme_id) WHERE t.theme_id IS NULL;
