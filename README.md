# SQLitening for tiko

SQLitening gives a program one small set of `sl*` calls that work the same on a local SQLite
database and on a server shared by many users. This is a new implementation, written in
[tiko](https://tiko-lang.net), of the original SQLitening for PowerBASIC by Fred Meier.

**Status: version 1.0.** Everything planned for it is there, and its tests pass. There is little experience yet with
databases and programs of SQLitening 1.70 in real use: try yours **on a copy of the database** first, and please
[report](https://github.com/PaulSquires/sqlitening/issues) what goes wrong.

The `sl*` calls work on local databases and through the new server, on
Windows and on Linux x86-64. Connections over a network are encrypted and need a login.
Unmodified PowerBASIC programs can use the server with their old DLLs, if it is told to allow them. Procs and
exits work, written in tiko. The server runs as a Windows service or under systemd on Linux. The design and the plan are in
[docs/DESIGN.md](docs/DESIGN.md).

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

## Install

**The server** needs no compiler. Take the package for Windows or Linux from the
[releases](https://github.com/PaulSquires/sqlitening/releases) and follow [docs/SERVER.md](docs/SERVER.md). Programs in
PowerBASIC can use it [as they are](docs/MIGRATING.md).

**For a program in tiko** (0.2.4 or later), add the package in the folder with the program's `tiko.toml`:

```
tiko add --git https://github.com/PaulSquires/sqlitening --tag v1.0.0 --as sqlitening
```

Build it with `-mt`, or put `#cmdline "-mt"` in its first line.

## With a server

Start one, and connect before `slOpen`. The rest of the program stays the same. To build the server yourself,
use the first line here; the packages have it ready.

```
tiko -O2 main/main.tiko -x sqlitening.exe
sqlitening serve --data C:\Data --create
```

```
slConnect( "localhost" )
slOpen( "orders.db3", "C" )
```

- [docs/API.md](docs/API.md) lists every call, and how to write Procs and exits.
- [docs/TYPED.md](docs/TYPED.md) is a second API for new programs: typed rows, transactions as objects, and `await`.
- [docs/MIGRATING.md](docs/MIGRATING.md) leads from SQLitening 1.70 to this version.
- [docs/SERVER.md](docs/SERVER.md) explains how to install a server, with certificate, users and service.
- `sqlitening serve --help` lists its options. `slPutFile` needs a rule: `--file notes.txt=*`.
- [examples](examples) has the original's four examples, and one for the typed API. From this folder: `tiko examples/ExampleC.tiko`
- [Section 3.5](docs/DESIGN.md#35-behaviour-that-changes) lists what differs from SQLitening 1.70.
- `tiko test` runs the tests.

## Licence

Public domain, under the [Unlicense](LICENSE).
