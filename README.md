# KBO Logistics Insights

Where do companies create truck traffic in Belgium, and what changes if more warehouses come?
An estimate per postcode, from the public company register (KBO/BCE open data), checked against official freight figures.
A personal project with **SSIS, SQL Server 2022 (T-SQL), SQL Server Agent and Power BI**.

![Map with estimated truck trips per postcode](docs/img/report-traffic.png)

| | |
|---|---|
| Locations in the traffic estimate | 181,577, six types of company |
| Check | correlation of 0.86 with measured freight per province |
| Companies followed day by day | 29,054 (NACE 49 to 52) |
| Full load | 9.4 million rows in about 2 minutes |
| Daily update | about 20 seconds |
| Quality checks | 8 after every load |
| Proof | After 19 daily updates, KBO's own full file gave 0 differences |

```
KBO zip -> SSIS -> stg (text) -> ods (typed copy) -> dw (star schema) -> rpt (views) -> Power BI
```

- **SSIS**: a master package that takes each file in order, parallel CSV loads, and a separate table for rows that can't be read
- **T-SQL**: company history (SCD type 2, `MERGE`), quality checks that stop a bad load
- **Power BI**: star schema model, maps, a what-if slider, DAX measures, row-level security per port area, saved as text files (PBIP)

The data files are not in this repository. Download them for free from the KBO open data page of the FPS Economy.
Names and addresses of sole traders are never stored outside the staging tables.
