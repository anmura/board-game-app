param($f, $outDir)
# Saves every diagram of the model as PNG: <outDir>\<diagram id>.png, and lists them in diagrams.txt.
$ErrorActionPreference = 'Stop'
New-Item -ItemType Directory -Force $outDir | Out-Null
$r = New-Object -ComObject EA.Repository
if (-not $r.OpenFile($f)) { throw "cannot open $f" }
$sb = New-Object System.Text.StringBuilder
try {
  $project = $r.GetProjectInterface()
  $cn = New-Object System.Data.Odbc.OdbcConnection("Driver={Microsoft Access Driver (*.mdb)};Dbq=$f;ReadOnly=1;")
  $cn.Open()
  $cmd = $cn.CreateCommand(); $cmd.CommandText = "SELECT Diagram_ID FROM t_diagram ORDER BY Diagram_ID"
  $ids = New-Object System.Collections.ArrayList
  $rd = $cmd.ExecuteReader(); while ($rd.Read()) { [void]$ids.Add($rd.GetInt32(0)) }; $rd.Close(); $cn.Close()
  foreach ($id in $ids) {
    $d = $r.GetDiagramByID($id)
    $file = Join-Path $outDir "$id.png"
    [void]$project.PutDiagramImageToFile($d.DiagramGUID, $file, 1)
    [void]$sb.AppendLine("$id`t$($d.Name)`t$file")
  }
} finally { $r.CloseFile(); $r.Exit() }
[IO.File]::WriteAllText((Join-Path $outDir 'diagrams.txt'), $sb.ToString(), [Text.Encoding]::UTF8)
