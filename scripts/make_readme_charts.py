#!/usr/bin/env python3
"""Draw the README charts (artwork/*.svg) from numbers measured on the Thor.

Every number below is copied from device/baseline/FINDINGS.md or README.md tables; the charts
follow GitHub's light/dark theme through prefers-color-scheme.
Usage: python3 scripts/make_readme_charts.py
"""
import os
from xml.sax.saxutils import escape

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "artwork")

STYLE = """<style>
  text { font-family: system-ui, -apple-system, "Segoe UI", sans-serif; }
  .bg { fill: #ffffff; stroke: rgba(11,11,11,0.10); }
  .ink { fill: #191919; } .ink2 { fill: #666666; }
  .axis { stroke: #c2c2c2; } .grid { stroke: #e7e7e7; }
  .a { fill: #2f6fed; } .b { fill: #f47230; } .q { fill: #c2c2c2; }
  @media (prefers-color-scheme: dark) {
    .bg { fill: #191919; stroke: rgba(255,255,255,0.10); }
    .ink { fill: #efefef; } .ink2 { fill: #9c9c9c; }
    .axis { stroke: #474747; } .grid { stroke: #303030; }
    .a { fill: #4d86f5; } .b { fill: #e76624; } .q { fill: #5c5c5c; }
  }
</style>"""


def text(x, y, s, cls="ink", size=14, anchor="start", bold=False):
    w = ' font-weight="600"' if bold else ""
    return (f'<text class="{cls}" x="{x:.1f}" y="{y:.1f}" font-size="{size}" '
            f'text-anchor="{anchor}"{w}>{escape(s)}</text>')


def bar(x, y, w, h, cls):
    w = max(w, 1.0)
    r = min(4.0, w / 2)
    return (f'<path class="{cls}" d="M{x:.1f},{y:.1f} h{w - r:.1f} a{r},{r} 0 0 1 {r},{r} '
            f'v{h - 2 * r:.1f} a{r},{r} 0 0 1 -{r},{r} h-{w - r:.1f} z"/>')


def chart(name, title, subtitle, rows, series, vmax, unit, fmt, legend_note=""):
    """Horizontal grouped bars: rows = [(label, [v1, v2, ...])], series = [(name, cls)]."""
    width, left, right = 1000, 300, 110
    bar_h, gap_in, gap_row = 16, 4, 18
    top = 112
    group = len(series) * bar_h + (len(series) - 1) * gap_in
    height = top + len(rows) * (group + gap_row) + 24
    scale = (width - left - right) / vmax
    out = [f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {width} {height}" role="img" '
           f'aria-label="{escape(title)}">', STYLE,
           f'<rect class="bg" x="0.5" y="0.5" width="{width - 1}" height="{height - 1}" rx="10"/>',
           text(32, 42, title, size=19, bold=True), text(32, 66, subtitle, "ink2")]
    lx = 32
    for sname, cls in series:
        out.append(f'<rect class="{cls}" x="{lx}" y="80" width="12" height="12" rx="2"/>')
        out.append(text(lx + 18, 91, sname, "ink2", 13))
        lx += 18 + 7.5 * len(sname) + 28
    if legend_note:
        out.append(text(width - 32, 91, legend_note, "ink2", 13, "end"))
    y = top
    for label, values in rows:
        out.append(text(left - 14, y + group / 2 + 5, label, anchor="end"))
        for (sname, cls), v in zip(series, values):
            w = v * scale
            out.append(bar(left, y, w, bar_h, cls))
            out.append(text(left + w + 8, y + bar_h - 3, fmt(v) + unit, size=13, bold=True))
            y += bar_h + gap_in
        y += gap_row - gap_in
    out.append(f'<line class="axis" x1="{left}" x2="{left}" y1="{top - 8}" y2="{y - gap_row + 8}" '
               'stroke-width="1"/>')
    out.append("</svg>")
    path = os.path.join(OUT, name)
    with open(path, "w") as f:
        f.write("\n".join(out) + "\n")
    print(path)


def main():
    os.makedirs(OUT, exist_ok=True)
    # README "Usable memory by workload": stock lzo-rle 4G vs. lzo-rle + zstd recompression 6G
    # (value after recompression).
    chart("zram_usable_memory.svg",
          "Usable memory per workload (8 GB Thor, RAM + full zram)",
          "Model from real memory samples on the device (scripts/zram_scenarios.sh).",
          [("PC game (Winlator/DroidDeck)", [9.2, 10.6]),
           ("Switch (Eden)", [8.5, 9.4]),
           ("PS2 / 3DS / RetroArch", [9.9, 11.6]),
           ("Android game", [9.0, 10.2]),
           ("Background apps", [10.5, 12.4])],
          [("Stock: lzo-rle, 4 GB zram", "q"), ("This kernel + thor-tuner: lzo-rle + zstd, 6 GB", "a")],
          13.0, " GiB", lambda v: f"{v:.1f}")
    # FINDINGS "Fan curve and efficiency point": GPU cap vs. extra power under AYN GPU stress.
    caps = [(220, 1.39), (295, 1.84), (348, 2.12), (401, 2.37), (475, 3.51), (550, 4.05),
            (615, 4.71), (680, 5.74)]
    chart("gpu_efficiency.svg",
          "GPU clock cap: speed vs. extra power",
          "AYN GPU stress, 99 % busy, on battery. Speed = clock (assumes clock-bound work).",
          [(f"{mhz} MHz" + {401: "  (Max efficiency)", 550: "  (Efficient)", 680: "  (stock)"}.get(mhz, ""),
            [mhz / 680 * 100, w / 5.74 * 100]) for mhz, w in caps],
          [("Speed, % of 680 MHz", "a"), ("Extra power, % of 680 MHz (5.74 W)", "b")],
          100.0, " %", lambda v: f"{v:.0f}")
    # FINDINGS "Efficiency" CPU table: sha256 work/s and extra power per cluster cap
    # (one pinned worker per core). The 3187200 step of the prime core averaged only 2.7 GHz.
    p3 = [(1536000, 107, 1.90), (1920000, 127, 2.30), (2323200, 147, 2.83), (2707200, 166, 3.96),
          (2803200, 171, 3.98)]
    p7 = [(2092800, 41.9, 1.52), (2841600, 53.3, 2.07), (3187200, 58.6, 4.65)]
    tag = {1920000: "  (Max eff.)", 2323200: "  (Efficient)", 2803200: "  (stock)",
           2092800: "  (Max eff.)", 2841600: "  (Efficient)", 3187200: "  (stock)"}
    rows = [(f"4 cores {f / 1e6:.2f} GHz{tag.get(f, '')}", [w / 171 * 100, p / 3.98 * 100])
            for f, w, p in p3]
    rows += [(f"Prime core {f / 1e6:.2f} GHz{tag.get(f, '')}", [w / 58.6 * 100, p / 4.65 * 100])
             for f, w, p in p7]
    chart("cpu_efficiency.svg",
          "CPU clock cap: work done vs. extra power",
          "Measured throughput (sha256, all cores of the cluster busy), on battery. "
          "100 % = AYN's highest clock.",
          rows,
          [("Work done, % of the highest clock", "a"), ("Extra power, % of the highest clock", "b")],
          100.0, " %", lambda v: f"{v:.0f}")


if __name__ == "__main__":
    main()
