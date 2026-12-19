"""Draws the province borders (data/geo/provinces.geojson, NGI via public.opendatasoft.com) as belgium.png for the report, and as docs/map-data.js for the project page."""
import json, pathlib
from PIL import Image, ImageDraw
root = pathlib.Path(__file__).resolve().parent.parent
W0, W1, S0, S1 = 2.45, 6.5, 49.45, 51.56          # same limits as the axes in build_report.py
W, H, K = 1600, 1310, 2
xy = lambda p: ((p[0] - W0) / (W1 - W0) * W * K, (S1 - p[1]) / (S1 - S0) * H * K)
im = Image.new("RGB", (W * K, H * K), "white"); d = ImageDraw.Draw(im); paths = []
feats = json.loads((root / "data/geo/provinces.geojson").read_text("utf8"))["features"]
polys = [p for f in feats for p in (f["geometry"]["coordinates"] if f["geometry"]["type"] == "MultiPolygon" else [f["geometry"]["coordinates"]])]
for p in polys: d.polygon([xy(q) for q in p[0]], fill="#EEF1EF")
for p in polys:
    for i, ring in enumerate(p):
        if i: d.polygon([xy(q) for q in ring], fill="#EEF1EF")   # Brussels is the hole in Flemish Brabant
        d.line([xy(q) for q in ring], fill="#B4BDB7", width=3 * K, joint="curve")
        pts = [xy(q) for q in ring]; keep = [pts[0]]
        for q in pts: 
            if abs(q[0] - keep[-1][0]) + abs(q[1] - keep[-1][1]) > 8 * K: keep.append(q)
        paths.append("M" + "L".join(f"{x / K / 2:.0f} {y / K / 2:.0f}" for x, y in keep) + "Z")
out = root / "powerbi/KboLogistics.Report/StaticResources/RegisteredResources"; out.mkdir(parents=True, exist_ok=True)
im.resize((W, H), Image.LANCZOS).save(out / "belgium.png", optimize=True)
(root / "data/geo/paths.json").write_text(json.dumps(paths)); print("picture", (out / "belgium.png").stat().st_size, "paths", sum(map(len, paths)))
