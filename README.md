# LEGO Data Warehouse in PostgreSQL

A layered warehouse built in **PostgreSQL 17**: raw CSVs → **staging** → typed and constrained **core** model → **star-schema mart** with a read-only BI role. A Python runner adds a **data-quality gate** and exports the analysis results. The full rebuild (580k inventory rows) takes about 3 minutes on a laptop.

![Top colours](figures/top_colors.png)

## Architecture

```
data/raw/*.csv
   │  COPY (psycopg)
   ▼
staging.*      all text, exactly as delivered
   │  01_core.sql: cast types, PK / FK / CHECK constraints, fix known data issues
   ▼
core.*         8 normalised tables, referentially sound
   │  02_mart.sql: recursive theme hierarchy, latest inventory per set
   ▼
mart.*         fact_set_parts + dim_set, dim_theme, dim_part, dim_color  (bi_reader: SELECT only)
   │  03_quality_checks.sql: "error" checks must be 0 or the load rolls back
   ▼
results/*.csv  04_analysis.sql exports + data_quality.csv + run_log.txt
```

```mermaid
erDiagram
    fact_set_parts }o--|| dim_set : set_num
    fact_set_parts }o--|| dim_part : part_num
    fact_set_parts }o--|| dim_color : color_id
    dim_set }o--|| dim_theme : theme_id
    fact_set_parts {
        varchar set_num PK
        varchar part_num PK
        int color_id PK
        bool is_spare PK
        int quantity
    }
    dim_set {
        varchar set_num PK
        smallint year
        text root_theme
        int pieces_in_inventory
        int distinct_colors
    }
```

**Fact grain:** one row per set × part × colour × spare flag, taken from each set's **latest** inventory version, so re-released sets are not double-counted.

## Data-quality findings

| Check | Rows | Handling |
|---|---:|---|
| Sets reporting `num_parts = -1` | 3 | the typed layer rejected them; stored as NULL (unknown) |
| Parts used in sets but missing from `parts.csv` | 17 | kept as flagged placeholder parts, so no pieces are lost |
| Sets with several inventory versions | 8 | latest version used in the fact table |
| Inventories that list no parts | 957 | mostly sets made only of other sets (`inventory_sets`) |
| Sets reporting 0 parts | 473 | books, gear and bundles; excluded from size analysis |
| Reported `num_parts` ≠ pieces in inventory | 50 | documented; analysis uses the inventory |
| Duplicate sets / lost fact rows / orphan themes | 0 | hard gate: the load rolls back if any are non-zero |

Full output: [`results/data_quality.csv`](results/data_quality.csv).

## Analysis

**11,673 sets · 614 themes · 26,010 parts · 135 colours · 579,548 fact rows · 1.89 million pieces · 1950–2017** (2017 is a partial year).

| Question | Finding |
|---|---|
| How big did the colour palette get? | Colours in use across all sets released in a year rose from 10 (1970) to 20 (1990), **peaked at 98 in 2005**, then dropped to about 60–73 from 2008 onwards. |
| Are individual sets getting more colourful? | Yes: an average set used **4.4 colours in 1970 and 15.0 in 2017**, with most of the rise after 2005. |
| Which colours dominate? | Black (20.6%), white (11.6%) and light bluish grey (10.4%) make up **42.6% of all pieces**. |
| Which themes rely most on parts made just for them? | Collectible Minifigures (67.4% of their parts appear in no other set), Duplo (51.5%), Star Wars (33.0%). |

![Colour palette](figures/palette_by_year.png)

### Fixing the "unique parts" logic
The usual solution to this exercise marks a part as unique when it has exactly **one inventory row**. That is the wrong unit: a part used in one set but in two colours has two rows, and sets with several inventory versions repeat their rows. The corrected rule counts **distinct sets** from each set's latest inventory ([`04_analysis.sql`](sql/04_analysis.sql)):

| Method | Parts marked unique |
|---|---:|
| One inventory row (original) | 11,724 |
| Exactly one distinct set (corrected) | 11,865 |
| Truly unique parts the original rule misses | 142 |
| Parts the original rule wrongly marks unique | 1 |

The gap is small (about 1.2%), but it is a logic error, not noise, and it falls on the parts that matter: parts made in several colours for a single set.

<p>
<img src="figures/colors_per_set.png" width="49%">
<img src="figures/exclusive_parts_by_theme.png" width="49%">
</p>

## Run it

```bash
pip install -r requirements.txt
createdb lego                          # any PostgreSQL 13+
python src/pipeline.py --dsn postgresql://USER@localhost:5432/lego
python src/charts.py
```

## Stack
PostgreSQL 17 · SQL (CTEs, recursive CTEs, window functions, `DISTINCT ON`, constraints) · Python · psycopg 3 · pandas · matplotlib

---
*The dataset (Rebrickable LEGO catalogue) and the original idea come from the public [LEGO SQL challenge by Will Sutton](https://github.com/wjsutton/lego_analysis_challenge), which I first worked through in my HND Data Engineering module. This repository is my own redesign: a layered warehouse, star schema, data-quality gate and new analysis.*
