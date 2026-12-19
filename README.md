# KBO Logistics Insights

Follows every transport and logistics company in Belgium day by day, with the public company register (KBO/BCE open data).
A personal project with **SSIS, SQL Server 2022 (T-SQL), SQL Server Agent and Power BI**.

![Overview page of the report](docs/img/report-overview.png)
![Map of logistics companies per postcode](docs/img/report-map.png)

| | |
|---|---|
| Companies followed | 29,054 (NACE 49 to 52) |
| Full load | 9.4 million rows in about 2 minutes |
| Daily update | about 10 seconds |
| Quality checks | 8 after every load |
| Proof | After 19 daily updates, KBO's own full file gave 0 differences |

```
KBO zip -> SSIS -> stg (text) -> ods (typed copy) -> dw (star schema) -> rpt (views) -> Power BI
```

- **SSIS**: a master package that takes each file in order, parallel CSV loads, and a separate table for rows that can't be read
- **T-SQL**: company history (SCD type 2, `MERGE`), quality checks that stop a bad load
- **Power BI**: star schema model, a map per postcode, DAX measures, row-level security per port area, saved as text files (PBIP)

The data files are not in this repository. Download them for free from the KBO open data page of the FPS Economy.
Names and addresses of sole traders are never stored outside the staging tables.
