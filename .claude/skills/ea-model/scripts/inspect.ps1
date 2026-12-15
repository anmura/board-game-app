param($f, $out)
# Read-only overview of an .eap file through ODBC (an .eap is an Access database): packages,
# diagrams with their elements, and the operations of the table elements.
$cn = New-Object System.Data.Odbc.OdbcConnection("Driver={Microsoft Access Driver (*.mdb)};Dbq=$f;ReadOnly=1;")
$cn.Open()
$sb = New-Object System.Text.StringBuilder
function Q($title, $sql) {
  $cmd = $cn.CreateCommand(); $cmd.CommandText = $sql
  $t = New-Object System.Data.DataTable; $t.Load($cmd.ExecuteReader())
  [void]$sb.AppendLine("== $title ($($t.Rows.Count))")
  foreach ($r in $t.Rows) { [void]$sb.AppendLine(($r.ItemArray | ForEach-Object { "$_" }) -join ' | ') }
}
try {
  Q "packages: id | name | parent" "SELECT Package_ID, Name, Parent_ID FROM t_package ORDER BY Parent_ID, Package_ID"
  Q "diagrams: id | name | package | type | modified" "SELECT Diagram_ID, Name, Package_ID, Diagram_Type, ModifiedDate FROM t_diagram ORDER BY Package_ID, Diagram_ID"
  Q "diagram elements: diagram | element id | type | stereotype | name | left | top | right | bottom" @"
SELECT d.Diagram_ID, o.Object_ID, o.Object_Type, o.Stereotype, o.Name, do.RectLeft, do.RectTop, do.RectRight, do.RectBottom
FROM (t_diagramobjects do INNER JOIN t_diagram d ON d.Diagram_ID = do.Diagram_ID)
INNER JOIN t_object o ON o.Object_ID = do.Object_ID
ORDER BY d.Diagram_ID, do.RectTop DESC, do.RectLeft
"@
  Q "table operations: table | stereotype | name" "SELECT o.Name, op.Stereotype, op.Name FROM t_operation op INNER JOIN t_object o ON op.Object_ID = o.Object_ID WHERE o.Stereotype = 'table' ORDER BY o.Name, op.Pos"
} finally { $cn.Close() }
[IO.File]::WriteAllText($out, $sb.ToString(), [Text.Encoding]::UTF8)
