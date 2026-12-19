/* Load procedures, called by the SSIS packages. */
USE KboLogistics;
GO
CREATE OR ALTER PROCEDURE etl.StartLoad @LoadId int OUTPUT AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @nr int, @type varchar(10), @snap date;
    SELECT @nr = MAX(CASE WHEN Variable='ExtractNumber' THEN TRY_CAST(Value AS int) END), @type = MAX(CASE WHEN Variable='ExtractType' THEN LOWER(Value) END),
           @snap = MAX(CASE WHEN Variable='SnapshotDate' THEN TRY_CONVERT(date, Value, 105) END) FROM stg.Meta;
    IF @nr IS NULL OR @snap IS NULL OR @type NOT IN ('full','update') THROW 50001, 'meta.csv is missing or unreadable.', 1;
    IF EXISTS (SELECT 1 FROM etl.LoadLog WHERE ExtractNumber=@nr AND ExtractType=@type AND Status='Done') THROW 50002, 'This extract was already loaded.', 1;
    DECLARE @last int = (SELECT MAX(ExtractNumber) FROM etl.LoadLog WHERE Status='Done');
    IF @type='update' AND (@last IS NULL OR @nr <> @last + 1) THROW 50003, 'Updates must be loaded in order, without gaps, after a full extract.', 1;
    UPDATE etl.LoadLog SET Status='Failed', Message=COALESCE(Message,'Interrupted') WHERE Status='Running';
    INSERT etl.LoadLog (ExtractNumber, ExtractType, SnapshotDate) VALUES (@nr, @type, @snap);
    SET @LoadId = SCOPE_IDENTITY();
END
GO
-- Copies staging into ods. Full: replace everything. Update: KBO's own rule, first delete every key in *_delete, then insert *_insert.
CREATE OR ALTER PROCEDURE etl.ApplyToOds @LoadId int AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @full bit = (SELECT IIF(ExtractType='full',1,0) FROM etl.LoadLog WHERE LoadId=@LoadId), @rows int = 0;
    -- Staging is nvarchar and ods is char. Cast the staging side: the other way round SQL Server can't use the index.
    BEGIN TRAN;
    IF @full = 1 BEGIN
        TRUNCATE TABLE ods.Enterprise; TRUNCATE TABLE ods.Establishment; TRUNCATE TABLE ods.Address; TRUNCATE TABLE ods.Denomination; TRUNCATE TABLE ods.Activity;
    END ELSE BEGIN
        DELETE t FROM ods.Enterprise t    JOIN stg.DeletedKey d ON d.SourceTable='enterprise'    AND CAST(d.EntityNumber AS char(12))=t.EnterpriseNumber OPTION (RECOMPILE);
        DELETE t FROM ods.Establishment t JOIN stg.DeletedKey d ON d.SourceTable='establishment' AND CAST(d.EntityNumber AS char(13))=t.EstablishmentNumber OPTION (RECOMPILE);
        DELETE t FROM ods.Address t       JOIN stg.DeletedKey d ON d.SourceTable='address'       AND CAST(d.EntityNumber AS varchar(13))=t.EntityNumber OPTION (RECOMPILE);
        DELETE t FROM ods.Denomination t  JOIN stg.DeletedKey d ON d.SourceTable='denomination'  AND CAST(d.EntityNumber AS varchar(13))=t.EntityNumber OPTION (RECOMPILE);
        DELETE t FROM ods.Activity t      JOIN stg.DeletedKey d ON d.SourceTable='activity'      AND CAST(d.EntityNumber AS varchar(13))=t.EntityNumber OPTION (RECOMPILE);
    END
    INSERT ods.Enterprise WITH (TABLOCK) SELECT EnterpriseNumber, COALESCE(NULLIF(TypeOfEnterprise,''),'0'), NULLIF(COALESCE(NULLIF(JuridicalFormCAC,''),JuridicalForm),''), NULLIF(JuridicalSituation,''), TRY_CONVERT(date,StartDate,105) FROM stg.Enterprise;
    SET @rows += @@ROWCOUNT;
    INSERT ods.Establishment WITH (TABLOCK) SELECT EstablishmentNumber, EnterpriseNumber, TRY_CONVERT(date,StartDate,105) FROM stg.Establishment;
    SET @rows += @@ROWCOUNT;
    -- Privacy: names of sole traders (type 1) are their own names, so they never leave staging
    INSERT ods.Denomination WITH (TABLOCK) SELECT d.EntityNumber, COALESCE(NULLIF(d.Language,''),'0'), d.TypeOfDenomination, d.Denomination
        FROM stg.Denomination d JOIN ods.Enterprise e ON e.EnterpriseNumber=CAST(d.EntityNumber AS char(12)) WHERE e.TypeOfEnterprise='2' AND d.Denomination IS NOT NULL OPTION (RECOMPILE);
    SET @rows += @@ROWCOUNT;
    INSERT ods.Address WITH (TABLOCK) SELECT EntityNumber, TypeOfAddress, IIF(NULLIF(CountryNL,'') IS NULL,0,1), NULLIF(Zipcode,''), NULLIF(MunicipalityNL,''), NULLIF(StreetNL,''), NULLIF(HouseNumber,''), NULLIF(Box,'') FROM stg.Address;
    SET @rows += @@ROWCOUNT;
    INSERT ods.Activity WITH (TABLOCK) SELECT DISTINCT EntityNumber, ActivityGroup, NaceCode, Classification FROM stg.Activity;
    SET @rows += @@ROWCOUNT;
    MERGE ods.Code AS t USING (SELECT Category, Code, Language, MAX(Description) AS Description FROM stg.Code GROUP BY Category, Code, Language) AS s
        ON t.Category=s.Category AND t.Code=s.Code AND t.Language=s.Language
    WHEN MATCHED AND t.Description<>s.Description THEN UPDATE SET Description=s.Description
    WHEN NOT MATCHED THEN INSERT VALUES (s.Category, s.Code, s.Language, s.Description);
    UPDATE etl.LoadLog SET RowsStaged=@rows WHERE LoadId=@LoadId;
    COMMIT;
END
GO
-- One row per logistics company as KBO shows it now: main VAT activity in NACE 49 to 52
CREATE OR ALTER VIEW etl.vCompanyNow AS
SELECT e.EnterpriseNumber, IIF(e.TypeOfEnterprise='1',1,0) AS IsSoleTrader, e.StartDate, a.NaceCode,
       COALESCE(jf.Description, N'Eenmanszaak') AS JuridicalForm,
       CASE WHEN e.TypeOfEnterprise='1' THEN N'Sole trader' ELSE COALESCE(n.Denomination, N'(no name)') END AS CompanyName,
       CASE WHEN ad.IsForeign=1 OR ad.Zipcode IS NULL THEN '0000' ELSE ad.Zipcode END AS Zipcode, ad.Municipality,
       CASE WHEN e.TypeOfEnterprise='1' THEN N'' ELSE CONCAT(ad.Street, N' ', ad.HouseNumber, IIF(ad.Box IS NULL, N'', N' bus ' + ad.Box)) END AS AddressLine
FROM ods.Enterprise e
CROSS APPLY (SELECT TOP 1 x.NaceCode FROM ods.Activity x WHERE x.EntityNumber=e.EnterpriseNumber AND x.Classification='MAIN' ORDER BY x.ActivityGroup, x.NaceCode) a
OUTER APPLY (SELECT TOP 1 d.Denomination FROM ods.Denomination d WHERE d.EntityNumber=e.EnterpriseNumber ORDER BY d.TypeOfDenomination, CASE d.Language WHEN '2' THEN 1 WHEN '1' THEN 2 ELSE 3 END) n
OUTER APPLY (SELECT TOP 1 * FROM (
        SELECT x.*, 1 AS p, e.EnterpriseNumber AS nr FROM ods.Address x WHERE x.EntityNumber=e.EnterpriseNumber AND x.TypeOfAddress='REGO'
        UNION ALL -- sole traders have no registered address in the open data: use their oldest establishment
        SELECT x.*, 2, s.EstablishmentNumber FROM ods.Establishment s JOIN ods.Address x ON x.EntityNumber=s.EstablishmentNumber WHERE s.EnterpriseNumber=e.EnterpriseNumber) q ORDER BY p, nr) ad
LEFT JOIN ods.Code jf ON jf.Category='JuridicalForm' AND jf.Code=e.JuridicalForm AND jf.Language='NL';
GO
CREATE OR ALTER PROCEDURE etl.LoadDimensions @LoadId int AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @snap date, @first bit, @new int, @chg int, @stop int;
    SELECT @snap = SnapshotDate FROM etl.LoadLog WHERE LoadId=@LoadId;
    SET @first = IIF(EXISTS (SELECT 1 FROM dw.DimCompany), 0, 1);
    BEGIN TRAN;
    INSERT dw.DimSector (NaceCode, SectorNL, DivisionCode, DivisionNL, DivisionEN)
    SELECT c.Code, c.Description, LEFT(c.Code,2), d.Description, CASE LEFT(c.Code,2) WHEN '49' THEN 'Land transport and pipelines' WHEN '50' THEN 'Water transport' WHEN '51' THEN 'Air transport' ELSE 'Warehousing and support' END
    FROM ods.Code c JOIN ods.Code d ON d.Category='Nace2025' AND d.Language='NL' AND d.Code=LEFT(c.Code,2)
    WHERE c.Category='Nace2025' AND c.Language='NL' AND LEN(c.Code)=5 AND LEFT(c.Code,2) IN ('49','50','51','52') AND NOT EXISTS (SELECT 1 FROM dw.DimSector s WHERE s.NaceCode=c.Code);

    SELECT v.*, HASHBYTES('SHA2_256', CONCAT_WS('|', v.NaceCode, v.Zipcode, v.AddressLine, v.JuridicalForm)) AS RowHash INTO #now
    FROM etl.vCompanyNow v WHERE v.NaceCode IN (SELECT NaceCode FROM dw.DimSector);
    CREATE UNIQUE CLUSTERED INDEX CX ON #now (EnterpriseNumber);

    INSERT dw.DimMunicipality (Zipcode, Municipality, Province, PortArea)
    SELECT z.Zipcode, z.Municipality,
        CASE WHEN z.n=2070 THEN 'East Flanders' /* Zwijndrecht changed province in 2025 */ WHEN z.n BETWEEN 1000 AND 1299 THEN 'Brussels' WHEN z.n BETWEEN 1300 AND 1499 THEN 'Walloon Brabant' WHEN z.n BETWEEN 1500 AND 1999 OR z.n BETWEEN 3000 AND 3499 THEN 'Flemish Brabant'
             WHEN z.n BETWEEN 2000 AND 2999 THEN 'Antwerp' WHEN z.n BETWEEN 3500 AND 3999 THEN 'Limburg' WHEN z.n BETWEEN 4000 AND 4999 THEN 'Liège' WHEN z.n BETWEEN 5000 AND 5999 THEN 'Namur'
             WHEN z.n BETWEEN 6000 AND 6599 OR z.n BETWEEN 7000 AND 7999 THEN 'Hainaut' WHEN z.n BETWEEN 6600 AND 6999 THEN 'Luxembourg' WHEN z.n BETWEEN 8000 AND 8999 THEN 'West Flanders' WHEN z.n BETWEEN 9000 AND 9999 THEN 'East Flanders' ELSE 'Unknown' END,
        CASE WHEN z.n BETWEEN 2000 AND 2070 OR z.n IN (2100,2140,2150,2170,2180,2600,2610,2660,9120,9130,9150) THEN 'Antwerp'
             WHEN z.n IN (9000,9030,9031,9032,9040,9041,9042,9050,9051,9052,9060,9940) THEN 'Ghent' ELSE 'Other' END
    FROM (SELECT Zipcode, TRY_CAST(Zipcode AS int) AS n, COALESCE(MAX(m), N'Unknown') AS Municipality FROM
            (SELECT Zipcode, FIRST_VALUE(Municipality) OVER (PARTITION BY Zipcode ORDER BY c DESC, Municipality) AS m FROM (SELECT Zipcode, Municipality, COUNT(*) AS c FROM #now GROUP BY Zipcode, Municipality) g) f GROUP BY Zipcode) z
    WHERE NOT EXISTS (SELECT 1 FROM dw.DimMunicipality d WHERE d.Zipcode=z.Zipcode);
    UPDATE dw.DimMunicipality SET Municipality=N'Unknown or abroad' WHERE Zipcode='0000';
    UPDATE m SET Latitude=p.Latitude, Longitude=p.Longitude FROM dw.DimMunicipality m JOIN dw.PostcodeLocation p ON p.Zipcode=m.Zipcode WHERE m.Latitude IS NULL;

    -- SCD type 2: MERGE closes the old version and adds new companies; the changed ones get their new version right after
    CREATE TABLE #act (Act nvarchar(10), EnterpriseNumber char(12), OldSector int, OldMuni int);
    MERGE dw.DimCompany AS t
    USING (SELECT n.*, s.SectorKey, m.MunicipalityKey FROM #now n JOIN dw.DimSector s ON s.NaceCode=n.NaceCode JOIN dw.DimMunicipality m ON m.Zipcode=n.Zipcode) AS s
        ON t.EnterpriseNumber=s.EnterpriseNumber AND t.IsCurrent=1
    WHEN MATCHED AND t.RowHash<>s.RowHash THEN UPDATE SET IsCurrent=0, ValidTo=DATEADD(day,-1,@snap)
    WHEN NOT MATCHED BY TARGET THEN INSERT (EnterpriseNumber, CompanyName, IsSoleTrader, JuridicalForm, StartDate, SectorKey, MunicipalityKey, AddressLine, RowHash, ValidFrom, ValidTo, IsCurrent)
        VALUES (s.EnterpriseNumber, s.CompanyName, s.IsSoleTrader, s.JuridicalForm, s.StartDate, s.SectorKey, s.MunicipalityKey, s.AddressLine, s.RowHash, @snap, '9999-12-31', 1)
    WHEN NOT MATCHED BY SOURCE AND t.IsCurrent=1 THEN UPDATE SET IsCurrent=0, ValidTo=DATEADD(day,-1,@snap)
    OUTPUT CASE WHEN $action='INSERT' THEN 'New' WHEN s.EnterpriseNumber IS NULL THEN 'Gone' ELSE 'Changed' END, COALESCE(inserted.EnterpriseNumber, deleted.EnterpriseNumber), deleted.SectorKey, deleted.MunicipalityKey INTO #act;

    INSERT dw.DimCompany (EnterpriseNumber, CompanyName, IsSoleTrader, JuridicalForm, StartDate, SectorKey, MunicipalityKey, AddressLine, RowHash, ValidFrom, ValidTo, IsCurrent)
    SELECT n.EnterpriseNumber, n.CompanyName, n.IsSoleTrader, n.JuridicalForm, n.StartDate, s.SectorKey, m.MunicipalityKey, n.AddressLine, n.RowHash, @snap, '9999-12-31', 1
    FROM #act a JOIN #now n ON n.EnterpriseNumber=a.EnterpriseNumber JOIN dw.DimSector s ON s.NaceCode=n.NaceCode JOIN dw.DimMunicipality m ON m.Zipcode=n.Zipcode WHERE a.Act='Changed';
    -- Names are type 1: a new spelling is a correction, not history
    UPDATE t SET CompanyName=n.CompanyName, StartDate=n.StartDate FROM dw.DimCompany t JOIN #now n ON n.EnterpriseNumber=t.EnterpriseNumber WHERE t.IsCurrent=1 AND (t.CompanyName<>n.CompanyName OR ISNULL(t.StartDate,'1900-01-01')<>ISNULL(n.StartDate,'1900-01-01'));

    DECLARE @snapKey int = YEAR(@snap)*10000+MONTH(@snap)*100+DAY(@snap);
    INSERT dw.FactCompanyEvent (DateKey, CompanyKey, SectorKey, MunicipalityKey, EventTypeKey, LoadId)
    SELECT d.DateKey, c.CompanyKey, c.SectorKey, c.MunicipalityKey, 1, @LoadId FROM #act a JOIN dw.DimCompany c ON c.EnterpriseNumber=a.EnterpriseNumber AND c.IsCurrent=1 JOIN dw.DimDate d ON d.[Date]=c.StartDate
        WHERE a.Act='New' AND (@first=1 OR c.StartDate >= DATEADD(day,-60,@snap)) AND NOT EXISTS (SELECT 1 FROM dw.DimCompany o WHERE o.EnterpriseNumber=a.EnterpriseNumber AND o.CompanyKey<>c.CompanyKey)
    UNION ALL -- gone from KBO = stopped; still in KBO with another main activity = left logistics
    SELECT @snapKey, c.CompanyKey, c.SectorKey, c.MunicipalityKey, IIF(e.EnterpriseNumber IS NULL,2,5), @LoadId FROM #act a
        CROSS APPLY (SELECT TOP 1 * FROM dw.DimCompany x WHERE x.EnterpriseNumber=a.EnterpriseNumber ORDER BY x.CompanyKey DESC) c LEFT JOIN ods.Enterprise e ON e.EnterpriseNumber=a.EnterpriseNumber WHERE a.Act='Gone'
    UNION ALL
    SELECT @snapKey, c.CompanyKey, c.SectorKey, c.MunicipalityKey, v.t, @LoadId FROM #act a JOIN dw.DimCompany c ON c.EnterpriseNumber=a.EnterpriseNumber AND c.IsCurrent=1
        CROSS APPLY (VALUES (3, IIF(a.OldMuni<>c.MunicipalityKey,1,0)), (4, IIF(a.OldSector<>c.SectorKey,1,0))) v(t,yes) WHERE a.Act='Changed' AND v.yes=1;

    DELETE dw.FactDailyCount WHERE DateKey=@snapKey;
    INSERT dw.FactDailyCount SELECT @snapKey, SectorKey, MunicipalityKey, IsSoleTrader, COUNT(*) FROM dw.DimCompany WHERE IsCurrent=1 GROUP BY SectorKey, MunicipalityKey, IsSoleTrader;
    SELECT @new=SUM(IIF(Act='New',1,0)), @chg=SUM(IIF(Act='Changed',1,0)), @stop=SUM(IIF(Act='Gone',1,0)) FROM #act;
    UPDATE etl.LoadLog SET CompaniesNew=ISNULL(@new,0), CompaniesChanged=ISNULL(@chg,0), CompaniesStopped=ISNULL(@stop,0) WHERE LoadId=@LoadId;
    COMMIT;
    IF OBJECT_ID('etl.BuildTraffic') IS NOT NULL EXEC etl.BuildTraffic;
END
GO
CREATE OR ALTER PROCEDURE etl.RunQualityChecks @LoadId int AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @n int = (SELECT COUNT(*) FROM dw.DimCompany WHERE IsCurrent=1), @snap date = (SELECT SnapshotDate FROM etl.LoadLog WHERE LoadId=@LoadId);
    DELETE etl.DataQualityResult WHERE LoadId=@LoadId;
    INSERT etl.DataQualityResult (LoadId, CheckName, Severity, RowsFailed, RowsChecked)
    SELECT @LoadId, v.n, v.s, v.f, @n FROM (VALUES
        ('Company without a Belgian address','Warning',(SELECT COUNT(*) FROM dw.DimCompany c JOIN dw.DimMunicipality m ON m.MunicipalityKey=c.MunicipalityKey WHERE c.IsCurrent=1 AND m.Zipcode='0000')),
        ('Company without a name','Warning',(SELECT COUNT(*) FROM dw.DimCompany WHERE IsCurrent=1 AND CompanyName=N'(no name)')),
        ('Company without a start date','Warning',(SELECT COUNT(*) FROM dw.DimCompany WHERE IsCurrent=1 AND StartDate IS NULL)),
        ('Start date in the future','Warning',(SELECT COUNT(*) FROM dw.DimCompany WHERE IsCurrent=1 AND StartDate>@snap)),
        ('Invalid enterprise number (modulo 97)','Error',(SELECT COUNT(*) FROM dw.DimCompany CROSS APPLY (SELECT REPLACE(EnterpriseNumber,'.','') AS d) x WHERE IsCurrent=1 AND 97-CAST(LEFT(x.d,8) AS int)%97<>CAST(RIGHT(x.d,2) AS int))),
        ('More than one current version','Error',(SELECT COUNT(*) FROM (SELECT EnterpriseNumber FROM dw.DimCompany WHERE IsCurrent=1 GROUP BY EnterpriseNumber HAVING COUNT(*)>1) q)),
        ('Overlapping history','Error',(SELECT COUNT(*) FROM (SELECT ValidTo, LEAD(ValidFrom) OVER (PARTITION BY EnterpriseNumber ORDER BY ValidFrom, CompanyKey) AS nx FROM dw.DimCompany) q WHERE nx<=ValidTo)),
        ('Sole trader with a name or address','Error',(SELECT COUNT(*) FROM dw.DimCompany WHERE IsSoleTrader=1 AND (CompanyName<>N'Sole trader' OR AddressLine<>N'')))
    ) v(n,s,f);
    IF EXISTS (SELECT 1 FROM etl.DataQualityResult WHERE LoadId=@LoadId AND Severity='Error' AND RowsFailed>0) THROW 50010, 'A data quality check failed. See etl.DataQualityResult.', 1;
END
GO
CREATE OR ALTER PROCEDURE etl.FinishLoad @LoadId int AS UPDATE etl.LoadLog SET Status='Done', FinishedAt=sysdatetime() WHERE LoadId=@LoadId;
GO
CREATE OR ALTER PROCEDURE etl.ClearStaging AS
BEGIN
    TRUNCATE TABLE stg.Meta; TRUNCATE TABLE stg.Code; TRUNCATE TABLE stg.Enterprise; TRUNCATE TABLE stg.Establishment; TRUNCATE TABLE stg.Address; TRUNCATE TABLE stg.Denomination; TRUNCATE TABLE stg.Activity; TRUNCATE TABLE stg.DeletedKey;
END
GO
