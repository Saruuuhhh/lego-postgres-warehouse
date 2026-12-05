"""Charts from the exported query results (no database needed)."""
from pathlib import Path

import matplotlib.pyplot as plt
import pandas as pd

ROOT = Path(__file__).resolve().parents[1]
R, F = ROOT / "results", ROOT / "figures"
F.mkdir(exist_ok=True)
plt.rcParams.update({"axes.spines.top": False, "axes.spines.right": False, "font.size": 11})

size = pd.read_csv(R / "set_size_by_year.csv").query("year >= 1970")
pal = pd.read_csv(R / "palette_by_year.csv").query("year >= 1970")
themes = pd.read_csv(R / "exclusive_parts_by_theme.csv").sort_values("exclusive_pct")
colors = pd.read_csv(R / "top_colors_by_pieces.csv").sort_values("pieces")

fig, ax = plt.subplots(figsize=(9, 4.5))
ax.plot(size.year, size.avg_colors_per_set, color="#d01012", lw=2.5)
ax.set(title="Average number of colours in one LEGO set, 1970–2017", ylabel="colours per set", xlabel="")
ax.grid(axis="y", alpha=.3)
fig.tight_layout(); fig.savefig(F / "colors_per_set.png", dpi=150); plt.close(fig)

fig, ax = plt.subplots(figsize=(9, 4.5))
ax.plot(pal.year, pal.distinct_colors_in_use, color="#0055bf", lw=2.5)
ax.set(title="Distinct colours used across all sets released that year", ylabel="colours", xlabel="")
ax.grid(axis="y", alpha=.3)
fig.tight_layout(); fig.savefig(F / "palette_by_year.png", dpi=150); plt.close(fig)

fig, ax = plt.subplots(figsize=(9, 5))
ax.barh(themes.root_theme, themes.exclusive_pct, color="#f2cd37", edgecolor="#333")
ax.set(title="Share of a theme's parts found in no other set (themes with 50+ sets)", xlabel="% exclusive parts")
fig.tight_layout(); fig.savefig(F / "exclusive_parts_by_theme.png", dpi=150); plt.close(fig)

fig, ax = plt.subplots(figsize=(9, 5))
ax.barh(colors.color_name, colors.pct_of_pieces, color="#" + colors.rgb, edgecolor="#333")
ax.set(title="Top 10 colours by share of all pieces", xlabel="% of pieces")
fig.tight_layout(); fig.savefig(F / "top_colors.png", dpi=150); plt.close(fig)
print("charts saved to", F)
