"""Writes 02b_coordinates.sql from the GeoNames postcode file (data/geo/BE.zip, download.geonames.org/export/zip, CC BY 4.0)."""
import collections, pathlib, statistics, zipfile
root = pathlib.Path(__file__).resolve().parent
places = collections.defaultdict(list)
for line in zipfile.ZipFile(root.parent / "data/geo/BE.zip").read("BE.txt").decode("utf8").splitlines():
    c = line.split("\t"); places[c[1]].append((float(c[9]), float(c[10])))
# A postcode can hold several villages: take the middle one
loc = {z: (statistics.median(a for a, _ in v), statistics.median(b for _, b in v)) for z, v in places.items()}
# Set by hand (approximate): GeoNames gives all Antwerp city districts the same point, which would hide the port, and it misses 1804
loc.update({"2000": (51.2194, 4.4025), "2018": (51.2060, 4.4130), "2020": (51.1870, 4.3850), "2030": (51.2850, 4.3550), "2050": (51.2240, 4.3740), "2060": (51.2290, 4.4250), "1804": (50.9550, 4.4400)})
rows = [f"('{z}',{a:.4f},{b:.4f})" for z, (a, b) in sorted(loc.items())]
out = ["/* Coordinates per postcode, for the map. Source: GeoNames (geonames.org), CC BY 4.0. Written by make_coordinates.py. Safe to run again. */", "USE KboLogistics;", "GO",
       "DROP TABLE IF EXISTS dw.PostcodeLocation;", "CREATE TABLE dw.PostcodeLocation (Zipcode varchar(10) NOT NULL PRIMARY KEY, Latitude decimal(9,6) NOT NULL, Longitude decimal(9,6) NOT NULL);"]
for i in range(0, len(rows), 900): out.append("INSERT dw.PostcodeLocation VALUES\n" + ",\n".join(", ".join(rows[j:j + 6]) for j in range(i, min(i + 900, len(rows)), 6)) + ";")
out += ["GO", "UPDATE m SET Latitude=p.Latitude, Longitude=p.Longitude FROM dw.DimMunicipality m JOIN dw.PostcodeLocation p ON p.Zipcode=m.Zipcode;", "GO", ""]
(root / "02b_coordinates.sql").write_text("\n".join(out), "utf8"); print(len(rows), "postcodes")
