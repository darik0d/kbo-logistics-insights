/* Views for Power BI. The report never reads the tables directly, and sole traders stay anonymous. */
USE KboLogistics;
GO
CREATE OR ALTER VIEW rpt.[Date] AS SELECT DateKey, [Date], [Year], [Quarter], [Month], MonthName, YearMonth FROM dw.DimDate WHERE [Date] BETWEEN '2015-01-01' AND '2026-12-31';
GO
CREATE OR ALTER VIEW rpt.Sector AS SELECT SectorKey, NaceCode, SectorNL AS Sector, DivisionEN AS Division FROM dw.DimSector;
GO
CREATE OR ALTER VIEW rpt.Municipality AS SELECT MunicipalityKey, Zipcode, Municipality, CONCAT(Zipcode, ' ', Municipality) AS Place, Province, PortArea, CAST(Latitude AS float) AS Latitude, CAST(Longitude AS float) AS Longitude FROM dw.DimMunicipality;
GO
CREATE OR ALTER VIEW rpt.Company AS SELECT CompanyKey, EnterpriseNumber, CompanyName, JuridicalForm, StartDate, SectorKey, MunicipalityKey, ValidFrom, NULLIF(ValidTo,'9999-12-31') AS ValidTo, IsCurrent FROM dw.DimCompany WHERE IsSoleTrader=0;
GO
CREATE OR ALTER VIEW rpt.[Event] AS SELECT f.DateKey, f.SectorKey, f.MunicipalityKey, t.EventType, c.IsSoleTrader, COUNT(*) AS Companies
FROM dw.FactCompanyEvent f JOIN dw.DimEventType t ON t.EventTypeKey=f.EventTypeKey JOIN dw.DimCompany c ON c.CompanyKey=f.CompanyKey JOIN dw.DimDate d ON d.DateKey=f.DateKey WHERE d.[Date] BETWEEN '2015-01-01' AND '2026-12-31' GROUP BY f.DateKey, f.SectorKey, f.MunicipalityKey, t.EventType, c.IsSoleTrader;
GO
CREATE OR ALTER VIEW rpt.DailyCount AS SELECT DateKey, SectorKey, MunicipalityKey, IsSoleTrader, ActiveCompanies FROM dw.FactDailyCount;
GO
CREATE OR ALTER VIEW rpt.Quality AS SELECT l.SnapshotDate, q.CheckName, q.Severity, q.RowsFailed, q.RowsChecked FROM etl.DataQualityResult q JOIN etl.LoadLog l ON l.LoadId=q.LoadId WHERE l.Status='Done';
GO
CREATE OR ALTER VIEW rpt.LoadHistory AS SELECT ExtractNumber, ExtractType, SnapshotDate, Status, RowsStaged, CompaniesNew, CompaniesChanged, CompaniesStopped, DATEDIFF(second, StartedAt, FinishedAt) AS Seconds FROM etl.LoadLog WHERE Status='Done';
GO
