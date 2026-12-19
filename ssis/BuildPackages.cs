// Builds the three SSIS packages and the deployable project (KboLogistics.ispac) with the SSIS object model.
// Usage: BuildPackages.exe <folder with one unzipped KBO extract, used for metadata> <output folder>
using System; using System.Collections.Generic; using System.IO; using System.Linq;
using Microsoft.SqlServer.Dts.Runtime; using Microsoft.SqlServer.Dts.Pipeline.Wrapper;
using Microsoft.SqlServer.Dts.Tasks.ExecuteSQLTask; using RW = Microsoft.SqlServer.Dts.Runtime.Wrapper;

static class Build {
  const string Conn = "Data Source=localhost;Initial Catalog=KboLogistics;Provider=MSOLEDBSQL;Integrated Security=SSPI;Auto Translate=False;";
  static string sample;
  class Col { public string Name; public int Len; public bool Keep; }
  static Col[] C(string s) { return s.Split(' ').Select(x => { var p = x.Split(':'); return new Col { Name = p[0].TrimStart('-'), Len = int.Parse(p[1]), Keep = !p[0].StartsWith("-") }; }).ToArray(); }
  // Columns with "-" exist in the file but are not loaded
  static readonly Dictionary<string, Col[]> Files = new Dictionary<string, Col[]> {
    {"meta", C("Variable:50 Value:50")}, {"code", C("Category:50 Code:20 Language:5 Description:500")},
    {"enterprise", C("EnterpriseNumber:20 Status:5 JuridicalSituation:5 TypeOfEnterprise:5 JuridicalForm:5 JuridicalFormCAC:5 StartDate:20")},
    {"establishment", C("EstablishmentNumber:20 StartDate:20 EnterpriseNumber:20")},
    {"address", C("EntityNumber:20 TypeOfAddress:10 CountryNL:100 -CountryFR:100 Zipcode:20 MunicipalityNL:200 -MunicipalityFR:200 StreetNL:200 -StreetFR:200 HouseNumber:50 Box:50 -ExtraAddressInfo:200 -DateStrikingOff:20")},
    {"denomination", C("EntityNumber:20 Language:5 TypeOfDenomination:5 Denomination:400")},
    {"activity", C("EntityNumber:20 ActivityGroup:5 NaceVersion:5 NaceCode:10 Classification:10")} };
  static string Cap(string s) { return char.ToUpper(s[0]) + s.Substring(1); }

  static Package NewPackage(string name, string description) {
    var p = new Package { Name = name, Description = description, CreatorName = "Daria Matviichuk" };
    var db = p.Connections.Add("OLEDB"); db.Name = "KboLogistics"; db.ConnectionString = Conn;
    return p;
  }
  static TaskHost Sql(IDTSSequence parent, Package p, string name, string sql) {
    var th = (TaskHost)parent.Executables.Add("STOCK:SQLTask"); th.Name = name; th.Description = name;
    var t = (ExecuteSQLTask)th.InnerObject; t.Connection = "KboLogistics"; t.SqlStatementSource = sql; return th;
  }
  static void Bind(TaskHost th, int ordinal, string variable, bool output, int type) {
    var b = ((ExecuteSQLTask)th.InnerObject).ParameterBindings.Add(); b.ParameterName = ordinal; b.DtsVariableName = variable; b.DataType = type; b.ParameterSize = -1;
    b.ParameterDirection = output ? ParameterDirections.Output : ParameterDirections.Input;
  }
  static void Then(IDTSSequence s, Executable a, Executable b, string expression = null) {
    var pc = s.PrecedenceConstraints.Add(a, b); pc.Value = DTSExecResult.Success;
    if (expression != null) { pc.EvalOp = DTSPrecedenceEvalOp.ExpressionAndConstraint; pc.Expression = expression; }
  }
  static ConnectionManager Csv(Package p, string file, Col[] cols) {
    var cm = p.Connections.Add("FLATFILE"); cm.Name = file + " csv";
    cm.ConnectionString = Path.Combine(sample, file + ".csv");
    cm.Properties["LocaleID"].SetValue(cm, 1033); cm.Properties["Format"].SetValue(cm, "Delimited"); cm.Properties["ColumnNamesInFirstDataRow"].SetValue(cm, true);
    cm.Properties["Unicode"].SetValue(cm, false); cm.Properties["CodePage"].SetValue(cm, 65001); cm.Properties["TextQualifier"].SetValue(cm, "\"");
    cm.Properties["HeaderRowDelimiter"].SetValue(cm, "\n"); cm.Properties["RowDelimiter"].SetValue(cm, "\n");
    var ff = (RW.IDTSConnectionManagerFlatFile100)cm.InnerObject;
    for (int i = 0; i < cols.Length; i++) {
      var c = (RW.IDTSConnectionManagerFlatFileColumn100)ff.Columns.Add(); c.ColumnType = "Delimited"; c.ColumnDelimiter = i == cols.Length - 1 ? "\n" : ",";
      c.DataType = RW.DataType.DT_WSTR; c.MaximumWidth = cols[i].Len; c.TextQualified = true; ((RW.IDTSName100)c).Name = cols[i].Name;
    }
    cm.SetExpression("ConnectionString", "@[$Package::ExtractFolder] + \"\\\\" + file + ".csv\"");
    return cm;
  }
  static CManagedComponentWrapper Add(MainPipe m, string cls, string name, out IDTSComponentMetaData100 meta) {
    meta = m.ComponentMetaDataCollection.New(); meta.ComponentClassID = cls; var w = meta.Instantiate(); w.ProvideComponentProperties(); meta.Name = name; meta.LocaleID = 1033; return w;
  }
  static void Connect(CManagedComponentWrapper w, IDTSComponentMetaData100 meta, ConnectionManager cm) {
    meta.RuntimeConnectionCollection[0].ConnectionManager = DtsConvert.GetExtendedInterface(cm); meta.RuntimeConnectionCollection[0].ConnectionManagerID = cm.ID;
    w.AcquireConnections(null); w.ReinitializeMetaData(); w.ReleaseConnections();
  }
  static void Destination(MainPipe m, Package p, IDTSOutput100 from, string table, string name, Dictionary<string, string> rename = null) {
    IDTSComponentMetaData100 d; var w = Add(m, "Microsoft.OLEDBDestination", name, out d);
    w.SetComponentProperty("AccessMode", 3); w.SetComponentProperty("OpenRowset", table); w.SetComponentProperty("FastLoadOptions", "TABLOCK"); w.SetComponentProperty("FastLoadMaxInsertCommitSize", 500000);
    Connect(w, d, p.Connections["KboLogistics"]);
    m.PathCollection.New().AttachPathAndPropagateNotifications(from, d.InputCollection[0]);
    var input = d.InputCollection[0]; var vi = input.GetVirtualInput();
    foreach (IDTSVirtualInputColumn100 vc in vi.VirtualInputColumnCollection) {
      string target; if (rename == null || !rename.TryGetValue(vc.Name, out target)) target = rename == null ? vc.Name : null;
      if (target == null) continue;
      IDTSExternalMetadataColumn100 ext = null; foreach (IDTSExternalMetadataColumn100 x in input.ExternalMetadataColumnCollection) if (x.Name == target) ext = x;
      if (ext == null) continue;
      var ic = w.SetUsageType(input.ID, vi, vc.LineageID, DTSUsageType.UT_READONLY); w.MapInputColumn(input.ID, ic.ID, ext.ID);
    }
  }
  static void DerivedText(MainPipe m, IDTSOutput100 from, string column, string value, string name, out IDTSOutput100 result, string rawColumn = null) {
    IDTSComponentMetaData100 d; var w = Add(m, "Microsoft.DerivedColumn", name, out d);
    m.PathCollection.New().AttachPathAndPropagateNotifications(from, d.InputCollection[0]);
    var oc = w.InsertOutputColumnAt(d.OutputCollection[0].ID, 0, column, ""); w.SetOutputColumnDataTypeProperties(d.OutputCollection[0].ID, oc.ID, RW.DataType.DT_WSTR, 260, 0, 0, 0);
    w.SetOutputColumnProperty(d.OutputCollection[0].ID, oc.ID, "FriendlyExpression", "(DT_WSTR,260)\"" + value + "\""); result = d.OutputCollection[0];
    if (rawColumn == null) return;
    var vi = d.InputCollection[0].GetVirtualInput(); foreach (IDTSVirtualInputColumn100 v in vi.VirtualInputColumnCollection) if (v.Name == rawColumn) w.SetUsageType(d.InputCollection[0].ID, vi, v.LineageID, DTSUsageType.UT_READONLY);
    var raw = w.InsertOutputColumnAt(d.OutputCollection[0].ID, 1, "RawRow", ""); w.SetOutputColumnDataTypeProperties(d.OutputCollection[0].ID, raw.ID, RW.DataType.DT_WSTR, 4000, 0, 0, 0);
    raw.TruncationRowDisposition = DTSRowDisposition.RD_IgnoreFailure; raw.ErrorRowDisposition = DTSRowDisposition.RD_IgnoreFailure;
    w.SetOutputColumnProperty(d.OutputCollection[0].ID, raw.ID, "FriendlyExpression", "(DT_WSTR,4000)(DT_STR,4000,65001)[" + rawColumn + "]");
  }
  // CSV -> (filter) -> staging table; rows that don't parse go to etl.RejectedRow instead of stopping the load
  static Executable CsvFlow(IDTSSequence parent, Package p, string file, Col[] cols, string table, string deletedFrom) {
    var cm = Csv(p, file, cols);
    var th = (TaskHost)parent.Executables.Add("STOCK:PipelineTask"); th.Name = "Load " + file; th.Description = file + ".csv to " + table;
    var m = (MainPipe)th.InnerObject; m.DefaultBufferMaxRows = 50000; m.DefaultBufferSize = 50 * 1024 * 1024;
    IDTSComponentMetaData100 src; var w = Add(m, "Microsoft.FlatFileSource", file + " csv", out src); Connect(w, src, cm);
    IDTSOutput100 good = null, bad = null; foreach (IDTSOutput100 o in src.OutputCollection) if (o.IsErrorOut) bad = o; else good = o;
    var unused = new List<int>();
    foreach (IDTSOutputColumn100 c in good.OutputColumnCollection) { if (!cols.First(k => k.Name == c.Name).Keep) { unused.Add(c.ID); continue; } c.ErrorRowDisposition = DTSRowDisposition.RD_RedirectRow; c.TruncationRowDisposition = DTSRowDisposition.RD_RedirectRow; }
    foreach (var id in unused) good.OutputColumnCollection.RemoveObjectByID(id);
    if (file == "activity" || file == "activity_insert") { // 34 million rows in; only the main activity of each enterprise in the current NACE version goes out
      IDTSComponentMetaData100 cs; var s = Add(m, "Microsoft.ConditionalSplit", "Keep current NACE codes only", out cs);
      m.PathCollection.New().AttachPathAndPropagateNotifications(good, cs.InputCollection[0]);
      var vi = cs.InputCollection[0].GetVirtualInput(); foreach (IDTSVirtualInputColumn100 v in vi.VirtualInputColumnCollection) if (v.Name == "NaceVersion" || v.Name == "Classification" || v.Name == "EntityNumber") s.SetUsageType(cs.InputCollection[0].ID, vi, v.LineageID, DTSUsageType.UT_READONLY);
      var o = s.InsertOutput(DTSInsertPlacement.IP_BEFORE, cs.OutputCollection[0].ID); o.Name = "Main activity of an enterprise"; o.Description = o.Name; o.IsErrorOut = false; o.ErrorRowDisposition = DTSRowDisposition.RD_IgnoreFailure; o.TruncationRowDisposition = DTSRowDisposition.RD_IgnoreFailure;
      s.SetOutputProperty(o.ID, "EvaluationOrder", 0); s.SetOutputProperty(o.ID, "FriendlyExpression", "NaceVersion == \"2025\" && Classification == \"MAIN\" && SUBSTRING(EntityNumber,1,1) != \"2\""); good = o;
    }
    if (deletedFrom != null) DerivedText(m, good, "SourceTable", deletedFrom, "Remember the table", out good);
    Destination(m, p, good, table, "To " + table.Replace("[", "").Replace("]", "").Replace(".", " "), deletedFrom == null ? null : new Dictionary<string, string> { { "SourceTable", "SourceTable" }, { cols[0].Name, "EntityNumber" } });
    IDTSOutput100 rejected; DerivedText(m, bad, "SourceFile", file + ".csv", "Add the file name", out rejected, "Flat File Source Error Output Column");
    Destination(m, p, rejected, "[etl].[RejectedRow]", "Rejected rows", new Dictionary<string, string> { { "RawRow", "RawRow" }, { "ErrorCode", "ErrorCode" }, { "ErrorColumn", "ErrorColumn" }, { "SourceFile", "SourceFile" } });
    return th;
  }
  static Package Load(bool full) {
    var p = NewPackage(full ? "LoadFull" : "LoadUpdate", full ? "Loads one full KBO extract." : "Applies one daily KBO update: deletes first, then inserts.");
    var par = p.Parameters.Add("ExtractFolder", TypeCode.String); par.Value = sample; par.Required = false; par.Description = "Folder with the unzipped extract";
    p.Variables.Add("LoadId", false, "User", 0);
    var clear = Sql(p, p, "Empty staging", "EXEC etl.ClearStaging;");
    var info = (Sequence)p.Executables.Add("STOCK:SEQUENCE"); info.Name = "Read the extract info first";
    var metaFlow = CsvFlow(info, p, "meta", Files["meta"], "[stg].[Meta]", null);
    var start = Sql(info, p, "Register the load", "EXEC etl.StartLoad ? OUTPUT;"); Bind(start, 0, "User::LoadId", true, 3); Then(info, metaFlow, start);
    var seq = (Sequence)p.Executables.Add("STOCK:SEQUENCE"); seq.Name = "CSV to staging (parallel)";
    foreach (var f in Files.Where(f => f.Key != "meta")) {
      if (full || f.Key == "code") CsvFlow(seq, p, f.Key, f.Value, "[stg].[" + Cap(f.Key) + "]", null);
      else { CsvFlow(seq, p, f.Key + "_insert", f.Value, "[stg].[" + Cap(f.Key) + "]", null); CsvFlow(seq, p, f.Key + "_delete", C(f.Value[0].Name + ":20"), "[stg].[DeletedKey]", f.Key); }
    }
    Executable prev = seq; Then(p, clear, info); Then(p, info, seq);
    foreach (var x in new[] { new[] { full ? "Replace the KBO copy" : "Delete, then insert", "ApplyToOds" }, new[] { "Update the star schema", "LoadDimensions" }, new[] { "Data quality checks", "RunQualityChecks" }, new[] { "Mark as done", "FinishLoad" } }) {
      var t = Sql(p, p, x[0], "EXEC etl." + x[1] + " ?;"); Bind(t, 0, "User::LoadId", false, 3); Then(p, prev, t); prev = t; }
    var eh = (DtsEventHandler)p.EventHandlers.Add("OnError"); 
    var log = Sql(eh, p, "Log the error", "UPDATE etl.LoadLog SET Status='Failed', FinishedAt=sysdatetime(), Message=LEFT(CONCAT(Message + N' | ', ?), 2000) WHERE LoadId=?;"); Bind(log, 0, "System::ErrorDescription", false, 130); Bind(log, 1, "User::LoadId", false, 3);
    return p;
  }
  static Package Master() {
    var p = NewPackage("Master", "Takes every zip in data\\incoming in order, unzips it, loads it and moves it to data\\archive.");
    var d = p.Parameters.Add("DataFolder", TypeCode.String); d.Value = @"D:\application-projects\kbo-logistics-insights\data"; d.Description = "Folder with incoming, work and archive";
    p.Variables.Add("ZipFile", false, "User", ""); var wf = p.Variables.Add("WorkFolder", false, "User", ""); wf.EvaluateAsExpression = true; wf.Expression = "@[$Package::DataFolder] + \"\\\\work\"";
    var loop = (ForEachLoop)p.Executables.Add("STOCK:FOREACHLOOP"); loop.Name = "For each zip, oldest first";
    ForEachEnumeratorInfo info = new Application().ForEachEnumeratorInfos["Foreach File Enumerator"]; var en = info.CreateNew(); 
    en.Properties["Directory"].SetValue(en, @"D:\application-projects\kbo-logistics-insights\data\incoming"); en.Properties["FileSpec"].SetValue(en, "KboOpenData_*.zip"); en.Properties["FileNameRetrieval"].SetValue(en, 0); en.SetExpression("Directory", "@[$Package::DataFolder] + \"\\\\incoming\"");
    loop.ForEachEnumerator = en; var map = loop.VariableMappings.Add(); map.VariableName = "User::ZipFile"; map.ValueIndex = 0;
    Func<string, string, string, Executable> cmd = (name, exe, args) => { var t = (TaskHost)loop.Executables.Add("STOCK:ExecuteProcessTask"); t.Name = name; t.Properties["Executable"].SetValue(t, exe); t.Properties["WindowStyle"].SetValue(t, System.Diagnostics.ProcessWindowStyle.Hidden); t.SetExpression("Arguments", args); return t; };
    var clean = cmd("Make sure the work folder exists", "cmd.exe", "\"/c if not exist \\\"\" + @[User::WorkFolder] + \"\\\" mkdir \\\"\" + @[User::WorkFolder] + \"\\\"\"");
    var unzip = cmd("Unzip", @"C:\Windows\System32\tar.exe", "\"-xf \\\"\" + @[User::ZipFile] + \"\\\" -C \\\"\" + @[User::WorkFolder] + \"\\\"\"");
    var run = new Executable[2]; int i = 0;
    foreach (var name in new[] { "LoadFull", "LoadUpdate" }) { var t = (TaskHost)loop.Executables.Add("STOCK:ExecutePackageTask"); t.Name = "Run " + name; t.Properties["UseProjectReference"].SetValue(t, true); t.Properties["PackageName"].SetValue(t, name + ".dtsx");
      var pa = ((Microsoft.SqlServer.Dts.Tasks.ExecutePackageTask.IDTSExecutePackage100)t.InnerObject).ParameterAssignments.Add(); pa.ParameterName = "ExtractFolder"; pa.BindedVariableOrParameterName = "User::WorkFolder"; run[i++] = t; }
    var move = cmd("Move to archive", "cmd.exe", "\"/c move /y \\\"\" + @[User::ZipFile] + \"\\\" \\\"\" + @[$Package::DataFolder] + \"\\\\archive\\\"\"");
    Then(loop, clean, unzip); Then(loop, unzip, run[0], "FINDSTRING(@[User::ZipFile],\"_Full\",1) > 0"); Then(loop, unzip, run[1], "FINDSTRING(@[User::ZipFile],\"_Update\",1) > 0");
    foreach (var r in run) { var pc = loop.PrecedenceConstraints.Add(r, move); pc.Value = DTSExecResult.Success; pc.LogicalAnd = false; }
    return p;
  }
  // A fixed locale: packages must not depend on the region settings of the computer or the service account
  static void FixLocale(DtsContainer c) {
    c.LocaleID = 1033;
    var s = c as IDTSSequence; if (s != null) foreach (Executable e in s.Executables) FixLocale((DtsContainer)e);
    var ev = c as EventsProvider; if (ev != null) foreach (DtsEventHandler h in ev.EventHandlers) FixLocale(h);
  }
  static int Main(string[] a) {
    sample = a[0]; var full = Path.Combine(sample, "full"); var upd = sample; var app = new Application(); Directory.CreateDirectory(a[1]);
    sample = full; var pf = Load(true); sample = upd; var pu = Load(false); var pm = Master();
    foreach (var p in new[] { pf, pu, pm }) { FixLocale(p); p.ProtectionLevel = DTSProtectionLevel.DontSaveSensitive; app.SaveToXml(Path.Combine(a[1], p.Name + ".dtsx"), p, null); Console.WriteLine(p.Name + " saved"); }
    var ispac = Path.Combine(a[1], "KboLogistics.ispac"); if (File.Exists(ispac)) File.Delete(ispac);
    using (var proj = Project.CreateProject(ispac)) { proj.Name = "KboLogistics"; proj.ProtectionLevel = DTSProtectionLevel.DontSaveSensitive; foreach (var p in new[] { pf, pu, pm }) proj.PackageItems.Add(p, p.Name + ".dtsx"); proj.Save(); }
    Console.WriteLine("ispac saved"); return 0;
  }
}
