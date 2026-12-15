param($f, $dir, $packageName = 'Andmebaas', $diagramName = 'Andmebaasi diagramm')
# Rewrites the table elements of the database package from tables.tsv, columns.tsv and constraints.tsv:
# columns, PK/FK/unique/index/check operations and FK connectors. Layout is kept; boxes only grow.
$ErrorActionPreference = 'Stop'
$log = New-Object System.Text.StringBuilder
function L($s) { [void]$log.AppendLine($s) }

function ReadTsv($name) {
  $rows = New-Object System.Collections.ArrayList
  foreach ($line in [IO.File]::ReadAllLines((Join-Path $dir $name), [Text.Encoding]::UTF8)) {
    if ($line -ne '') { [void]$rows.Add(($line -split "`t", -1)) }
  }
  return ,$rows
}
# Where-Object unrolls a one-row result into its cells, so filter by hand
function Pick($rows, $test) {
  $list = New-Object System.Collections.ArrayList
  foreach ($x in $rows) { if (& $test $x) { [void]$list.Add($x) } }
  return ,$list
}
function FindPackage($packages, $name) {
  foreach ($p in $packages) {
    if ($p.Name -eq $name) { return $p }
    $found = FindPackage $p.Packages $name
    if ($found) { return $found }
  }
  return $null
}

$tables = ReadTsv 'tables.tsv'
$columns = ReadTsv 'columns.tsv'
$cons = ReadTsv 'constraints.tsv'

$r = New-Object -ComObject EA.Repository
if (-not $r.OpenFile($f)) { throw "cannot open $f" }
try {
  $pkg = $null
  foreach ($m in $r.Models) { $pkg = FindPackage $m.Packages $packageName; if ($pkg) { break } }
  if (-not $pkg) { throw "package '$packageName' not found" }

  $el = @{}
  foreach ($e in $pkg.Elements) { if ($e.Stereotype -eq 'table') { $el[$e.Name] = $e } }
  $missing = @(); foreach ($t in $tables) { if (-not $el.ContainsKey($t[0])) { $missing += $t[0] } }
  $extra = @(); foreach ($n in $el.Keys) { if (-not (Pick $tables { param($x) $x[0] -eq $n }).Count) { $extra += $n } }
  if ($missing.Count -or $extra.Count) {
    throw "tables differ. Only in database: $($missing -join ', '). Only in model: $($extra -join ', ')"
  }

  $colType = @{}; $nullable = @{}
  foreach ($c in $columns) { $colType["$($c[0]).$($c[2])"] = $c[3]; $nullable["$($c[0]).$($c[2])"] = ($c[7] -ne '1') }

  $removed = 0
  foreach ($e in $el.Values) {
    for ($i = $e.Connectors.Count - 1; $i -ge 0; $i--) {
      $c = $e.Connectors.GetAt($i)
      if ($c.Stereotype -eq 'FK' -and $c.ClientID -eq $e.ElementID) { $e.Connectors.DeleteAt($i, $false); $removed++ }
    }
    $e.Connectors.Refresh()
  }
  L "removed FK connectors: $removed"

  foreach ($t in $tables) {
    $e = $el[$t[0]]
    $e.Notes = $t[1]
    [void]$e.Update()
    for ($i = $e.Attributes.Count - 1; $i -ge 0; $i--) { $e.Attributes.DeleteAt($i, $false) }
    $e.Attributes.Refresh()
    for ($i = $e.Methods.Count - 1; $i -ge 0; $i--) { $e.Methods.DeleteAt($i, $false) }
    $e.Methods.Refresh()

    foreach ($c in (Pick $columns { param($x) $x[0] -eq $t[0] })) {
      $a = $e.Attributes.AddNew($c[2], $c[3])
      $a.Stereotype = 'column'
      $a.Pos = [int]$c[1]
      $a.Length = $c[4]
      $a.Precision = $c[5]
      $a.Scale = $c[6]
      $a.AllowDuplicates = ($c[7] -eq '1')   # EA keeps NOT NULL here
      $a.Default = $c[8]
      $a.Notes = $c[9]
      $a.IsOrdered = ($c[10] -eq '1')        # part of PK
      $a.IsCollection = ($c[11] -eq '1')     # part of FK
      if (-not $a.Update()) { throw "column $($t[0]).$($c[2]): $($a.GetLastError())" }
    }
    $e.Attributes.Refresh()

    $pos = 0
    foreach ($k in @('PK', 'FK', 'unique', 'index', 'check', 'exclude')) {
      foreach ($c in (Pick $cons { param($x) $x[0] -eq $k -and $x[1] -eq $t[0] })) {
        $m = $e.Methods.AddNew($c[2], '')
        $m.Stereotype = $k
        $m.Pos = $pos; $pos++
        if ($k -eq 'check') { $m.Code = $c[4] }
        elseif ($k -eq 'index' -or $k -eq 'unique' -or $k -eq 'exclude') { $m.Notes = $c[4] }
        if (-not $m.Update()) { throw "operation $($c[2]): $($m.GetLastError())" }
        if ($c[3] -ne '') {
          $ppos = 0
          foreach ($col in ($c[3] -split ',')) {
            $p = $m.Parameters.AddNew($col, $colType["$($t[0]).$col"])
            $p.Kind = 'in'; $p.Position = $ppos; $ppos++
            if (-not $p.Update()) { throw "parameter $($c[2]).$col" }
          }
          $m.Parameters.Refresh()
        }
      }
    }
    $e.Methods.Refresh()
    L "$($t[0]): columns=$($e.Attributes.Count) operations=$($e.Methods.Count)"
  }

  $added = 0
  foreach ($c in (Pick $cons { param($x) $x[0] -eq 'FK' })) {
    $child = $el[$c[1]]; $parent = $el[$c[5]]
    $conn = $child.Connectors.AddNew('', 'Association')
    $conn.SupplierID = $parent.ElementID
    $conn.Stereotype = 'FK'
    $conn.Direction = 'Source -> Destination'
    $conn.Notes = $c[4]
    $conn.StyleEx = "FKINFO=SRC=$($c[2]):DST=$($c[6]);"
    $optional = $false
    foreach ($col in ($c[3] -split ',')) { if ($nullable["$($c[1]).$col"]) { $optional = $true } }
    if (-not $conn.Update()) { throw "FK $($c[2]): $($conn.GetLastError())" }
    $conn.ClientEnd.Role = $c[2]; $conn.ClientEnd.Cardinality = '0..*'; [void]$conn.ClientEnd.Update()
    $conn.SupplierEnd.Role = $c[6]
    $conn.SupplierEnd.Cardinality = $(if ($optional) { '0..1' } else { '1' })
    [void]$conn.SupplierEnd.Update()
    [void]$conn.Update()
    $added++
  }
  L "added FK connectors: $added"

  $d = $null
  foreach ($x in $pkg.Diagrams) { if ($x.Name -eq $diagramName) { $d = $x } }
  if ($d) {
    foreach ($o in $d.DiagramObjects) {
      $e = $r.GetElementByID($o.ElementID)
      if ($e.Stereotype -ne 'table') { continue }
      $h = 40 + 15 * ($e.Attributes.Count + $e.Methods.Count)
      $longest = 0
      foreach ($a in $e.Attributes) { $len = $a.Name.Length + $a.Type.Length; if ($len -gt $longest) { $longest = $len } }
      foreach ($m in $e.Methods) { $len = $m.Name.Length + $m.Stereotype.Length; if ($len -gt $longest) { $longest = $len } }
      $o.right = $o.left + [Math]::Max($o.right - $o.left, 60 + 7 * $longest)
      $o.bottom = $o.top - [Math]::Max($o.top - $o.bottom, $h)
      [void]$o.Update()
    }
    L "diagram '$diagramName': $($d.DiagramObjects.Count) objects resized to fit"
  } else {
    L "diagram '$diagramName' not found in package, layout untouched"
  }
} finally {
  $r.CloseFile(); $r.Exit()
  [IO.File]::WriteAllText((Join-Path $dir 'sync.log'), $log.ToString(), [Text.Encoding]::UTF8)
}
