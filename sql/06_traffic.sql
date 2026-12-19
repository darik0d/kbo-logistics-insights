/* Estimate of truck trips per postcode, from business locations of all sectors. Safe to run again.
   Trips per company: Iding, Brummelman, Bovenkerk & Tavasszy (TNO Inro, 2002), a survey of 1,529 companies in Dutch business parks, quoted in
   M. van den Berg, De mobiliteitsgenererende werking van bedrijfslocaties, KU Leuven, 2009, tables 44 (in), 45 (out) and 46 (share of vans).
   Companies with staff: Statbel, VAT-registered enterprises by employee class, 2025. Truck trips and tonnes: Statbel, road freight, 2025. */
USE KboLogistics;
GO
DROP TABLE IF EXISTS dw.FactTraffic, dw.NaceToTripRate, dw.TripRate, dw.RoadFreight;
CREATE TABLE dw.TripRate (SurveySector int NOT NULL PRIMARY KEY, SurveyName nvarchar(60) NOT NULL, SectorGroup nvarchar(40) NOT NULL,
    VehiclesIn decimal(5,1) NOT NULL, VanShareIn decimal(3,2) NOT NULL, VehiclesOut decimal(5,1) NOT NULL, VanShareOut decimal(3,2) NOT NULL, CompaniesWith5Staff int NOT NULL,
    TrucksPerDay AS CAST(VehiclesIn*(1-VanShareIn)+VehiclesOut*(1-VanShareOut) AS decimal(6,2)) PERSISTED);
INSERT dw.TripRate VALUES
(15,N'Food and drinks',N'Industry',10.3,.17,9.2,.33,2152),(17,N'Textile',N'Industry',4.7,.34,5.0,.37,238),(18,N'Clothing',N'Industry',4.1,.52,2.3,.72,62),(19,N'Leather',N'Industry',4.1,.33,3.5,.41,11),
(20,N'Wood',N'Industry',4.0,.36,4.3,.40,262),(21,N'Paper',N'Industry',7.8,.16,10.7,.08,114),(22,N'Printing',N'Industry',7.9,.33,7.9,.48,257),(23,N'Oil and coal products',N'Industry',5.3,.29,10.3,.07,8),
(24,N'Chemicals and medicines',N'Industry',9.7,.30,9.7,.14,404),(25,N'Rubber and plastic',N'Industry',4.9,.36,5.8,.21,347),(26,N'Glass, concrete and ceramics',N'Industry',13.3,.22,21.4,.13,429),(27,N'Basic metal',N'Industry',5.1,.34,4.8,.29,93),
(28,N'Metal products',N'Industry',7.0,.46,4.7,.49,1395),(29,N'Machines and repair',N'Industry',10.6,.37,8.2,.34,923),(31,N'Electrical equipment',N'Industry',5.7,.60,3.3,.48,151),(32,N'Electronics',N'Industry',21.0,.41,10.4,.49,115),
(34,N'Cars and trailers',N'Industry',8.7,.38,5.7,.36,144),(35,N'Other vehicles',N'Industry',8.1,.36,2.3,.57,39),(36,N'Furniture and other goods',N'Industry',4.5,.46,3.5,.50,531),(37,N'Waste and recycling',N'Industry',16.7,.04,2.3,.29,361),
(45,N'Construction',N'Construction',8.2,.48,8.4,.69,7766),(51,N'Wholesale',N'Wholesale',12.2,.20,13.2,.34,6597),(60,N'Road freight',N'Road freight',31.9,.10,24.4,.14,2357),
(63,N'Warehouses and cargo handling',N'Warehouses',30.8,.20,31.3,.21,820),(64,N'Post and couriers',N'Post and couriers',9.2,.52,7.8,.59,326);
-- NACE 2025 to the sectors of the survey; the longest match wins, NULL = no goods. Shops, restaurants, farms and offices are not in the survey.
CREATE TABLE dw.NaceToTripRate (NacePrefix varchar(5) NOT NULL PRIMARY KEY, SurveySector int NULL REFERENCES dw.TripRate);
INSERT dw.NaceToTripRate VALUES ('10',15),('11',15),('12',15),('13',17),('14',18),('15',19),('16',20),('17',21),('18',22),('19',23),('20',24),('21',24),('22',25),('23',26),('24',27),('25',28),('26',32),('27',31),('28',29),('29',34),('30',35),('31',36),('32',36),('33',29),
('38',37),('41',45),('42',45),('43',45),('46',51),('461',NULL),('494',60),('521',63),('5224',63),('5225',63),('5226',63),('5231',63),('53',64);
CREATE TABLE dw.FactTraffic (MunicipalityKey int NOT NULL, SectorGroup nvarchar(40) NOT NULL, Locations int NOT NULL, TruckTrips float NOT NULL, PRIMARY KEY (MunicipalityKey, SectorGroup));
-- What really happened on the road in 2025, in 1,000 tonnes by trucks registered in Belgium
CREATE TABLE dw.RoadFreight (Province nvarchar(30) NOT NULL PRIMARY KEY, Loaded float NOT NULL, Unloaded float NOT NULL);
INSERT dw.RoadFreight VALUES (N'Antwerp',46713.85,40952.98),(N'Flemish Brabant',15001.34,15373.13),(N'Limburg',26795.24,25241.36),(N'East Flanders',34055.37,35336.29),(N'West Flanders',37338.03,41172.08),(N'Walloon Brabant',4101.96,5297.50),
(N'Hainaut',24446.90,22391.96),(N'Liège',18801.80,18051.92),(N'Luxembourg',5894.31,4908.97),(N'Namur',9363.53,8342.67),(N'Brussels',6832.31,6534.20);
GO
CREATE OR ALTER PROCEDURE etl.BuildTraffic AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    -- Truck arrivals and departures in Belgium per working day: trips loaded plus trips unloaded in Belgium in 2025 (Statbel table IVc), 250 working days
    DECLARE @belgium float = (18620020.62 + 18912044.58) / 250;
    SELECT EnterpriseNumber, NaceCode INTO #main FROM (SELECT EntityNumber AS EnterpriseNumber, NaceCode, ROW_NUMBER() OVER (PARTITION BY EntityNumber ORDER BY ActivityGroup, NaceCode) AS r FROM ods.Activity WHERE Classification='MAIN') q WHERE r=1;
    -- Legal entities only: nearly every company with 5 or more employees is one
    SELECT m.EnterpriseNumber, n.SurveySector INTO #c FROM #main m JOIN ods.Enterprise e ON e.EnterpriseNumber=m.EnterpriseNumber AND e.TypeOfEnterprise='2'
    CROSS APPLY (SELECT TOP 1 p.SurveySector FROM dw.NaceToTripRate p WHERE m.NaceCode LIKE p.NacePrefix+'%' ORDER BY LEN(p.NacePrefix) DESC) n WHERE n.SurveySector IS NOT NULL;
    CREATE UNIQUE CLUSTERED INDEX CX ON #c (EnterpriseNumber);
    SELECT a.Zipcode, c.SurveySector, COUNT(*) AS Locations INTO #l FROM #c c JOIN ods.Establishment s ON s.EnterpriseNumber=c.EnterpriseNumber JOIN ods.Address a ON a.EntityNumber=s.EstablishmentNumber WHERE a.Zipcode IS NOT NULL GROUP BY a.Zipcode, c.SurveySector;
    -- KBO does not say how big a company is, so each location counts for the share of companies in its sector that have 5 or more employees. Two trips per truck: in and out.
    SELECT l.Zipcode, r.SectorGroup, l.Locations, 2.0*r.TrucksPerDay*l.Locations*IIF(r.CompaniesWith5Staff>k.n, 1.0, 1.0*r.CompaniesWith5Staff/k.n) AS Raw INTO #t
    FROM #l l JOIN dw.TripRate r ON r.SurveySector=l.SurveySector JOIN (SELECT SurveySector, COUNT(*) AS n FROM #c GROUP BY SurveySector) k ON k.SurveySector=l.SurveySector;
    BEGIN TRAN;
    DELETE dw.FactTraffic;
    -- Scaled, so that Belgium as a whole equals the Statbel total. The estimate only decides how the trips are spread.
    INSERT dw.FactTraffic SELECT m.MunicipalityKey, t.SectorGroup, SUM(t.Locations), SUM(t.Raw)*@belgium/(SELECT SUM(x.Raw) FROM #t x JOIN dw.DimMunicipality y ON y.Zipcode=x.Zipcode)
    FROM #t t JOIN dw.DimMunicipality m ON m.Zipcode=t.Zipcode GROUP BY m.MunicipalityKey, t.SectorGroup;
    COMMIT;
    -- Postcodes without any logistics company are not in DimMunicipality: 0.7% of the locations
END
GO
CREATE OR ALTER VIEW rpt.Traffic AS SELECT MunicipalityKey, SectorGroup, Locations, TruckTrips FROM dw.FactTraffic;
GO
CREATE OR ALTER VIEW rpt.TripRate AS SELECT SurveyName, SectorGroup, CAST(VehiclesIn AS float) AS VehiclesIn, CAST(VehiclesOut AS float) AS VehiclesOut, CAST(TrucksPerDay AS float) AS TrucksPerDay FROM dw.TripRate;
GO
CREATE OR ALTER VIEW rpt.TrafficCheck AS
SELECT f.Province, SUM(e.Trips)/SUM(SUM(e.Trips)) OVER () AS Estimate, MAX(f.Loaded+f.Unloaded)/SUM(MAX(f.Loaded+f.Unloaded)) OVER () AS Measured
FROM dw.RoadFreight f JOIN (SELECT m.Province, SUM(t.TruckTrips) AS Trips FROM dw.FactTraffic t JOIN dw.DimMunicipality m ON m.MunicipalityKey=t.MunicipalityKey GROUP BY m.Province) e ON e.Province=f.Province GROUP BY f.Province;
GO
EXEC etl.BuildTraffic;
GO
