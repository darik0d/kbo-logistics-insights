"""Writes docs/map-data.js for the interactive map on the project page: totals per postcode only, no companies.
Run map_background.py first (it makes the borders)."""
import json, pathlib, shutil, subprocess
root = pathlib.Path(__file__).resolve().parent.parent
TRIPS = ["Road freight", "Wholesale", "Industry", "Construction", "Warehouses", "Post and couriers"]
DIV = ["Land transport and pipelines", "Warehousing and support", "Water transport", "Air transport"]
SQL = """SET NOCOUNT ON; SELECT m.Place, m.PortArea, m.Latitude, m.Longitude, q.k, q.n FROM rpt.Municipality m JOIN (
SELECT MunicipalityKey, SectorGroup AS k, CAST(ROUND(TruckTrips,0) AS int) AS n FROM rpt.Traffic UNION ALL
SELECT f.MunicipalityKey, s.Division, SUM(f.ActiveCompanies) FROM rpt.DailyCount f JOIN rpt.Sector s ON s.SectorKey=f.SectorKey WHERE f.DateKey=(SELECT MAX(DateKey) FROM rpt.DailyCount) GROUP BY f.MunicipalityKey, s.Division
) q ON q.MunicipalityKey=m.MunicipalityKey WHERE m.Latitude IS NOT NULL"""
exe = shutil.which("sqlcmd") or r"C:\Program Files\Microsoft SQL Server\Client SDK\ODBC\170\Tools\Binn\SQLCMD.EXE"
tmp = root / "data/geo/page.txt"
subprocess.run([exe, "-S", "localhost", "-E", "-C", "-b", "-d", "KboLogistics", "-h", "-1", "-W", "-s", "|", "-f", "65001", "-o", str(tmp), "-Q", SQL], check=True)
places = {}
for line in tmp.read_text("utf-8-sig").splitlines():
    c = line.split("|")
    if len(c) != 6: continue
    # Same limits as the picture, scaled to 800 x 655
    p = places.setdefault(c[0], [c[0], "AGO".index(c[1][0]), round((float(c[3]) - 2.45) / 4.05 * 800, 1), round((51.56 - float(c[2])) / 2.11 * 655, 1), *[0] * 10])
    p[4 + (TRIPS + DIV).index(c[4])] += int(c[5])
js = lambda v: json.dumps(v, ensure_ascii=False, separators=(",", ":"))
(root / "docs/map-data.js").write_text(f"const BORDERS={(root / 'data/geo/paths.json').read_text()};\nconst TRIPS={js(TRIPS)},TYPES={js(DIV)};\nconst PLACES={js(list(places.values()))};\n", "utf8")
print(len(places), "postcodes,", sum(sum(p[4:10]) for p in places.values()), "trips,", sum(sum(p[10:]) for p in places.values()), "companies")
