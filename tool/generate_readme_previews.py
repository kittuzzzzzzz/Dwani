#!/usr/bin/env python3
"""Generate clearly-labeled MOCK preview images for the README.

These are simple vector mockups, NOT real screenshots of the app.
Every preview carries a "PREVIEW - mock, not a real screenshot"
banner. Replace them with real device captures (see the Screenshots
section of README.md) before treating them as product imagery.

SVGs are plain text, so they can be committed/pushed like code.
Usage: python3 tool/generate_readme_previews.py
Writes docs/screenshots/preview-*.svg
"""
from pathlib import Path

OUT = Path(__file__).resolve().parent.parent / "docs" / "screenshots"

SCREENS = [
    ("home", "Home", "Your music, from everywhere",
     ["Good evening", "Recently played", "Malayalam hits", "Live radio"]),
    ("now-playing", "Now Playing", "Crossfade, lyrics, karaoke",
     ["Album artwork", "Synced lyrics", "Queue  •  Like  •  Next"]),
    ("library", "Library", "Playlists, downloads, stats",
     ["Your Playlists", "Imported from Spotify", "Listening Stats"]),
    ("widgets", "Home Widgets", "Like and queue from your home screen",
     ["Now Playing 4x2", "Mini Bar 4x1", "Large artwork"]),
]


def preview_svg(title: str, subtitle: str, rows: list[str]) -> str:
    row_svg = ""
    y = 250
    for row in rows:
        row_svg += (
            f'<rect x="70" y="{y}" width="260" height="54" rx="14" '
            f'fill="#ffffff" fill-opacity="0.10"/>'
            f'<circle cx="102" cy="{y + 27}" r="15" fill="#38bdf8" '
            f'fill-opacity="0.55"/>'
            f'<text x="130" y="{y + 33}" font-family="sans-serif" '
            f'font-size="16" fill="#e2e8f0">{row}</text>'
        )
        y += 70
    return f'''<svg xmlns="http://www.w3.org/2000/svg" width="400" height="640" viewBox="0 0 400 640">
  <defs>
    <linearGradient id="bg" x1="0" y1="0" x2="1" y2="1">
      <stop offset="0" stop-color="#071224"/>
      <stop offset="1" stop-color="#0b2a4a"/>
    </linearGradient>
  </defs>
  <rect width="400" height="640" fill="url(#bg)"/>
  <rect x="45" y="35" width="310" height="540" rx="36" fill="#ffffff" fill-opacity="0.06" stroke="#38bdf8" stroke-opacity="0.45"/>
  <circle cx="200" cy="140" r="46" fill="#38bdf8" fill-opacity="0.35"/>
  <text x="200" y="150" text-anchor="middle" font-family="sans-serif" font-size="34" fill="#e0f2fe">&#9835;</text>
  <text x="200" y="225" text-anchor="middle" font-family="sans-serif" font-size="26" font-weight="bold" fill="#f8fafc">{title}</text>
  {row_svg}
  <rect x="0" y="592" width="400" height="48" fill="#f59e0b"/>
  <text x="200" y="622" text-anchor="middle" font-family="sans-serif" font-size="15" font-weight="bold" fill="#1c1917">PREVIEW - mock, not a real screenshot</text>
  <text x="200" y="40" text-anchor="middle" font-family="sans-serif" font-size="13" fill="#94a3b8">{subtitle}</text>
</svg>
'''


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    for slug, title, subtitle, rows in SCREENS:
        path = OUT / f"preview-{slug}.svg"
        path.write_text(preview_svg(title, subtitle, rows), encoding="utf-8")
        print(f"wrote {path}")


if __name__ == "__main__":
    main()
