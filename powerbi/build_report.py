"""Writes the Power BI project (PBIP: TMDL model + PBIR report) as text files, so every change shows up in git. Run: python powerbi/build_report.py"""
import json, pathlib, uuid
ROOT = pathlib.Path(__file__).resolve().parent; NAME = "KboLogistics"
SM = ROOT / f"{NAME}.SemanticModel"; RP = ROOT / f"{NAME}.Report"; BASE = "https://developer.microsoft.com/json-schemas/fabric"
def tag(s): return str(uuid.uuid5(uuid.NAMESPACE_URL, "kbo/" + s))
def put(p, t): p.parent.mkdir(parents=True, exist_ok=True); p.write_text(t if isinstance(t, str) else json.dumps(t, indent=2, ensure_ascii=False), "utf8", newline="\n")
q = lambda s: s if s.isalnum() else f"'{s}'"
# ---------- model: table -> (view, {column: type}, hidden columns)
T = {
 "Date": ("Date", {"DateKey": "int64", "Date": "dateTime", "Year": "int64", "Quarter": "int64", "Month": "int64", "MonthName": "string", "YearMonth": "string"}, ["DateKey", "Month"]),
 "Sector": ("Sector", {"SectorKey": "int64", "NaceCode": "string", "Sector": "string", "Division": "string"}, ["SectorKey"]),
 "Municipality": ("Municipality", {"MunicipalityKey": "int64", "Zipcode": "string", "Municipality": "string", "Place": "string", "Province": "string", "PortArea": "string", "Latitude": "double", "Longitude": "double"}, ["MunicipalityKey"]),
 "Company": ("Company", {"CompanyKey": "int64", "EnterpriseNumber": "string", "CompanyName": "string", "JuridicalForm": "string", "StartDate": "dateTime", "SectorKey": "int64", "MunicipalityKey": "int64", "ValidFrom": "dateTime", "ValidTo": "dateTime", "IsCurrent": "boolean"}, ["CompanyKey", "SectorKey", "MunicipalityKey"]),
 "Event": ("Event", {"DateKey": "int64", "SectorKey": "int64", "MunicipalityKey": "int64", "EventType": "string", "IsSoleTrader": "boolean", "Companies": "int64"}, ["DateKey", "SectorKey", "MunicipalityKey", "Companies"]),
 "DailyCount": ("DailyCount", {"DateKey": "int64", "SectorKey": "int64", "MunicipalityKey": "int64", "IsSoleTrader": "boolean", "ActiveCompanies": "int64"}, ["DateKey", "SectorKey", "MunicipalityKey", "ActiveCompanies"]),
 "Quality": ("Quality", {"SnapshotDate": "dateTime", "CheckName": "string", "Severity": "string", "RowsFailed": "int64", "RowsChecked": "int64"}, []),
 "Traffic": ("Traffic", {"MunicipalityKey": "int64", "SectorGroup": "string", "Locations": "int64", "TruckTrips": "double"}, ["MunicipalityKey", "Locations", "TruckTrips"]),
 "TrafficCheck": ("TrafficCheck", {"Province": "string", "Estimate": "double", "Measured": "double"}, []),
 "TripRate": ("TripRate", {"SurveyName": "string", "SectorGroup": "string", "VehiclesIn": "double", "VehiclesOut": "double", "TrucksPerDay": "double"}, []),
 "LoadHistory": ("LoadHistory", {"ExtractNumber": "int64", "ExtractType": "string", "SnapshotDate": "dateTime", "Status": "string", "RowsStaged": "int64", "CompaniesNew": "int64", "CompaniesChanged": "int64", "CompaniesStopped": "int64", "Seconds": "int64"}, []),
}
M = [("Active companies", "VAR LastDay = CALCULATE(MAX(DailyCount[DateKey]), REMOVEFILTERS(Sector), REMOVEFILTERS(Municipality)) RETURN CALCULATE(SUM(DailyCount[ActiveCompanies]), DailyCount[DateKey] = LastDay)", "#,0"),
     ("Started since 2015", "CALCULATE(SUM(Event[Companies]), Event[EventType] = \"Started\")", "#,0"),
     ("Stopped", "CALCULATE(SUM(Event[Companies]), Event[EventType] = \"Stopped\") + 0", "#,0"),
     ("Events", "SUM(Event[Companies])", "#,0"),
     ("Share near the ports", "DIVIDE(CALCULATE([Active companies], Municipality[PortArea] IN {\"Antwerp\", \"Ghent\"}), [Active companies])", "0.0%"),
     ("Truck trips per day", "SUM(Traffic[TruckTrips])", "#,0"),
     ("Business locations", "SUM(Traffic[Locations])", "#,0"),
     ("Extra trips per day", "CALCULATE([Truck trips per day], KEEPFILTERS(Traffic[SectorGroup] = \"Warehouses\")) * SELECTEDVALUE(Growth[Extra warehouses], 0) / 100 + 0", "#,0"),
     ("Trips after growth", "[Truck trips per day] + [Extra trips per day]", "#,0")]
def table(name, view, cols, hidden):
    o = [f"table {q(name)}", f"\tlineageTag: {tag(name)}", ""]
    if name == "DailyCount":
        for m, dax, fmt in M: o += [f"\tmeasure {q(m)} = {dax}", f"\t\tformatString: {fmt}", f"\t\tlineageTag: {tag('m' + m)}", ""]
    for c, t in cols.items():
        o += [f"\tcolumn {c}", f"\t\tdataType: {t}"] + (["\t\tisHidden"] if c in hidden else []) + (["\t\tisKey"] if name == "Date" and c == "Date" else [])
        if t == "dateTime": o.append("\t\tformatString: dd/mm/yyyy")
        if t == "int64": o.append("\t\tformatString: 0")
        if name == "TrafficCheck" and t == "double": o.append("\t\tformatString: 0.0%")
        o += [f"\t\tlineageTag: {tag(name + c)}", f"\t\tsummarizeBy: none", f"\t\tsourceColumn: {c}"] + (["\t\tsortByColumn: Month"] if c == "MonthName" else []) + [""]
    o += [f"\tpartition {q(name)} = m", "\t\tmode: import", "\t\tsource =", "\t\t\t\tlet", "\t\t\t\t    Source = Sql.Database(\"localhost\", \"KboLogistics\"),", f"\t\t\t\t    Data = Source{{[Schema=\"rpt\",Item=\"{view}\"]}}[Data]" + ("," if any(t == "dateTime" for t in cols.values()) else "")]
    dates = [c for c, t in cols.items() if t == "dateTime"]
    if dates: o += ["\t\t\t\t    Typed = Table.TransformColumnTypes(Data, {" + ", ".join(f'{{"{c}", type date}}' for c in dates) + "})"]
    o += ["\t\t\t\tin", "\t\t\t\t    " + ("Typed" if dates else "Data"), ""]
    if name == "Date": o.insert(2, "\tdataCategory: Time")
    return "\n".join(o)
put(SM / "definition.pbism", {"version": "4.2", "settings": {}})
put(SM / "definition/database.tmdl", "database\n\tcompatibilityLevel: 1600\n")
put(SM / "definition/model.tmdl", "model Model\n\tculture: en-US\n\tdefaultPowerBIDataSourceVersion: powerBI_V3\n\tsourceQueryCulture: en-US\n\nannotation __PBI_TimeIntelligenceEnabled = 0\n\n" + "\n".join(f"ref table {q(t)}" for t in [*T, "Growth"]) + "\n\nref role Ghent\nref role Antwerp\n")
# What-if slider: a small calculated table with 0 to 100 percent
put(SM / "definition/tables/Growth.tmdl", "\n".join(["table Growth", f"\tlineageTag: {tag('Growth')}", "", "\tcolumn 'Extra warehouses'", "\t\tdataType: int64", "\t\tformatString: 0\"%\"", f"\t\tlineageTag: {tag('GrowthValue')}", "\t\tsummarizeBy: none", "\t\tsourceColumn: [Value]", "", "\t\textendedProperty ParameterMetadata =", "\t\t\t\t{", "\t\t\t\t  \"version\": 0", "\t\t\t\t}", "", "\tpartition Growth = calculated", "\t\tmode: import", "\t\tsource = GENERATESERIES(0, 100, 5)", ""]))
for n, (v, c, h) in T.items(): put(SM / f"definition/tables/{n}.tmdl", table(n, v, c, h))
rel = []
for f in ("Event", "DailyCount", "Company", "Traffic"):
    for k, d in (("DateKey", "Date"), ("SectorKey", "Sector"), ("MunicipalityKey", "Municipality")):
        if k in T[f][1]: rel += [f"relationship {tag(f + d)}", f"\tfromColumn: {f}.{k}", f"\ttoColumn: {q(d)}.{k}", ""]
put(SM / "definition/relationships.tmdl", "\n".join(rel))
# Row-level security: a user in role Ghent sees only the Ghent port area, also in the totals
for r in ("Ghent", "Antwerp"): put(SM / f"definition/roles/{r}.tmdl", f"role {r}\n\tmodelPermission: read\n\n\ttablePermission Municipality = Municipality[PortArea] = \"{r}\"\n")
# ---------- report
def col(t, c): return {"field": {"Column": {"Expression": {"SourceRef": {"Entity": t}}, "Property": c}}, "queryRef": f"{t}.{c}", "nativeQueryRef": c}
def mea(m): return {"field": {"Measure": {"Expression": {"SourceRef": {"Entity": "DailyCount"}}, "Property": m}}, "queryRef": f"DailyCount.{m}", "nativeQueryRef": m}
lit = lambda v: {"expr": {"Literal": {"Value": v}}}
def title(t): return {"title": [{"properties": {"show": lit("true"), "text": lit("'" + t.replace("'", "''") + "'"), "fontSize": lit("12D"), "bold": lit("true"), "fontColor": {"solid": {"color": lit("'#161616'")}}}}]}
GREEN = {"solid": {"color": lit("'#0B7F3A'")}}
def visual(kind, box, heading, roles, sort=None, filt=None, objects=None):
    v = {"$schema": f"{BASE}/item/report/definition/visualContainer/2.0.0/schema.json", "name": "", "position": dict(zip("xyzhw", (box[0], box[1], 0, box[3], box[2]))), "visual": {"visualType": kind}}
    v["position"] = {"x": box[0], "y": box[1], "z": 0, "width": box[2], "height": box[3], "tabOrder": 0}
    if roles:
        v["visual"]["query"] = {"queryState": {r: {"projections": p} for r, p in roles.items()}}
        if sort: v["visual"]["query"]["sortDefinition"] = {"sort": [{"field": sort[0]["field"], "direction": sort[1]}], "isDefaultSort": False}
    v["visual"]["objects"] = objects or ({"dataPoint": [{"properties": {"fill": GREEN}}]} if kind in ("clusteredColumnChart", "clusteredBarChart") else {"labels": [{"properties": {"labelDisplayUnits": lit("1D")}}]} if kind == "card" else {})
    v["visual"]["visualContainerObjects"] = title(heading) if heading else {}
    v["visual"]["drillFilterOtherVisuals"] = True
    if filt: v["filterConfig"] = {"filters": filt}
    return v
def text(box, s, size="20pt", bold=True, color="#0B7F3A"):
    v = visual("textbox", box, None, None); v["visual"]["objects"] = {"general": [{"properties": {"paragraphs": [{"textRuns": [{"value": s, "textStyle": {"fontSize": size, "color": color, **({"fontWeight": "bold"} if bold else {})}}]}]}}]}; return v
def where(t, c, vals, name): # fixed filter: column in values
    return {"name": name, "field": col(t, c)["field"], "type": "Categorical", "filter": {"Version": 2, "From": [{"Name": "x", "Entity": t, "Type": 0}], "Where": [{"Condition": {"In": {"Expressions": [{"Column": {"Expression": {"SourceRef": {"Source": "x"}}, "Property": c}}], "Values": [[{"Literal": {"Value": v}}] for v in vals]}}}]}}
years = [f"{y}L" for y in range(2015, 2027)]
def cards(xs): return [visual("card", (40 + i * 310, 100, 290, 110), None, {"Values": [mea(m)]}) for i, m in enumerate(xs)]
bar = lambda box, h, cat, m="Active companies": visual("clusteredBarChart", box, h, {"Category": [cat], "Y": [mea(m)]}, (mea(m), "Descending"))
def avg(c): return {"field": {"Aggregation": {"Expression": col("Municipality", c)["field"], "Function": 1}}, "queryRef": f"Average(Municipality.{c})", "nativeQueryRef": c}
# Map without an online service: a scatter chart of longitude and latitude on top of a picture with exactly the same borders (map_background.py)
AREA = {"Antwerp": "#1F5FBF", "Ghent": "#0B7F3A", "Other": "#8A8A8A"}
def bubble_map(box, heading, measure="Active companies"):
    hide = lambda a, b: [{"properties": {"show": lit("false"), "showAxisTitle": lit("false"), "start": lit(f"{a}D"), "end": lit(f"{b}D"), "gridlineShow": lit("false")}}]
    pic = {"image": {"name": lit("'belgium.png'"), "url": {"expr": {"ResourcePackageItem": {"PackageName": "RegisteredResources", "PackageType": 1, "ItemName": "belgium.png"}}}, "scaling": lit("'Fit'")}}
    o = {"categoryAxis": hide(2.45, 6.5), "valueAxis": hide(49.45, 51.56), "plotArea": [{"properties": {"image": pic, "transparency": lit("0D")}}], "legend": [{"properties": {"show": lit("true"), "position": lit("'Top'"), "showTitle": lit("false")}}],
         "bubbles": [{"properties": {"bubbleSize": lit("-26L"), "markerRangeType": lit("'magnitude'")}}], "fillPoint": [{"properties": {"show": lit("true")}}], "markers": [{"properties": {"bubbleSize": lit("-26L"), "transparency": lit("35D"), "borderShow": lit("false")}}],
         "dataPoint": [{"properties": {"fill": {"solid": {"color": lit(f"'{c}'")}}}, "selector": {"data": [{"scopeId": {"Comparison": {"ComparisonKind": 0, "Left": col("Municipality", "PortArea")["field"], "Right": {"Literal": {"Value": f"'{a}'"}}}}}]}} for a, c in AREA.items()]}
    return visual("scatterChart", box, heading, {"Category": [col("Municipality", "Place")], "Series": [col("Municipality", "PortArea")], "X": [avg("Longitude")], "Y": [avg("Latitude")], "Size": [mea(measure)]}, None, None, o)
tbl = lambda box, h, fields, sort=None, filt=None: visual("tableEx", box, h, {"Values": fields}, sort, filt)
NOTE = "KBO open data lists active companies only, so older years leave out companies that have stopped since."
pick = lambda box, h, t, c, mode=None: visual("slicer", box, h, {"Values": [col(t, c)]}, None, None, {"data": [{"properties": {"mode": lit(f"'{mode}'")}}]} if mode else None)
total = lambda t, c, n: {"field": {"Aggregation": {"Expression": col(t, c)["field"], "Function": 0}}, "queryRef": f"Sum({t}.{c})", "nativeQueryRef": c, "displayName": n}
PAGES = [
 ("traffic", "Truck traffic", None, [text((40, 20, 1200, 50), "Where do companies create truck traffic?"), bubble_map((40, 80, 780, 600), "Estimated truck trips per working day, per postcode", "Truck trips per day"),
   pick((850, 80, 170, 130), "Area", "Municipality", "PortArea"), pick((1040, 80, 200, 190), "Type of company", "Traffic", "SectorGroup"),
   pick((850, 275, 390, 100), "What if there are more warehouses?", "Growth", "Extra warehouses", "Single"),
   visual("card", (850, 380, 190, 90), None, {"Values": [mea("Truck trips per day")]}), visual("card", (1050, 380, 190, 90), None, {"Values": [mea("Extra trips per day")]}),
   tbl((850, 480, 390, 170), "Places with the most truck traffic", [col("Municipality", "Place"), {**mea("Truck trips per day"), "displayName": "Trips per day"}, {**mea("Extra trips per day"), "displayName": "Extra"}], (mea("Truck trips per day"), "Descending")),
   text((850, 652, 390, 55), "An estimate, not a count. Shops, restaurants and farms are not included. See the page Traffic check.", "9pt", False, "#555555")]),
 ("check", "Traffic check", None, [text((40, 20, 1200, 50), "Can you trust the estimate?"),
   text((40, 75, 1200, 50), "The estimate is compared with the tonnes that trucks really loaded and unloaded in each province in 2025 (Statbel). Brussels comes out too high, probably because many companies there only have an office.", "11pt", False, "#333333"),
   visual("clusteredBarChart", (40, 140, 620, 550), "Share of Belgium, per province", {"Category": [col("TrafficCheck", "Province")], "Y": [total("TrafficCheck", "Estimate", "Estimate (truck trips)"), total("TrafficCheck", "Measured", "Measured (tonnes)")]}, (total("TrafficCheck", "Measured", "x"), "Descending"), None,
     {"legend": [{"properties": {"show": lit("true"), "position": lit("'Top'")}}], "labels": [{"properties": {"show": lit("true")}}], "dataPoint": [{"properties": {"fill": {"solid": {"color": lit(f"'{c}'")}}}, "selector": {"metadata": f"Sum(TrafficCheck.{n})"}} for n, c in (("Estimate", "#0B7F3A"), ("Measured", "#8A8A8A"))]}),
   tbl((690, 140, 550, 550), "Trucks per company per day, from a survey of 1,529 companies", [{**col("TripRate", c), "displayName": n} for c, n in (("SectorGroup", "Type"), ("SurveyName", "Sector in the survey"), ("TrucksPerDay", "Trucks per day"))], (col("TripRate", "TrucksPerDay"), "Descending"))]),
 ("overview", "Overview", None, [text((40, 20, 1200, 50), "Transport and logistics companies in Belgium"), *cards(["Active companies", "Share near the ports", "Started since 2015", "Stopped"]),
   visual("clusteredColumnChart", (40, 230, 600, 400), "Companies started per year (still active today)", {"Category": [col("Date", "Year")], "Y": [mea("Started since 2015")]}, (col("Date", "Year"), "Ascending"), [where("Date", "Year", years, "y1")]),
   bar((660, 230, 580, 190), "Active companies by type", col("Sector", "Division")), bar((660, 440, 580, 190), "Active companies by port area", col("Municipality", "PortArea")), text((40, 645, 1200, 40), NOTE, "10pt", False, "#555555")]),
 ("map", "Map", None, [text((40, 20, 1200, 50), "Where the logistics companies are"), bubble_map((40, 80, 780, 600), "Active companies per postcode"),
   visual("slicer", (850, 80, 390, 190), "Type of company", {"Values": [col("Sector", "Division")]}), tbl((850, 285, 390, 365), "Largest places", [col("Municipality", "Place"), mea("Active companies")], (mea("Active companies"), "Descending"), [where("Municipality", "Province", [f"'{x}'" for x in ("Antwerp", "Brussels", "East Flanders", "Flemish Brabant", "Hainaut", "Liège", "Limburg", "Luxembourg", "Namur", "Walloon Brabant", "West Flanders")], "p1")]),
   text((850, 655, 390, 50), "Companies without a Belgian address are not on the map. Borders: NGI. Coordinates: GeoNames.", "9pt", False, "#555555")]),
 ("ghent", "Ghent", [where("Municipality", "PortArea", ["'Ghent'"], "g1")], [text((40, 20, 1200, 50), "Ghent and its port"), *cards(["Active companies", "Started since 2015", "Stopped"]),
   bar((40, 230, 590, 260), "Active companies by sector", col("Sector", "Sector")), visual("clusteredColumnChart", (650, 230, 590, 260), "Companies started per year (still active today)", {"Category": [col("Date", "Year")], "Y": [mea("Started since 2015")]}, (col("Date", "Year"), "Ascending")),
   tbl((40, 505, 1200, 185), "Newest companies (legal entities only)", [col("Company", c) for c in ("CompanyName", "JuridicalForm", "StartDate")] + [col("Municipality", "Municipality"), col("Sector", "Sector")], (col("Company", "StartDate"), "Descending"), [where("Company", "IsCurrent", ["true"], "c1")])]),
 ("changes", "Daily changes", None, [text((40, 20, 1200, 50), "What changed, day by day"),
   visual("columnChart", (40, 90, 1200, 280), "Changes per day", {"Category": [col("LoadHistory", "SnapshotDate")], "Y": [{"field": {"Aggregation": {"Expression": col("LoadHistory", c)["field"], "Function": 0}}, "queryRef": f"Sum(LoadHistory.{c})", "nativeQueryRef": c, "displayName": n} for c, n in (("CompaniesNew", "New"), ("CompaniesChanged", "Changed"), ("CompaniesStopped", "Stopped or left logistics"))]}, (col("LoadHistory", "SnapshotDate"), "Ascending"), [where("LoadHistory", "ExtractType", ["'update'"], "u1")]),
   tbl((40, 390, 1200, 300), "Load history", [col("LoadHistory", c) for c in T["LoadHistory"][1]], (col("LoadHistory", "SnapshotDate"), "Descending"))]),
 ("quality", "Data quality", None, [text((40, 20, 1200, 50), "Data quality checks per load"), tbl((40, 90, 1200, 600), None, [col("Quality", c) for c in T["Quality"][1]], (col("Quality", "SnapshotDate"), "Descending"))])]
put(ROOT / f"{NAME}.pbip", {"$schema": f"{BASE}/pbip/pbipProperties/1.0.0/schema.json", "version": "1.0", "artifacts": [{"report": {"path": f"{NAME}.Report"}}], "settings": {"enableAutoRecovery": True}})
put(RP / "definition.pbir", {"$schema": f"{BASE}/item/report/definitionProperties/2.0.0/schema.json", "version": "4.0", "datasetReference": {"byPath": {"path": f"../{NAME}.SemanticModel"}}})
put(RP / "definition/version.json", {"$schema": f"{BASE}/item/report/definition/versionMetadata/1.0.0/schema.json", "version": "2.0.0"})
put(RP / "definition/report.json", {"$schema": f"{BASE}/item/report/definition/report/2.0.0/schema.json", "themeCollection": {}, "resourcePackages": [{"name": "RegisteredResources", "type": "RegisteredResources", "items": [{"name": "belgium.png", "path": "belgium.png", "type": "Image"}]}]})
put(RP / "definition/pages/pages.json", {"$schema": f"{BASE}/item/report/definition/pagesMetadata/1.0.0/schema.json", "pageOrder": [p[0] for p in PAGES], "activePageName": "traffic"})
for pid, name, filt, vis in PAGES:
    put(RP / f"definition/pages/{pid}/page.json", {"$schema": f"{BASE}/item/report/definition/page/2.0.0/schema.json", "name": pid, "displayName": name, "displayOption": "FitToPage", "height": 720, "width": 1280, **({"filterConfig": {"filters": filt}} if filt else {})})
    for i, v in enumerate(vis): v["name"] = f"{pid}{i:02d}"; v["position"]["tabOrder"] = i; put(RP / f"definition/pages/{pid}/visuals/{v['name']}/visual.json", v)
print("written", sum(1 for _ in ROOT.rglob("*.json")), "json,", sum(1 for _ in ROOT.rglob("*.tmdl")), "tmdl")
