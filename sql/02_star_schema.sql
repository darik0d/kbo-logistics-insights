/* Star schema: company history (slowly changing dimension type 2), sector, municipality, date, events and daily counts. */
USE KboLogistics;
GO
DROP VIEW IF EXISTS rpt.[Event], rpt.[DailyCount], rpt.Company, rpt.Sector, rpt.Municipality, rpt.[Date], rpt.Quality, rpt.LoadHistory;
DROP TABLE IF EXISTS dw.FactCompanyEvent, dw.FactDailyCount, dw.DimCompany, dw.DimSector, dw.DimMunicipality, dw.DimDate, dw.DimEventType;
GO
CREATE TABLE dw.DimDate (DateKey int NOT NULL PRIMARY KEY, [Date] date NOT NULL UNIQUE, [Year] smallint NOT NULL, [Quarter] tinyint NOT NULL, [Month] tinyint NOT NULL, MonthName varchar(10) NOT NULL, YearMonth char(7) NOT NULL);
WITH n AS (SELECT TOP (DATEDIFF(day,'1900-01-01','2031-01-01')) ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) - 1 AS i FROM sys.all_columns a CROSS JOIN sys.all_columns b),
     d AS (SELECT DATEADD(day, i, CAST('1900-01-01' AS date)) AS dt FROM n)
INSERT dw.DimDate SELECT YEAR(dt)*10000+MONTH(dt)*100+DAY(dt), dt, YEAR(dt), DATEPART(quarter,dt), MONTH(dt), DATENAME(month,dt), CONVERT(char(7),dt,126) FROM d;

CREATE TABLE dw.DimSector (SectorKey int IDENTITY PRIMARY KEY, NaceCode varchar(5) NOT NULL UNIQUE, SectorNL nvarchar(500) NOT NULL, DivisionCode char(2) NOT NULL, DivisionNL nvarchar(500) NOT NULL, DivisionEN varchar(60) NOT NULL);
CREATE TABLE dw.DimMunicipality (MunicipalityKey int IDENTITY PRIMARY KEY, Zipcode varchar(10) NOT NULL UNIQUE, Municipality nvarchar(200) NOT NULL, Province varchar(30) NOT NULL, PortArea varchar(20) NOT NULL, Latitude decimal(9,6) NULL, Longitude decimal(9,6) NULL);
CREATE TABLE dw.DimEventType (EventTypeKey tinyint PRIMARY KEY, EventType varchar(30) NOT NULL);
INSERT dw.DimEventType VALUES (1,'Started'),(2,'Stopped'),(3,'Moved'),(4,'Changed sector'),(5,'Left logistics');

CREATE TABLE dw.DimCompany (
    CompanyKey int IDENTITY PRIMARY KEY, EnterpriseNumber char(12) NOT NULL, CompanyName nvarchar(400) NOT NULL, IsSoleTrader bit NOT NULL,
    JuridicalForm nvarchar(500) NOT NULL, StartDate date NULL, SectorKey int NOT NULL REFERENCES dw.DimSector, MunicipalityKey int NOT NULL REFERENCES dw.DimMunicipality,
    AddressLine nvarchar(260) NOT NULL, RowHash binary(32) NOT NULL, ValidFrom date NOT NULL, ValidTo date NOT NULL, IsCurrent bit NOT NULL);
CREATE UNIQUE INDEX UX_DimCompany_Current ON dw.DimCompany (EnterpriseNumber) WHERE IsCurrent = 1; -- never two current versions
CREATE INDEX IX_DimCompany_Number ON dw.DimCompany (EnterpriseNumber, ValidFrom);

CREATE TABLE dw.FactCompanyEvent (DateKey int NOT NULL REFERENCES dw.DimDate, CompanyKey int NOT NULL REFERENCES dw.DimCompany, SectorKey int NOT NULL REFERENCES dw.DimSector,
    MunicipalityKey int NOT NULL REFERENCES dw.DimMunicipality, EventTypeKey tinyint NOT NULL REFERENCES dw.DimEventType, LoadId int NOT NULL REFERENCES etl.LoadLog,
    CONSTRAINT PK_FactCompanyEvent PRIMARY KEY (CompanyKey, EventTypeKey, DateKey));
CREATE INDEX IX_FactCompanyEvent_Date ON dw.FactCompanyEvent (DateKey, EventTypeKey) INCLUDE (SectorKey, MunicipalityKey);
CREATE TABLE dw.FactDailyCount (DateKey int NOT NULL REFERENCES dw.DimDate, SectorKey int NOT NULL REFERENCES dw.DimSector, MunicipalityKey int NOT NULL REFERENCES dw.DimMunicipality,
    IsSoleTrader bit NOT NULL, ActiveCompanies int NOT NULL, PRIMARY KEY (DateKey, SectorKey, MunicipalityKey, IsSoleTrader));
GO
