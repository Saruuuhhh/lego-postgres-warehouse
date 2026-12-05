-- Layer 2: mart. A star schema for analysis and BI tools.
--   fact_set_parts  grain: one row per set x part x colour x spare-flag, using the set's LATEST inventory
--   dim_set, dim_theme, dim_part, dim_color
CREATE SCHEMA mart;

-- Theme hierarchy flattened with a recursive CTE: every theme knows its root (e.g. "Star Wars", "Technic").
CREATE TABLE mart.dim_theme AS
WITH RECURSIVE tree AS (
    SELECT theme_id, name, parent_id, theme_id AS root_id, 0 AS depth
    FROM core.themes WHERE parent_id IS NULL
    UNION ALL
    SELECT c.theme_id, c.name, c.parent_id, t.root_id, t.depth + 1
    FROM core.themes c JOIN tree t ON c.parent_id = t.theme_id
)
SELECT t.theme_id, t.name AS theme_name, p.name AS parent_theme, r.name AS root_theme, t.depth
FROM tree t
LEFT JOIN core.themes p ON p.theme_id = t.parent_id
JOIN core.themes r ON r.theme_id = t.root_id;
ALTER TABLE mart.dim_theme ADD PRIMARY KEY (theme_id);

-- Some sets have several inventory versions (re-releases / corrections). Use the latest one only,
-- otherwise those sets would be counted twice.
CREATE TABLE mart.latest_inventory AS
SELECT DISTINCT ON (set_num) set_num, inventory_id, version
FROM core.inventories
ORDER BY set_num, version DESC;
ALTER TABLE mart.latest_inventory ADD PRIMARY KEY (set_num);

CREATE TABLE mart.fact_set_parts AS
SELECT li.set_num, ip.part_num, ip.color_id, ip.is_spare, ip.quantity
FROM mart.latest_inventory li
JOIN core.inventory_parts ip ON ip.inventory_id = li.inventory_id;
ALTER TABLE mart.fact_set_parts ADD PRIMARY KEY (set_num, part_num, color_id, is_spare);
CREATE INDEX ON mart.fact_set_parts (part_num);

CREATE TABLE mart.dim_set AS
SELECT s.set_num, s.name AS set_name, s.year, (s.year / 10) * 10 AS decade,
       s.theme_id, th.theme_name, th.root_theme,
       s.num_parts AS num_parts_reported,
       coalesce(f.pieces, 0) AS pieces_in_inventory,       -- non-spare pieces actually listed
       coalesce(f.distinct_parts, 0) AS distinct_parts,
       coalesce(f.distinct_colors, 0) AS distinct_colors,
       f.set_num IS NOT NULL AS has_part_list
FROM core.sets s
JOIN mart.dim_theme th ON th.theme_id = s.theme_id
LEFT JOIN (
    SELECT set_num, sum(quantity) AS pieces, count(DISTINCT part_num) AS distinct_parts,
           count(DISTINCT color_id) AS distinct_colors
    FROM mart.fact_set_parts WHERE NOT is_spare GROUP BY set_num
) f ON f.set_num = s.set_num;
ALTER TABLE mart.dim_set ADD PRIMARY KEY (set_num);

CREATE TABLE mart.dim_part AS
SELECT p.part_num, p.name AS part_name, pc.name AS category, p.is_placeholder
FROM core.parts p LEFT JOIN core.part_categories pc ON pc.part_cat_id = p.part_cat_id;
ALTER TABLE mart.dim_part ADD PRIMARY KEY (part_num);

CREATE TABLE mart.dim_color AS
SELECT color_id, name AS color_name, rgb, is_trans FROM core.colors;
ALTER TABLE mart.dim_color ADD PRIMARY KEY (color_id);

ALTER TABLE mart.fact_set_parts
    ADD FOREIGN KEY (set_num)  REFERENCES mart.dim_set (set_num),
    ADD FOREIGN KEY (part_num) REFERENCES mart.dim_part (part_num),
    ADD FOREIGN KEY (color_id) REFERENCES mart.dim_color (color_id);

-- How many different sets each part appears in (non-spare). A part is "exclusive" when that number is 1.
CREATE VIEW mart.part_usage AS
SELECT part_num, count(DISTINCT set_num) AS n_sets
FROM mart.fact_set_parts WHERE NOT is_spare
GROUP BY part_num;

-- Read-only role for BI tools (Power BI / Tableau connect with this, never as the owner).
DO $$ BEGIN
    IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'bi_reader') THEN
        CREATE ROLE bi_reader NOLOGIN;
    END IF;
END $$;
GRANT USAGE ON SCHEMA mart TO bi_reader;
GRANT SELECT ON ALL TABLES IN SCHEMA mart TO bi_reader;
