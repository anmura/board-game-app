param($f, $tsv, $out)
# Renames elements (activity actions, states, use cases ...) from a UTF-8 TSV: element id <TAB> new name.
# Writes the old and new names to $out.
$ErrorActionPreference = 'Stop'
$r = New-Object -ComObject EA.Repository
if (-not $r.OpenFile($f)) { throw "cannot open $f" }
$sb = New-Object System.Text.StringBuilder
try {
  foreach ($line in [IO.File]::ReadAllLines($tsv, [Text.Encoding]::UTF8)) {
    if ($line -eq '') { continue }
    $id, $name = $line -split "`t", 2
    $e = $r.GetElementByID([int]$id)
    if (-not $e) { throw "element $id not found" }
    [void]$sb.AppendLine("$id old: $($e.Name)")
    $e.Name = $name
    if (-not $e.Update()) { throw "element $id`: $($e.GetLastError())" }
    [void]$sb.AppendLine("$id new: $($r.GetElementByID([int]$id).Name)")
  }
} finally { $r.CloseFile(); $r.Exit() }
[IO.File]::WriteAllText($out, $sb.ToString(), [Text.Encoding]::UTF8)
