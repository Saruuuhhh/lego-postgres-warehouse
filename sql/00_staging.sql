-- Layer 0: staging. Raw CSVs land here as text, exactly as delivered.
-- Nothing is typed or cleaned yet, so a bad value can never make the load fail silently.
DROP SCHEMA IF EXISTS mart CASCADE;
DROP SCHEMA IF EXISTS core CASCADE;
DROP SCHEMA IF EXISTS staging CASCADE;
CREATE SCHEMA staging;

CREATE TABLE staging.colors          (id text, name text, rgb text, is_trans text);
CREATE TABLE staging.themes          (id text, name text, parent_id text);
CREATE TABLE staging.sets            (set_num text, name text, year text, theme_id text, num_parts text);
CREATE TABLE staging.part_categories (id text, name text);
CREATE TABLE staging.parts           (part_num text, name text, part_cat_id text);
CREATE TABLE staging.inventories     (id text, version text, set_num text);
CREATE TABLE staging.inventory_parts (inventory_id text, part_num text, color_id text, quantity text, is_spare text);
CREATE TABLE staging.inventory_sets  (inventory_id text, set_num text, quantity text);
