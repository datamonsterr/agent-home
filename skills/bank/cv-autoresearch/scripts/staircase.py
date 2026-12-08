#!/usr/bin/env python3
"""Render a best-so-far SVG from an ordered, single-benchmark TSV ledger."""

import argparse
import csv
from html import escape
from math import isfinite
from pathlib import Path


def read_best(path, metric, lower_is_better):
    choose_best = min if lower_is_better else max
    best = []
    with path.open(encoding="utf-8", newline="") as ledger:
        rows = csv.DictReader(ledger, delimiter="\t", strict=True)
        if metric not in (rows.fieldnames or ()) or "decision" not in rows.fieldnames:
            raise ValueError(f"expected columns {metric!r} and 'decision'")
        for index, row in enumerate(rows):
            decision = row["decision"]
            allowed = ("keep", "discard") if index else ("baseline",)
            if decision not in allowed or None in row:
                raise ValueError(f"experiment {index}: invalid row or decision")
            if decision == "baseline" or decision == "keep":
                score = float(row[metric] or "nan")
                if not isfinite(score):
                    raise ValueError(f"experiment {index}: expected a finite {metric}")
                best.append(choose_best(best[-1], score) if best else score)
            else:
                best.append(best[-1])
    if not best:
        raise ValueError("expected a baseline row")
    return best


def render(best, metric):
    low, high = min(best), max(best)
    scale = max(abs(low), abs(high)) or 1
    span = high / scale - low / scale
    last = len(best) - 1
    left, right = 120, 600
    points = [
        (left + (right - left) * index / max(1, last),
         185 - 155 * (score / scale - low / scale) / span if span else 108)
        for index, score in enumerate(best)
    ]
    x, y = points[0]
    path = f"M{x:.2f},{y:.2f}" + "".join(f" H{x:.2f} V{y:.2f}" for x, y in points[1:])
    x, y = points[-1]
    ticks = [(30, high), (185, low)] if span else [(108, low)]
    labels = "\n".join(f'<text x="110" y="{y + 4}" text-anchor="end">{value:.8g}</text>'
                       for y, value in ticks)
    end_label = f'<text x="600" y="213" text-anchor="middle">{last}</text>' if last else ""
    return f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 640 252" role="img">
  <title>Best-so-far {escape(metric)} by experiment index</title>
  <rect width="640" height="252" fill="white"/>
  <path d="M120,30 V195 H600" fill="none" stroke="#475569"/>
  <path d="{path}" fill="none" stroke="#047857" stroke-width="3"/>
  <circle cx="{x:.2f}" cy="{y:.2f}" r="3" fill="#047857"/>
  <g fill="#0f172a" font-family="sans-serif" font-size="13">
    <text x="120" y="18">Best-so-far {escape(metric)}</text>
    {labels}
    <text x="120" y="213" text-anchor="middle">0</text>
    {end_label}
    <text x="360" y="238" text-anchor="middle">Experiment index</text>
  </g>
</svg>'''


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("results", type=Path)
    parser.add_argument("metric")
    parser.add_argument("--lower-is-better", action="store_true")
    args = parser.parse_args()
    try:
        print(render(read_best(args.results, args.metric, args.lower_is_better), args.metric))
    except (OSError, ValueError, csv.Error) as error:
        parser.exit(1, f"{error}\n")
