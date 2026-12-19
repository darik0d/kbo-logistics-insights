/* SQL Server Agent job: every night at 04:00 (the KBO files for the day are ready by then). Nothing in data\incoming = nothing to do. */
USE msdb;
GO
IF EXISTS (SELECT 1 FROM dbo.sysjobs WHERE name=N'KBO nightly load') EXEC dbo.sp_delete_job @job_name=N'KBO nightly load';
EXEC dbo.sp_add_job @job_name=N'KBO nightly load', @description=N'Runs Master.dtsx: loads every KBO zip in data\incoming and moves it to data\archive.';
EXEC dbo.sp_add_jobstep @job_name=N'KBO nightly load', @step_name=N'Run Master.dtsx', @subsystem=N'CmdExec', @retry_attempts=1, @retry_interval=10, @flags=32,
    @command=N'"C:\Program Files\Microsoft SQL Server\160\DTS\Binn\DTExec.exe" /Project "D:\application-projects\kbo-logistics-insights\ssis\packages\KboLogistics.ispac" /Package Master.dtsx /Reporting EW';
EXEC dbo.sp_add_jobschedule @job_name=N'KBO nightly load', @name=N'Every night at 04:00', @freq_type=4, @freq_interval=1, @active_start_time=040000;
EXEC dbo.sp_add_jobserver @job_name=N'KBO nightly load';
GO
