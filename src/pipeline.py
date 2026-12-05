"""Build the Lego warehouse end to end: staging -> core -> mart -> quality checks -> analysis exports.

Usage:
    python src/pipeline.py                         # uses $LEGO_DSN or postgresql://lego@localhost:5433/lego
    python src/pipeline.py --dsn postgresql://user@host:5432/lego
"""
from __future__ import annotations

import argparse
import csv
import os
import re
import time
from pathlib import Path

import psycopg

ROOT = Path(__file__).resolve().parents[1]
SQL, RAW, RESULTS = ROOT / "sql", ROOT / "data" / "raw", ROOT / "results"
TABLES = ["colors", "themes", "sets", "part_categories", "parts",
          "inventories", "inventory_parts", "inventory_sets"]


def named_blocks(path: Path) -> list[tuple[str, str, str]]:
    """Split a file on '-- name: x [| severity | description]' markers -> [(name, meta, sql)]."""
    parts = re.split(r"^-- name: (.+)$", path.read_text(encoding="utf-8"), flags=re.M)
    out = []
    for header, body in zip(parts[1::2], parts[2::2]):
        name, *meta = [h.strip() for h in header.split("|")]
        out.append((name, meta, body.strip()))
    return out


def load_staging(cur) -> dict[str, int]:
    counts = {}
    for t in TABLES:
        with open(RAW / f"{t}.csv", encoding="utf-8") as f:
            next(f)  # header
            with cur.copy(f"COPY staging.{t} FROM STDIN WITH (FORMAT csv)") as cp:
                for line in f:
                    cp.write(line)
        cur.execute(f"SELECT count(*) FROM staging.{t}")
        counts[t] = cur.fetchone()[0]
    return counts


def write_csv(path: Path, cur) -> None:
    cols = [d.name for d in cur.description]
    with open(path, "w", newline="", encoding="utf-8") as f:
        w = csv.writer(f)
        w.writerow(cols)
        w.writerows(cur.fetchall())


def run(dsn: str) -> None:
    RESULTS.mkdir(exist_ok=True)
    log = []
    t0 = time.time()
    with psycopg.connect(dsn, autocommit=False) as conn, conn.cursor() as cur:
        cur.execute((SQL / "00_staging.sql").read_text())
        counts = load_staging(cur)
        log.append("staging rows: " + ", ".join(f"{k}={v:,}" for k, v in counts.items()))
        cur.execute((SQL / "01_core.sql").read_text())
        cur.execute((SQL / "02_mart.sql").read_text())

        # quality gate
        dq_rows, failed = [], []
        for name, (severity, desc), sql in named_blocks(SQL / "03_quality_checks.sql"):
            cur.execute(sql)
            n = cur.fetchone()[0]
            status = "PASS" if n == 0 else ("FAIL" if severity == "error" else "WARN")
            dq_rows.append((name, severity, n, status, desc))
            if status == "FAIL":
                failed.append(name)
        with open(RESULTS / "data_quality.csv", "w", newline="", encoding="utf-8") as f:
            w = csv.writer(f)
            w.writerow(["check", "severity", "rows", "status", "description"])
            w.writerows(dq_rows)
        log += [f"DQ {s:4} {n:>6,}  {name}" for name, _, n, s, _ in dq_rows]
        if failed:
            conn.rollback()
            raise SystemExit(f"quality gate failed: {failed}")
        conn.commit()

        for name, _, sql in named_blocks(SQL / "04_analysis.sql"):
            cur.execute(sql)
            write_csv(RESULTS / f"{name}.csv", cur)
            log.append(f"exported results/{name}.csv")

    log.append(f"done in {time.time() - t0:.1f}s")
    (RESULTS / "run_log.txt").write_text("\n".join(log) + "\n", encoding="utf-8")
    print("\n".join(log))


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--dsn", default=os.environ.get("LEGO_DSN", "postgresql://lego@localhost:5433/lego"))
    run(ap.parse_args().dsn)
