# Compiles BuildPackages.cs against the SSIS 2022 object model and generates the packages.
param([string]$Sample='D:\installers\peek',[string]$Out="$PSScriptRoot\packages")
$gac='C:\Windows\Microsoft.NET\assembly'; $refs='ManagedDTS','DTSPipelineWrap','DTSRuntimeWrap','SQLTask','ExecPackageTaskWrap' | ForEach-Object { (Get-ChildItem "$gac\GAC_MSIL\Microsoft.SqlServer.$_","$gac\GAC_64\Microsoft.SqlServer.$_" -Recurse -Filter "*.dll" -ErrorAction SilentlyContinue | Where-Object FullName -match '16\.0\.0\.0' | Select-Object -First 1).FullName }
$csc='C:\Program Files\Microsoft Visual Studio\2022\Community\MSBuild\Current\Bin\Roslyn\csc.exe'; $exe="$env:TEMP\BuildPackages.exe"
& $csc /nologo /platform:x64 /out:$exe ($refs | ForEach-Object { "/r:$_" }) "$PSScriptRoot\BuildPackages.cs"; if ($LASTEXITCODE) { exit 1 }
& $exe $Sample $Out
