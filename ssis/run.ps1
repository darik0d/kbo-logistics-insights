# Loads every zip in data\incoming, oldest first. The SQL Agent job runs the same command every night.
$sw = [Diagnostics.Stopwatch]::StartNew()
& 'C:\Program Files\Microsoft SQL Server\160\DTS\Binn\DTExec.exe' /Project "$PSScriptRoot\packages\KboLogistics.ispac" /Package Master.dtsx /Reporting EW
$code = $LASTEXITCODE
"Exit code $code after $([int]$sw.Elapsed.TotalSeconds) seconds"
exit $code
