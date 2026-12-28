# SQLitening for tiko

SQLitening gives a program one small set of `sl*` calls that work the same on a local SQLite
database and on a server shared by many users. This is a new implementation, written in
[tiko](https://tiko-lang.net), of the original SQLitening for PowerBASIC by Fred Meier.

**Status: in development.** The `sl*` calls work in local mode, on Windows and on Linux x86-64. The
server does not exist yet. The design and the plan are in [docs/DESIGN.md](docs/DESIGN.md).

```
#import "sqlitening/sqlitening"
using sqlitening

slOpen( "orders.db3", "C" )
slExe( "Create Table If Not Exists Parts (PartID Integer Primary Key, Description, Price)" )
slExe( slBuildInsertOrUpdate( "Parts", "Null" & slNUL & "Truck Tire" & slNUL & "387.50" ) )

slSel( "Select * from Parts" )
do while slGetRow( )
    print slFN( "Description" ), slFN( "Price" )
loop
slClose( )
```

- [examples](examples) has the original's four examples. From this folder: `tiko examples/ExampleC.tiko`
- [Section 3.5](docs/DESIGN.md#35-behaviour-that-changes) lists what differs from SQLitening 1.70.
- `tiko test` runs the tests.

## Licence

Public domain, under the [Unlicense](LICENSE).
