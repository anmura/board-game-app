param($f, $dir, $packageName = 'Andmebaas')
# Reads the synced model back through COM and compares it with the TSV files.
# Writes check.txt into $dir and ends with "OK" or with the differences.
$ErrorActionPreference = 'Stop'
function ReadTsv($name) {
  $rows = New-Object System.Collections.ArrayList
  foreach ($line in [IO.File]::ReadAllLines((Join-Path $dir $name), [Text.Encoding]::UTF8)) {
    if ($line -ne '') { [void]$rows.Add(($line -split "`t", -1)) }
  }
  return ,$rows
}
function FindPackage($packages, $name) {
  foreach ($p in $packages) {
    if ($p.Name -eq $name) { return $p }
    $found = FindPackage $p.Packages $name
    if ($found) { return $found }
  }
  return $null
}
$want = @{}
foreach ($c in (ReadTsv 'columns.tsv')) { $want["col $($c[0]).$($c[2]) $($c[3])"] = 1 }
foreach ($c in (ReadTsv 'constraints.tsv')) { $want["$($c[0]) $($c[1]).$($c[2])"] = 1 }

$sb = New-Object System.Text.StringBuilder
$r = New-Object -ComObject EA.Repository
if (-not $r.OpenFile($f)) { throw "cannot open $f" }
try {
  $pkg = $null
  foreach ($m in $r.Models) { $pkg = FindPackage $m.Packages $packageName; if ($pkg) { break } }
  $have = @{}; $fk = 0
  foreach ($e in $pkg.Elements) {
    if ($e.Stereotype -ne 'table') { continue }
    foreach ($a in $e.Attributes) { $have["col $($e.Name).$($a.Name) $($a.Type)"] = 1 }
    foreach ($o in $e.Methods) { $have["$($o.Stereotype) $($e.Name).$($o.Name)"] = 1 }
    foreach ($c in $e.Connectors) { if ($c.Stereotype -eq 'FK' -and $c.ClientID -eq $e.ElementID) { $fk++ } }
  }
  $diff = 0
  foreach ($k in $want.Keys) { if (-not $have.ContainsKey($k)) { [void]$sb.AppendLine("missing in model: $k"); $diff++ } }
  foreach ($k in $have.Keys) { if (-not $want.ContainsKey($k)) { [void]$sb.AppendLine("only in model: $k"); $diff++ } }
  $fkWanted = @((ReadTsv 'constraints.tsv') | Where-Object { $_[0] -eq 'FK' }).Count
  if ($fk -ne $fkWanted) { [void]$sb.AppendLine("FK connectors: model $fk, database $fkWanted"); $diff++ }
  [void]$sb.AppendLine("items=$($have.Count) fk_connectors=$fk")
  [void]$sb.AppendLine($(if ($diff) { "DIFFERENCES: $diff" } else { 'OK' }))
} finally { $r.CloseFile(); $r.Exit() }
[IO.File]::WriteAllText((Join-Path $dir 'check.txt'), $sb.ToString(), [Text.Encoding]::UTF8)
