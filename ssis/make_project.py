"""Turns KboLogistics.ispac into a Visual Studio project (.dtproj), so the packages open in the SSIS designer. Run after build.ps1."""
import pathlib, zipfile, base64, re
P = pathlib.Path(__file__).resolve().parent / "packages"
z = zipfile.ZipFile(P / "KboLogistics.ispac")
txt = lambda n: z.read(n).decode("utf-8-sig")
manifest = re.sub(r"<\?xml.*?\?>\s*", "", txt("@Project.manifest"))
(P / "Project.params").write_text(txt("Project.params"), "utf8")
(P / "KboLogistics.database").write_text('<Database xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xmlns="http://schemas.microsoft.com/analysisservices/2003/engine"><ID>KboLogistics</ID><Name>KboLogistics</Name><CreatedTimestamp>0001-01-01T00:00:00Z</CreatedTimestamp><LastSchemaUpdate>0001-01-01T00:00:00Z</LastSchemaUpdate><LastProcessed>0001-01-01T00:00:00Z</LastProcessed><State>Unprocessed</State><LastUpdate>0001-01-01T00:00:00Z</LastUpdate><DataSourceImpersonationInfo><ImpersonationMode>Default</ImpersonationMode></DataSourceImpersonationInfo></Database>', "utf8")
(P / "KboLogistics.dtproj").write_text(f"""<?xml version="1.0" encoding="utf-8"?>
<Project xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xmlns:xsd="http://www.w3.org/2001/XMLSchema">
  <DeploymentModel>Project</DeploymentModel>
  <ProductVersion>16.0.5270.0</ProductVersion>
  <SchemaVersion>9.0.1.0</SchemaVersion>
  <State>$base64$PFNvdXJjZUNvbnRyb2xJbmZvIHhtbG5zOnhzZD0iaHR0cDovL3d3dy53My5vcmcvMjAwMS9YTUxTY2hlbWEiIHhtbG5zOnhzaT0iaHR0cDovL3d3dy53My5vcmcvMjAwMS9YTUxTY2hlbWEtaW5zdGFuY2UiIHhtbG5zOmRkbDI9Imh0dHA6Ly9zY2hlbWFzLm1pY3Jvc29mdC5jb20vYW5hbHlzaXNzZXJ2aWNlcy8yMDAzL2VuZ2luZS8yIiB4bWxuczpkZGwyXzI9Imh0dHA6Ly9zY2hlbWFzLm1pY3Jvc29mdC5jb20vYW5hbHlzaXNzZXJ2aWNlcy8yMDAzL2VuZ2luZS8yLzIiIHhtbG5zOmRkbDEwMF8xMDA9Imh0dHA6Ly9zY2hlbWFzLm1pY3Jvc29mdC5jb20vYW5hbHlzaXNzZXJ2aWNlcy8yMDA4L2VuZ2luZS8xMDAvMTAwIiB4bWxuczpkd2Q9Imh0dHA6Ly9zY2hlbWFzLm1pY3Jvc29mdC5jb20vRGF0YVdhcmVob3VzZS9EZXNpZ25lci8xLjAiPg0KICA8RW5hYmxlZD5mYWxzZTwvRW5hYmxlZD4NCiAgPFByb2plY3ROYW1lPjwvUHJvamVjdE5hbWU+DQogIDxBdXhQYXRoPjwvQXV4UGF0aD4NCiAgPExvY2FsUGF0aD48L0xvY2FsUGF0aD4NCiAgPFByb3ZpZGVyPjwvUHJvdmlkZXI+DQo8L1NvdXJjZUNvbnRyb2xJbmZvPg==</State>
  <Database><Name>KboLogistics.database</Name><FullPath>KboLogistics.database</FullPath></Database>
  <DataSources /><DataSourceViews />
  <DeploymentModelSpecificContent><Manifest>{manifest}</Manifest></DeploymentModelSpecificContent>
  <ControlFlowParts /><Miscellaneous />
  <Configurations><Configuration><Name>Development</Name><Options><OutputPath>bin</OutputPath><TargetServerVersion>SQLServer2022</TargetServerVersion><Run64BitRuntime>true</Run64BitRuntime></Options></Configuration></Configurations>
</Project>
""", "utf8")
# anonymise: no computer or Windows user name in files that go to git
for f in [*P.glob("*.dtsx"), P / "KboLogistics.dtproj"]:
    t = f.read_text("utf-8-sig")
    t = re.sub(r'(CreatorComputerName=")[^"]*', r'\1BUILD', t); t = re.sub(r'(SSIS:Name="CreatorComputerName">)[^<]*', r'\1BUILD', t); t = re.sub(r'(SSIS:Name="CreatorName">)[^<]*', r'\1Daria Matviichuk', t)
    f.write_text(t, "utf8")
print("project written")
