-- Layer 1: core. Typed, constrained, normalised copy of the source model.
-- Every key and relationship is enforced, so anything that reaches the marts is referentially sound.
CREATE SCHEMA core;

CREATE TABLE core.colors (
    color_id   integer PRIMARY KEY,
    name       varchar(50) NOT NULL,
    rgb        char(6)     NOT NULL CHECK (rgb ~ '^[0-9A-F]{6}$'),
    is_trans   boolean     NOT NULL
);

CREATE TABLE core.themes (
    theme_id   integer PRIMARY KEY,
    name       varchar(50) NOT NULL,
    parent_id  integer REFERENCES core.themes (theme_id)
);

CREATE TABLE core.sets (
    set_num    varchar(20) PRIMARY KEY,
    name       varchar(100) NOT NULL,
    year       smallint     NOT NULL CHECK (year BETWEEN 1940 AND 2030),
    theme_id   integer      NOT NULL REFERENCES core.themes (theme_id),
    num_parts  integer      CHECK (num_parts >= 0)               -- as reported by the source; NULL = unknown
);

CREATE TABLE core.part_categories (
    part_cat_id integer PRIMARY KEY,
    name        varchar(100) NOT NULL
);

CREATE TABLE core.parts (
    part_num       varchar(20) PRIMARY KEY,
    name           varchar(250),
    part_cat_id    integer REFERENCES core.part_categories (part_cat_id),
    is_placeholder boolean NOT NULL DEFAULT false               -- true = referenced but missing from parts.csv
);

CREATE TABLE core.inventories (
    inventory_id integer PRIMARY KEY,
    version      smallint    NOT NULL CHECK (version >= 1),
    set_num      varchar(20) NOT NULL REFERENCES core.sets (set_num),
    UNIQUE (set_num, version)
);

CREATE TABLE core.inventory_parts (
    inventory_id integer     NOT NULL REFERENCES core.inventories (inventory_id),
    part_num     varchar(20) NOT NULL REFERENCES core.parts (part_num),
    color_id     integer     NOT NULL REFERENCES core.colors (color_id),
    quantity     integer     NOT NULL CHECK (quantity > 0),
    is_spare     boolean     NOT NULL,
    PRIMARY KEY (inventory_id, part_num, color_id, is_spare)
);

CREATE TABLE core.inventory_sets (
    inventory_id integer     NOT NULL REFERENCES core.inventories (inventory_id),
    set_num      varchar(20) NOT NULL REFERENCES core.sets (set_num),
    quantity     integer     NOT NULL CHECK (quantity > 0),
    PRIMARY KEY (inventory_id, set_num)
);

-- Load, typing as we go. Parents first so the foreign keys are satisfied.
INSERT INTO core.colors
SELECT id::int, name, upper(rgb), is_trans = 't' FROM staging.colors;

-- Themes reference themselves: insert without parents, then attach them.
INSERT INTO core.themes (theme_id, name)
SELECT id::int, name FROM staging.themes;
UPDATE core.themes t SET parent_id = s.parent_id::int
FROM staging.themes s
WHERE t.theme_id = s.id::int AND nullif(s.parent_id, '') IS NOT NULL;

INSERT INTO core.sets
-- Data-quality fix: a few sets report num_parts = -1 (a "not known" code). Store as NULL, never as a count.
SELECT set_num, name, year::smallint, theme_id::int,
       CASE WHEN num_parts::int < 0 THEN NULL ELSE num_parts::int END
FROM staging.sets;

INSERT INTO core.part_categories
SELECT id::int, name FROM staging.part_categories;

INSERT INTO core.parts (part_num, name, part_cat_id)
SELECT part_num, name, part_cat_id::int FROM staging.parts;

-- Data-quality fix: parts that appear in set inventories but not in parts.csv.
-- Dropping those rows would silently lose pieces, so keep them as flagged placeholders.
INSERT INTO core.parts (part_num, name, part_cat_id, is_placeholder)
SELECT DISTINCT ip.part_num, NULL::varchar, NULL::int, true
FROM staging.inventory_parts ip
LEFT JOIN staging.parts p ON p.part_num = ip.part_num
WHERE p.part_num IS NULL;

INSERT INTO core.inventories
SELECT id::int, version::smallint, set_num FROM staging.inventories;

INSERT INTO core.inventory_parts
SELECT inventory_id::int, part_num, color_id::int, quantity::int, is_spare = 't'
FROM staging.inventory_parts;

INSERT INTO core.inventory_sets
SELECT inventory_id::int, set_num, quantity::int FROM staging.inventory_sets;

CREATE INDEX ON core.inventory_parts (part_num);
CREATE INDEX ON core.inventory_parts (color_id);
CREATE INDEX ON core.sets (theme_id);
