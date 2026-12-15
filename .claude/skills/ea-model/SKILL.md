---
name: ea-model
description: Update the Enterprise Architect model (.eap) of this project - sync the database diagram (tables, columns, PK/FK, unique, check, indexes, FK lines) with the SQL in src/main/resources/db/init, rename elements on analysis diagrams (activity, state, use case), or inspect what the model contains. Use when the user asks to update, sync, check or look into the EA model, the .eap file or its diagrams ("обнови диаграммы в EA", "обнови модель", "что в EAP").
---

# Enterprise Architect model

The model is an EA 12 Academic project in the old `.eap` format (an Access database) kept in
`C:\Users\amzel\Downloads`, named `Muravskaja_YYYY_MM_DD[_vN].eap`. Scripts in `scripts/` drive EA
through its COM interface and read the file through ODBC; both need the 32-bit PowerShell, which
`scripts/ea.sh` uses.

## Rules

- Never change an existing `.eap`. Work on a copy and save the result as a new file named after today's
  date (`Muravskaja_2026_12_03.eap`; add `_v2`, `_v3` if that name is taken). `ea.sh` refuses to overwrite.
- Start from the newest `Muravskaja_*.eap` by modification time (`ls -t`), unless the user names one.
- The user often has the model open in EA. That is fine: the scripts start their own EA process on the
  copy. Do not kill an `EA.exe` that was not started by these scripts (check `Get-Process EA` start time
  and window title before killing a leftover one).
- The user submits only Mängude FAS. Do not add or remove tables, packages or diagrams unless asked.
- Analysis diagrams (activity, state, use case) describe behaviour: change their texts only to match what
  the application really does, and list every changed text in the reply.
- Layout cannot be seen from the scripts. Always tell the user which diagrams to check by eye in EA.

## Inspect

```bash
.claude/skills/ea-model/scripts/ea.sh inspect "<model.eap>" "<scratchpad>/ea"
```

Writes `inspect.txt`: packages, diagrams, every element on every diagram (id, type, name, box
coordinates) and the operations of the table elements. Use the element ids from here for renames.

Model layout (as of 2026-12): package `Andmebaas` (Disain) holds the 18 table elements and the diagram
`Andmebaasi diagramm`. Analüüs holds the Mängude FAS use case diagram, the activity diagrams
"Mängu registreerimise tegevusdiagramm" and "Mängu aktiveerimise tegevusdiagramm", the state diagram
"Mängu seisundidiagramm" and the register class diagrams.

## Sync the database diagram with the SQL

```bash
.claude/skills/ea-model/scripts/ea.sh sync-db "<model.eap>" "C:/Users/amzel/Downloads/Muravskaja_<date>.eap" "<scratchpad>/ea"
```

1. `Extract.java` builds a throwaway PostgreSQL (zonky embedded) from `db/init/*.sql` with the project's
   `DatabaseInitializer` and writes `tables.tsv`, `columns.tsv`, `constraints.tsv`. Commented-out SQL
   (for example the foreign key indexes Mängude FAS does not use) does not reach the model.
2. `sync.ps1` rewrites every table element in `Andmebaas`: columns with domain or type, NOT NULL,
   default and comment; operations with stereotypes PK, FK, unique, index, check; FK connectors with
   roles and cardinalities. Element positions stay; boxes only grow to fit.
3. `check.ps1` reads the model back and compares it with the TSV files. The result is saved only when
   the check ends with `OK`.

If the sync stops with "tables differ", a table was added, removed or renamed in SQL. Ask the user
before creating or renaming table elements; new ones also need a place on the diagram.

## Rename elements on analysis diagrams

Write a UTF-8 TSV (`element id<TAB>new name`, one per line) with ids from `inspect.txt`, then:

```bash
.claude/skills/ea-model/scripts/ea.sh set-names "<model.eap>" "C:/Users/amzel/Downloads/Muravskaja_<date>.eap" "<names.tsv>" "<scratchpad>/ea"
```

To apply several steps, chain them: the output of one step is the input of the next, and only the last
one is saved under the final name (use the work directory for the intermediate files).

Texts in the model are in Estonian, like the rest of the project documentation.

## Other edits

For anything the scripts do not cover (new elements, connectors, diagram objects), write a one-off
PowerShell script in the scratchpad following the same pattern: `New-Object -ComObject EA.Repository`,
`OpenFile`, work in `try`, `CloseFile(); Exit()` in `finally`, run with the 32-bit PowerShell on a copy.
Useful COM calls: `GetElementByID`, `GetDiagramByID`, `Package.Elements.AddNew(name, type)`,
`Diagram.DiagramObjects.AddNew("l=..;r=..;t=..;b=..;", "")` (EA's y axis grows upwards: top > bottom,
both negative), `Element.Connectors.AddNew(name, type)` with `SupplierID`. Call `Update()` after every
change and check its result.
