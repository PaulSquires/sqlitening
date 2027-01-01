# SQLitening for tiko: design and implementation plan

Status: **all phases built, 2026-12-28: the `sl*` calls work in local mode and through the new server,
with encryption and accounts, Procs and exits, and as a Windows service. Unmodified programs can use it with
the 1.70 DLLs. It also runs as a systemd service.
New programs have a second, typed API with `await`. Version 1.0 was released on 2027-01-01, without the tests that are left (section 9).**

Section 2 records those decisions. The rest of the document follows them.

Facts are marked by how they were established:

- **[ran]**: compiled and run for this document, against tiko 0.2.4 or the original 1.70 DLLs.
- **[read]**: read in the original source, its documentation or tiko's sources, but not run.

Results for the original server come from its 1.70 source, compiled unchanged except for its start-up
routine, so that it runs without being installed as a Windows service. Server and client were on one
machine.

---

## 1. Summary

SQLitening gives a program one small set of `sl*` calls that work the same on a local SQLite file
and on a server shared by many users. This project writes it again in tiko, with the same calls.

| | Original 1.70 | This project |
| --- | --- | --- |
| Language | PowerBASIC, 32-bit Windows | tiko, 64-bit Windows and Linux |
| SQLite | 3.7.13 (2012) [ran] | 3.54.0 [ran] |
| Server | one thread per connection, polling | event loops, with SQL on a worker pool |
| Network | clear text, no real login | TLS and user accounts |
| Client | DLLs | a tiko package compiled into the program |
| API | `slOpen`, `slSel`, `slGetRow`, `slFN` … | the same |

What a migrated program looks like (this call style compiles against generated stubs [ran]):

```freebasic
#import "sqlitening/sqlitening"
using sqlitening

slConnect( "dbserver" )
slOpen( "orders.db3", "C" )
slSel( "select id, name from customer order by name" )
do while slGetRow( )
    print slFN( "id" ); " "; slFN( "name" )
loop
slDisconnect( )
```

### The one hard limit

tiko builds 64-bit programs only. PowerBASIC builds 32-bit programs only. **A PowerBASIC program
can therefore never load a client library written in tiko.** Existing users have two routes, and
the design supports both:

1. **Keep the PowerBASIC program, replace the server.** The new server can also speak the original
   1.70 network protocol. The program and its `SQLitening.dll` stay as they are.
2. **Port the program to tiko.** The `sl*` calls keep their names, arguments and results.

A PowerBASIC program using SQLitening in local mode, with no server, has only the second route.

### Goals

- Same `sl*` names, parameter order, ModChars, error numbers and results.
- Databases, encrypted fields and compressed fields written by 1.70 remain readable, except FTS3 and
  R-Tree tables (section 4.3).
- Safe by default on a network. No setup needed on one machine.
- Much lower time per request, and hundreds of idle connections at little cost.

### Not goals

- Loading old 32-bit proc, exit or custom encryption DLLs.
- Replication, clustering, or a database engine other than SQLite.
- A graphical admin program in the first release.

### Clean room

The code is new. The original documentation and source were read to record *behaviour*: calls,
formats, error numbers. No original code is copied or translated. The original is in the public
domain, so this is a design choice and not a legal need.

---

## 2. Decisions

Decided by the author on 2026-12-28.

| # | Question | Decision |
| --- | --- | --- |
| D1 | Can unmodified PowerBASIC programs use the new server? | **Yes**, through a separate 1.70 listener that is off by default |
| D2 | What is required to connect over a network? | **TLS and a user account.** Neither is needed on the same machine |
| D3 | How does `N` (encrypt) write new data? | **As 1.70 does.** A new ModChar `A` writes a stronger format (section 7.2) |
| D4 | What happens on an error when the program did not ask for errors? | **As 1.70**: show the message, then exit with code 8. Console programs print it |
| D5 | Which platforms are in the first release? | **Windows and Linux x86-64**, server and client. Linux arm64 and macOS clients follow |
| D6 | Is there a second, typed, async API? | **Yes, last**: phase 7, after 1.0, over the same engine |
| D7 | Which SQLite build is used? | **tiko's `vendor/sqlite3` as it is.** FTS3 and R-Tree are not supported (section 4.3) |
| D8 | Licence | **Public domain** like the original, written as the Unlicense |
| D9 | What does `slPutFile` do without a position? | **Replaces the whole file** (section 3.5) |

---

## 3. The API

### 3.1 Rules for the translation

| PowerBASIC | tiko | Why |
| --- | --- | --- |
| `STRING` in | `byref as const string` | A `ustring` argument converts to UTF-8 automatically [ran] |
| `STRING` returned | `string` | A `string` holds any bytes, including NUL. Returning `ustring` would damage blobs and non-UTF-8 text [ran] |
| `LONG` | `int32` | Same size |
| `QUAD` | `int64` | Same size |
| `DWORD` handle | `uinteger` | A handle is 64 bits wide now |
| `STRING ()` | `name( ) as string` | Two-dimensional resizing works through a parameter [ran] |
| `OPTIONAL` in | default value | |
| `OPTIONAL` out | overload | `slConnect`, `slPushDatabase` and `slPushSet` each get two forms [ran] |

- There are 52 routines. 51 were generated as tiko stubs with these rules, and compile together with
  ported-style calls [ran]. The other, `slGetDatabaseAndFileNames`, takes no parameters.
- The original's three APIs (`sl*`, `sls*`, `slu*`) become one. `sls*` and `slu*` existed so that
  other languages could call the DLL.
- `$NUL`, `$BS` and `$VT` are provided as `slNUL`, `slBS` and `slVT`. `slNUL` is a function, since tiko
  drops the zero byte of a constant; it is written the same way.
- `%SQLitening_…` and `%SQLite_…` constants keep their names without the `%`. The SQLite binding
  defines the same names as macros, so the public module must not import the binding. The engine
  lives in its own module, and this split works [ran].

### 3.2 Routines

Square brackets mark optional parameters. "out" marks parameters written by the call.

**Connection and database**

| Routine | Returns |
| --- | --- |
| `slConnect( [server, port, mods, out outData] )` | int32 |
| `slDisconnect( )` | |
| `slOpen( [fileName, mods] )` | int32 |
| `slClose( )` | |
| `slAttach( fileName, asName, [mods] )` | int32 |
| `slCopyDatabase( destination, [mods, database] )` | int32 |
| `slIsOpen( )` | int32 |
| `slGetHandle( [mods, set] )` | uinteger |
| `slSetProcessMods( mods )` | |
| `slPushDatabase( [out save] )`, `slPopDatabase( [save] )` | |

**Running SQL**

| Routine | Returns |
| --- | --- |
| `slExe( statement, [mods] )` | int32 |
| `slExeBind( statement, bindDats, [mods] )` | int32 |
| `slSel( statement, [set, mods] )` | int32 |
| `slSelBind( statement, bindDats, [set, mods] )` | int32 |
| `slSelAry( statement, out array( ), [mods] )` | int32 |
| `slSelStr( statement, [mods] )` | string |
| `slGetChangeCount( [mods] )` | int32 |
| `slGetInsertID( )` | int64 |

**Rows and fields**

| Routine | Returns |
| --- | --- |
| `slGetRow( [set, mods] )` | int32 |
| `slF( column, [set] )`, `slFN( name, [set] )` | string |
| `slFX( column, [mods, set] )`, `slFNX( name, [mods, set] )` | string |
| `slIsFieldNull( column, [set] )` | int32 |
| `slGetColumnCount( [set] )`, `slGetColumnNumber( name, [set] )` | int32 |
| `slGetColumnName( [column, set] )` | string |
| `slCloseSet( [set] )` | |
| `slGetUnusedSetNumber( )`, `slIsSetNumberValid( [set] )` | int32 |
| `slPushSet( [set, out save] )`, `slPopSet( [set, save] )` | |

**Building and converting**

| Routine | Returns |
| --- | --- |
| `slBuildBindDat( data, [mods] )` | string |
| `slBuildInsertOrUpdate( table, values, [columns, where] )` | string |
| `slConvertDat( data, [mods] )` | string |

**Information**

| Routine | Returns |
| --- | --- |
| `slGetError( )` | string |
| `slGetErrorNumber( )` | int32 |
| `slGetStatus( request )` | string |
| `slGetTableNames( [database] )`, `slGetTableColumnNames( table )` | string |
| `slGetFieldDataTypes( statement )`, `slGetDatabaseAndFileNames( )` | string |
| `slIsTableNameValid( table, [database] )`, `slIsDatabaseNameValid( [database] )` | int32 |
| `slIsColumnNameValid( name, [set] )`, `slIsColumnNumberValid( column, [set] )` | int32 |

**Server features**

| Routine | Returns |
| --- | --- |
| `slSetRelNamedLocks( names, [mods, statement, set, selMods] )` | int32 |
| `slGetFile( fileName, out data, [mods] )`, `slPutFile( fileName, data, [mods] )` | int32 |
| `slRunProc( name, parm1, parm2, parm3, parm4, [mods] )` (all four parameters in and out) | int32 |
| `slKill( connectionNumber )` | int32 |

`slGetFile` and `slPutFile` also keep their special forms: INI sections and entries, reading or writing
part of a file, and the `:LogNote:` name that writes to the server log.

`AuxRutsA`, the separate encryption and compression entry point, is also kept.

### 3.3 Additions

Only what the old API has no place for. Programs that do not call these behave as before.

| Routine | Purpose |
| --- | --- |
| `slSetCredentials( user, password, [certificateFile] )` | Login for every later `slConnect` of the program, in all its threads. `certificateFile` trusts a private certificate |
| ModChar `I` for `slConnect` | Connect to another computer without encryption, for a server with `insecure = true` |
| ModChar `S` for `slConnect` | Encrypt on this computer too, for example through a tunnel or a container |
| `slOnError( handler )` | Called in place of the message box when an error would be shown |
| ModChar `A` for `slConvertDat` and `slBuildBindDat` | Encrypt in the stronger format (section 7.2) |

### 3.4 Behaviour that stays

Golden values were captured from the original DLL for many of these [ran]. They become the first tests.

- Error numbers -7 to -23, and positive SQLite codes.
- `slGetError` text: `-7 = No open database`, `1 = near "selec": syntax error`.
- `slOpen` turns foreign keys **on** unless `f` is given, and waits 10 seconds for a lock.
- Set 0 closes itself before reuse. Duplicate column names give -13 unless `D` is given.
- `C` on `slExe` gives -12 when no row changed.
- `slFN` ignores case. An empty result makes `slSelAry` return an array with bounds `0:-1`.
- `slSelStr` separates fields with character 8 and records with character 11.
- State belongs to the calling thread: each thread has its own connection, database and sets.

tiko has no `threadlocal` keyword [ran], so that state is held in an operating system thread slot
and freed when the thread ends. A program using tiko's `spawn` or async tasks must keep a series of
`sl*` calls on one thread, because a task may move between threads.

### 3.5 Behaviour that changes

Each of these goes in the migration guide.

| Change | Reason |
| --- | --- |
| Remote change counts above 32,767 are correct | The original sends them in 16 bits. After updating 131,072 rows it returned 0 [ran] |
| Remote `slExeBind` with several rows reports the first row that fails | The original returned 0 although the first row broke a primary key. Local mode returned 19 [ran] |
| `slPutFile` without a position replaces the whole file | Decision D9. Writing `abc` over `0123456789` left `abc3456789` in local mode, but `abc` in remote mode [ran], so only local mode changes. To overwrite only the start, pass position 1 |
| FTS3 and R-Tree tables do not work | Decision D7 (section 4.3) |
| `REAL` values read as text show up to 17 digits | A third is `0.33333333333333332` in SQLite 3.54.0 and was `0.333333333333333` in 3.7.13 [ran] |
| `slGetFile` refuses a database that is open in write-ahead mode | The copy could miss recent changes (section 5.5) |
| Decrypting with the wrong key gives -17, and uncompressing data that is not compressed gives -19 | The original returns rubbish and reports success [ran] |
| Table names are always checked and quoted in internal SQL | The original builds some internal SQL from client text [read] |
| `slSetProcessMods "L0"` and `"L1"` switch mode but load no DLL | Both modes are compiled in |
| `slGetError` after a success is always `0 = No error` | The original gives several texts, depending on the call before [ran] |
| Connection lists show the address the server sees | The original shows whatever the client sends [ran] |
| "Retry?" boxes appear only in programs with a window | Console programs and services return the error |
| `slOpen` with a handle that is not open gives -21 | The original crashes [ran] |
| `slGetTableColumnNames`, `slIsTableNameValid` and `slGetFieldDataTypes` leave the real error, or none | The original leaves -14, an invalid set number, even after a success [ran] |
| `slExeBind` with a `Vn` that does not fit the values gives -19 for the last, unfinished row | The original keeps the values of the row before in it |
| `slSelAry` needs an array declared `a( )`, not `a( any )` | In tiko `any` means exactly one dimension |
| On Linux a thread that opens a database needs a stack size in `threadcreate` | tiko's default is 16 KB and SQLite crashes with it [ran]. `slOpen` refuses less than 64 KB with -21 and says what to do |

### 3.6 Errors shown to the user (D4)

| Setting | Program with a window | Console program |
| --- | --- | --- |
| `e` (default) | message box, then exit with code 8 | print to stderr, then exit with code 8 |
| `E` or `E0` | return the error | return the error |
| `E1` | message box, then return | print to stderr, then return |
| `E2` | OK/Cancel box; Cancel exits | ask if a person is at the console, otherwise return |

The server never uses these paths. It always handles errors itself.

---

## 4. Structure

### 4.1 Modules

```
   ported program          new program
        |                       |
   sl* API                   sldb               typed and awaited: its own queue and client
        \                       /
         +----- session -------+        one interface, two implementations
         |                     |
   local engine          network client
         |                     |  TLS
         |               network server ---- legacy 1.70 listener
         |                     |
         +------ engine -------+
                   |
              SQLite 3.54.0
```

| Module | Contents |
| --- | --- |
| `sqlitening` | The `sl*` routines, ModChar parsing, per-thread state, error display |
| `sldb` | The typed API: rows, parameters, transactions, the queue of a database, an awaited client |
| `engine` | Databases, statements, statement cache, binding, row encoding, file access |
| `codec` | Compression, both encryption formats, BindDat, hexadecimal |
| `slerror` | The one failure type of these modules: a number and its text |
| `wire` | Protocol messages and framing, shared by client and server |
| `client` | Connecting, TLS, login, requests |
| `server` | Listeners, sessions, locks, permissions, admin, logging |
| `procs` | Loading libraries with Procs and exits, and the tables they exchange with their host |
| `migrate` | `check-db` and `convert-text` |

Local and remote mode sit behind one `Session` interface. The `sl*` layer does not know which it is
using. The server runs the same `engine` as local mode, so the two cannot drift apart.

### 4.2 tiko features used

| Feature | Where |
| --- | --- |
| `async` / `await`, `std/aio`, `async.RunLoops` | Server connections |
| `async.Offload` | SQL and file work, off the event loops |
| Async generators, `for each await`, awaitables of one's own, `derive fields` | `sldb` |
| `Result` from `std/outcome` | Every internal error. Only the `sl*` layer turns one into a number |
| Interfaces, generics, ownership and moves | `Session`; handles that close themselves; row buffers passed without copying |
| `std/net`, `std/tls` | Client and server transport |
| `std/config`, `std/logs`, `std/cli`, `std/json` | Settings, logs, command line, admin output |
| `vendor/sqlite3`, `vendor/compression` | Database and zlib |
| `tiko build`, `tiko test`, `tiko doc`, strict mode | Project tooling |

### 4.3 SQLite features (D7)

The project uses tiko's static `vendor/sqlite3` unchanged, so the server and clients are single files
with no DLL beside them.

The original's SQLite also had full-text search (FTS3) and R-Tree. tiko's static library has neither,
and creating an FTS3, FTS4, FTS5 or R-Tree table fails [ran]. **These features are dropped.** A
database made by the original DLL with both kinds of table was opened with tiko's SQLite [ran]:

- It opens, and its ordinary tables work.
- Statements that use an FTS3 or R-Tree table fail with `no such module: fts3` or `no such module: rtree`.
- An insert into an ordinary table also fails if its trigger writes to such a table.
- `pragma integrity_check` reports nothing wrong, so `check-db` must look for these tables itself.

`check-db` lists the affected tables and triggers, so the owner finds out before switching.

The original's build also had column metadata enabled. Its source never calls those functions [read], so
no routine is affected.

### 4.4 Package layout

One package holds all the modules and the server program. This was built and run [ran]:

```
sqlitening/
    tiko.toml               one package, with the server as a build target
    sqlitening/             the public sl* module
    engine/  codec/  wire/  client/  server/
    main/                   the sqlitening program
```

- A program lists the package under `[dependencies]` and imports `sqlitening/sqlitening`.
- A plain `#import "sqlitening"` looks for source in the package's top folder, whose name must match the
  module [ran]. The package store names that folder by version [read], so the short form cannot work.
- SQLite's own names do not leak into the program that imports the package [ran].

---

## 5. Server

### 5.1 Handling connections

- A few event loops own all sockets. An idle connection costs memory, not a thread.
- Each request runs as **one job** on the worker pool, and its connection waits for the result. A
  connection has one job at a time, so its database handle is never used by two threads at once.
- A hop to the pool and back takes about **9.5 µs**. A cached single-row lookup takes about 0.15 µs
  [ran]. So the server never hops per row: one job fills a whole chunk.
- The pool is limited to 256 threads [read]. The server does not set a lower limit of its own yet.
- When a client disconnects or a time limit passes, `sqlite3_interrupt` stops the running query.

### 5.2 Waiting for a locked database

A worker thread must not sit waiting for a lock, or enough waiting clients could block everyone,
including the client that holds the lock. So:

1. SQLite's own wait time is set to zero on the server.
2. A statement that returns "busy" gives its worker back.
3. The connection waits without a thread, with growing delays, and tries again until its timeout.
4. Statements in one `slExe` run one at a time, so only the blocked one is repeated.
5. `B` on `slSel` starts again from the `Begin`, as documented for the original.
6. Cases where waiting cannot help (`SQLITE_BUSY_SNAPSHOT`) fail at once.

### 5.3 Returning rows

The original sends the first chunk at once. It then writes the rest to a temporary file while holding a
lock shared by **all** connections. With a result of about 117 MB [ran]:

| Request | Idle | While another client's result is written |
| --- | --- | --- |
| Small select | 15 ms | 11 ms |
| New connection | 15.5 ms | 1,252 ms |
| Second chunk of the large result | | 1,293 ms |

Reading the result to the end does have one benefit: a slow client does not keep the database locked.

The new server keeps that benefit and removes the cost:

- The first chunk is sent as soon as it is full.
- The worker keeps reading ahead into memory, up to a limit per connection.
- Past that limit it uses that connection's own temporary file, with no shared lock.
- The database is released when the query finishes, however slowly the client reads.

### 5.4 Speed

The original measured on this machine, against the new targets:

| Measure, server and client on one machine | Original [ran] | Target | Windows [ran] | Linux [ran] |
| --- | --- | --- | --- | --- |
| Single-row `slSel` and `slGetRow`, remote | 18 ms | under 0.25 ms | 0.076 ms | 0.14 ms |
| The same in local mode | 0.09 ms | no slower | not measured again | |
| 100,000 rows of 5 columns, remote | 0.36 s | under 0.15 s | 0.06 to 0.07 s | 0.05 s |
| The same in local mode, 3 columns | 0.038 s | no slower | 0.021 s | |
| Requests per second, 1 connection, without the client's delays | 63 | 4,000 | 13,000 | 6,800 |
| Requests per second, 20 connections, without the client's delays | 259 | 20,000 | 24,000 | 39,000 |
| 1,000 idle connections | not measured | under 100 MB | 88 MB | not measured |

The delay is waiting, not work. The client sleeps 15 ms before it collects a reply, and the server
sleeps between checks for the next request. The server alone takes 15.7 ms per request, so unmodified
programs on the new server lose the server's share but keep the client's. They will gain little on
single requests. Ported programs gain the full amount.

The Linux figures are from WSL on the same machine. Each connection also caches prepared statements (64 by default).

### 5.5 Database settings

- Databases **created** by the new server use write-ahead logging, so readers and a writer do not
  block each other.
- Existing databases keep the mode they have. The setting is stored in the file, and other programs
  may be using it. An admin command converts them.
- `slGetFile` refuses a database that is open in this mode, because recent changes may be in a second file.
  `slCopyDatabase`, which uses SQLite's backup function, is the right call.

### 5.6 Files and permissions

- Files ending in `-wal`, `-shm` and `-journal` are refused: they hold a database's data, but no rule names them.
- All paths stay below one data folder. The original rejects `:`, `..` and a leading `\`. The new
  check resolves the full path first, so links and Linux paths are covered too.
- The per-file password table (FACT) keeps its rules: `*`, `!`, blank, `%` for read-only and `>` for
  procs. `slPutFile` still works only on listed files.
- The server's settings, key and account files are kept outside the data folder, so no client can read them.
- `ATTACH` inside SQL is stopped by SQLite's own authorizer, not by searching the text. This caught
  an `ATTACH` hidden behind a comment, and `VACUUM INTO` as well [ran].
- `load_extension` is off unless the administrator names the allowed libraries. The original enables
  it for every client [read].

### 5.7 Named locks

Same rules and waiting behaviour, held in memory rather than in SQL tables. Waiting clients are
served in order. A connection's locks are released when it ends, for any reason.

### 5.8 Procs and exits

- `slRunProc` calls a 64-bit library (`.dll` or `.so`), written in tiko. PowerBASIC Proc and exit DLLs must be
  ported. [API.md](API.md#procs) describes how a library looks.
- The naming stays: one letter for the library, then the entry name.
- Exits stay: connect, disconnect, access, open, start, stop.
- Libraries must be listed in the settings file. They run inside the server, so a crash in one stops
  it. The guide says this plainly.
- A library exports one function, which exchanges two tables of functions with its host. tiko exports only what is
  in a library's main file [ran], so every library has the same three lines for it.
- A library uses the host's SQLite through such a table (`engine/api.tiko`). Two copies of SQLite in one process
  would lose each other's locks on Linux.
- Libraries are never unloaded, because SQL functions they added may still be in use.
- While a Proc has a client's database, SQLite itself waits for locks there, on a worker thread.

### 5.9 Settings

`sqlitening.toml`, written by `sqlitening init`. File names are relative to its folder.

```toml
[server]
address = "127.0.0.1"
port = 51235
data = "data"
createDatabases = false
maxConnections = 0          # 0 = no limit
idleMinutes = 30                # 0 or -1: no limit
chunkKB = 500
loginAlways = false         # ask for a login on this computer too
insecure = false            # allow the network without encryption

[tls]                       # only for other names than these
certificate = "server.pem"
key = "server.key"

[log]
file = "logs/sqlitening.log"
maxKB = 1000
keep = 5
connections = true
invalidMessages = false

[files]
"orders.db3" = { passwords = [ "secret" ], readOnly = [ "viewer" ] }

[legacy]                    # the 1.70 protocol
enabled = false
address = "127.0.0.1"
port = 51234
allow = [ ]                 # such as [ "192.168.1.7", "10.0.0.0/24" ]; this computer always may

[procs]                     # libraries for slRunProc
A = "SQLiteningProcsA.dll"

[procRules]
"AEntry1" = [ "secret" ]

[exits]
library = "SQLiteningServerExits.dll"
```

A name that is not known is an error. Users are in `accounts.toml`, which `sqlitening user` writes.

`sqlitening import-config SQLiteningServer.cfg` converts an existing settings file, including the
password table.

**Ports.** The new protocol uses 51235, and the old one keeps 51234. Unmodified programs then need no
change. A ported program that passes 51234 explicitly must change it, and the error message will say so.

### 5.10 Running and administering

One program, `sqlitening`:

| Command | Purpose |
| --- | --- |
| `serve` | Run in the console |
| `init` | Write a settings file with every setting explained |
| `service install`, `remove`, `start`, `stop` | Windows service, or a systemd unit on Linux. It runs under an account of its own that reads the server's files and writes only the data and log folders |
| `user add`, `remove`, `list` | Accounts |
| `cert create` | Make a private certificate |
| `status`, `connections`, `locks`, `kill`, `reload` | Manage a running server. `--json` for scripts |
| `import-config` | Convert the settings of 1.70 |
| `check-db`, `convert-text` | Look for what keeps a 1.70 database from working; show or convert texts that are not UTF-8 (section 8.3) |

`cert create` is needed because tiko's TLS module cannot make certificates [read]. One small routine
builds the certificate itself. The key and signature come from Windows CNG, or OpenSSL on Linux.
Certificates made this way on both systems pass OpenSSL's checks and work with tiko's TLS [ran].

---

## 6. Network protocol

The new protocol shares nothing with the original's.

- **Header**, 16 bytes, little-endian: length (uint32), message type (uint16), flags (uint16),
  request number (uint32), reserved (uint32).
- **Hello**: both sides send the protocol versions they support and pick the highest in common. The
  original demands the same version on both sides, so every upgrade must happen at once.
- **Login** follows when the answer to the hello asks for it, and nothing else is accepted before it,
  including admin requests. Both must be done within 10 s, in messages of at most 4,096 bytes.
- **One port** takes both kinds of connection. The first bytes show whether a client begins with TLS. A
  client uses TLS for every address but its own computer's, and never falls back to clear text.
- **Rows** are sent as each value's length and its bytes as text, because the `sl*` calls give text. NULL
  is distinct from empty.
- **Version 2** adds what the typed API needs: rows and parameters whose values carry their type, with
  numbers in binary (`engine/values.tiko`); the count of changes in the answer; and a message that
  interrupts the request being carried out. A server takes versions 1 and 2. The `sl*` client needs only 1.
- **Memory addresses never go over the network**, as they do in the original [ran]. Messages name a
  database by a random 63-bit number. In remote mode `slGetHandle` returns it, and `slOpen` accepts it
  from another connection, as before: knowing the number is the right to use the database.
- **Compression** is used only above a size limit, and only when it makes the message smaller.
- **Writes** repeat until everything is sent. On Windows, one TLS write sends at most 16,384 bytes and
  reports how many [ran].
- **Limits** on message size are checked before memory is reserved.
- A `Begin` and a first select share one round trip. `slOpen` has its own.
- If a connection drops, the call returns -18. It does not reconnect silently, because the open
  transaction and the locks are gone.

---

## 7. Security

### 7.1 Connections (D2)

| Situation | Requirement |
| --- | --- |
| Same machine (`127.0.0.1`) | none, and the rights of an administrator. `loginAlways = true` asks for a login here too |
| Network address | TLS and at least one user account, or the server refuses to start |
| Network address with `insecure = true` | allowed, with a warning in the log at every start. Without accounts every client is a `writer`; with them a login is still needed |
| Legacy listener | off by default. Limited by address list. No encryption is possible |

- A private certificate is trusted by giving clients a copy of it. Ten cases between Windows and Linux,
  with the server on each side, all behaved correctly [ran]: matching certificates connect with TLS 1.3 in
  7 to 37 ms, and a missing certificate, a different one, or a wrong host name is refused.
- Passwords are stored as salted PBKDF2-SHA-256 hashes, computed by the operating system's library.
  600,000 rounds take about 90 ms on both systems [ran].
- Users have a role: `reader`, `writer` or `admin`. A reader can open, read and download, and change
  nothing. Listing and killing connections needs `admin`. The
  original lets a client that never logged in list all users and disconnect any of them [ran].
- After three failed logins for a user an address waits for that user: 0.25 s, doubling to 8 s. After twenty for
  any users it waits for all that have not logged in from it lately. An unknown user takes as long to
  refuse as a wrong password. A correct password is remembered in memory as a salted hash, so connecting
  again does not cost the 90 ms.
- `reload` ends the connections of users who were removed or changed. Settings with a mistake are refused,
  and the server keeps the ones it has.
- The key and the accounts file are readable only by their owner and administrators, and the server refuses
  to use them from inside the data folder.
- The legacy listener refuses admin requests, so `slKill` from an old program returns -8.

### 7.2 Encrypted fields (D3)

The original's format is AES in ECB mode with no integrity check. OpenSSL and zlib reproduce its
output exactly [ran], so nothing about it is uncertain. It has two weaknesses: equal values encrypt to
equal bytes, and tampering goes unnoticed.

The first weakness is also a feature people may rely on. `Where Code = <encrypted value>` works only
because equal values match. So:

| ModChar | Writes | Read by 1.70 | Searchable |
| --- | --- | --- | --- |
| `N` (unchanged) | original format | yes | yes |
| `A` (new) | AES-GCM with a random nonce and an 8-byte marker | no | no |
| `D` (unchanged) | reads both, using the marker | | |

A field with the new marker that fails its integrity check returns -17. It is never retried as the old
format.

All encryption comes from the operating system (Windows CNG) or OpenSSL. None is written here. AES-GCM
and PBKDF2 gave the published test values on both systems, and an altered message was refused [ran]. On Linux
that needs OpenSSL 3 at run time, which tiko's TLS already needs.

---

## 8. Migration

### 8.1 Keeping a PowerBASIC program (D1)

1. Install the new server and run `import-config`.
2. Set `enabled = true` under `[legacy]`. For a network also set its address, and list the allowed addresses.
3. Stop the old service and start the new one on port 51234.

The legacy listener answers what a 1.70 client can ask: selects, statements, binds, files, locks and
status, and Procs that were ported. Appendix C describes the protocol, and
[SERVER.md](SERVER.md) what differs for these programs. Section 9, phase 5 has the comparison.

Programs using clients older than 1.70 must first update to 1.70, as the original already requires.

### 8.2 Porting a program to tiko

| Step | Notes |
| --- | --- |
| `#INCLUDE "SQLitening.inc"` → `#import "sqlitening/sqlitening"` and `using sqlitening` | A dependency is always imported as package, then module (section 4.4) |
| `$BS`, `$VT`, `$NUL` → `slBS`, `slVT`, `slNUL` | |
| `%SQLitening_…` → the same name without `%` | |
| Join strings with `&` | |
| The rest of the program | Ordinary PowerBASIC to tiko work, outside this project |

The four original examples (A to D) are ported in `examples`. [MIGRATING.md](MIGRATING.md) is the guide for users.

### 8.3 Existing databases

- SQLite 3.54.0 opens files made by 3.7.13. `check-db` runs an integrity check and lists anything that
  needs attention, including FTS3 and R-Tree tables, which no longer work (section 4.3).
- **Text encoding is the main risk.** PowerBASIC strings are usually Windows ANSI, and SQLite stores
  whatever bytes it receives. A name stored as ANSI is not valid UTF-8. `slF` returns it unchanged, but
  converting it to `ustring` replaces each accented letter with `�` [ran].
- `convert-text` finds such columns, shows samples, and converts a **copy** of the database. It must not
  run while old programs still use the database, since they expect ANSI.
- It leaves a column alone when any of its values looks like binary data: encrypted values stored as text may
  look like ANSI text one by one.

---

## 9. Implementation plan

Each phase ends with something that works and can be reviewed. Later phases do not start until the
"done when" line is met.

### Phase 0: settle the unknowns

| Item | Result |
| --- | --- |
| Original in remote mode: behaviour, speed, protocol | Done: sections 3.5, 5.3, 5.4 and appendix C |
| TLS with private certificates, Windows and Linux | Done: section 7.1 |
| Certificates, AES-GCM and password hashing from system libraries | Done: sections 5.10, 7.1 and 7.2 |
| One package with several modules | Done: section 4.4. The publishing check still needs the real GitHub address |
| Create the repository: Unlicense, `.gitignore`, `.gitattributes`, `tiko.toml` | Done |

Not covered: the original's server exits, procs and named-lock waiting, the shipped server program
itself, and connections between two physical machines.

### Phase 1: engine and codecs

`engine` and `codec`, tested directly.

*Done when:* golden values from the original match for encryption, compression and BindDat.

**Done.** `tiko test` passes 33 tests on Windows and on Linux x86-64 [ran].

- `tests/golden/codec.txt` holds 80 conversions recorded from the original DLL, and `codec.bas` beside it
  records them again. 75 match, including the errors and every compressed byte. The other five are damaged
  or wrongly keyed values: the original returns rubbish as a success, the new codec returns -17 or -19.
- `slerror` was added as a module of its own, because both `engine` and `codec` need it.
- `ATTACH` and `VACUUM INTO` in SQL can be refused with -15. Phase 2 made that a setting for the server
  only, because 1.70 allows them in local mode [ran].
- Column names and counts are certain only after the first row is asked for. SQLite may compile a cached
  `select *` again at that point, so the server must send names after its first step, not before. Phase 2
  empties the cache when the same connection changes the schema; another connection still can.
- Measured on Windows, in memory: a cached single-row lookup 0.53 µs, uncached 2.2 µs; 100,000 rows of
  three columns into chunks and out again 64 ms; both encryptions about 2,500 MB/s.

### Phase 2: `sl*` in local mode

All routines, ModChars, error handling, per-thread state. Examples A to D ported.

*Done when:* the same script of calls gives the same results from the original DLL and the new package,
except for the differences in section 3.5. **This is the first usable release.**

**Done.** `tiko test` passes 47 tests on Windows (debug and release) and on Linux x86-64 [ran].

- `tests/golden/calls.txt` has 439 calls; `calls.bas` ran them with the original DLL and `calls.out` holds
  the results. 416 give the same result and error. The other 23 are listed with reasons in `calls.diff`:
  most are newer SQLite wording or the real error in place of -14. Texts after a success are not compared.
- The script runs on a thread and its folder is then deleted, which on Windows also shows that a thread's
  databases are closed when it ends.
- The examples are console programs in `examples`. Example A makes its own table, and reads it through a
  server when given one's address.
- Measured on Windows: 100,000 rows read through `slSel` and `slGetRow` in 21 ms; 300,000 inserts into three
  files in 0.84 s with three threads and 1.5 s with none.
- Not tested: the message and retry boxes of programs with a window, answering the `E2` question, macOS.

### Phase 3: server and network client

Protocol, event loops, worker pool, lock waiting, row streaming, named locks, files, permissions.

*Done when:* the phase 2 script passes unchanged in remote mode, and the targets in section 5.4 are
met or revised with measurements.

**Done.** `tiko test` passes 68 tests on Windows (debug and release) and on Linux x86-64 [ran].

- The 439 calls run again through a server. 425 give the local result. The other 14 are listed with
  reasons in `tests/golden/remote.diff`: `ATTACH` in SQL is refused, `slGetStatus` has something to tell,
  and `pragma busy_timeout` is 0 because the server waits instead of SQLite.
- All targets of section 5.4 are met. A Windows client also ran against a Linux server.
- Tested: waiting for locks and giving up, rows kept in the temporary file, a database released before its
  rows are read, named locks in order, file rules, path escapes, junk before and after the hello, a client
  that leaves during a query, one that never reads, connections ended by others.
- Under load, 20 clients writing, reading, locking and reconnecting for 15 s, twice: every row and count was
  right, nothing failed, and the server's memory did not grow.
- `sqlitening serve` runs the server in a console. Its settings are options on the command line for now.
- `session.tiko` in the `sqlitening` module is the one place that knows whether a database is here or at a
  server.
- On Windows a connection with a time limit takes about 8 ms longer [ran], so there is no limit for the same
  machine. Connections over a network have that delay.
- Not tested: two physical machines, more than 50 busy clients, a run of hours, Ctrl+C on Windows, macOS.

### Phase 4: security and operation

TLS, accounts, roles, settings, `import-config`, Windows service, systemd, admin commands, logs.

*Done when:* a server can be installed on clean Windows and Linux machines from the written guide alone.

**Built; the last condition is still open.** The guide is [SERVER.md](SERVER.md), but nobody has followed it
on a clean machine. `tiko test` passes 82 tests on Windows
(debug and release) and on Linux x86-64 [ran].

- The commands were run by hand on Windows against a running server: settings, certificate, users, status,
  connections, locks, reload, and the import of the original's own settings file. On Linux: settings,
  certificate, users and the unit, which `systemd-analyze verify` accepts [ran].
- A Windows client reached a Linux server (WSL) over TLS. It was refused without a login, without the
  certificate, and without encryption [ran].
- What TLS costs, on one Windows machine [ran]:

| | Plain | TLS and login |
| --- | --- | --- |
| Single-row select | 0.084 ms | 0.100 ms |
| 100,000 rows | 59 ms | 62 ms |
| Connect | 0.5 ms | 10 ms |
| Requests/s, 20 clients | 38,000 | 27,000 |

- 20 clients writing, reading, locking and reconnecting over TLS for 15 s, twice: every count was right,
  nothing failed, and memory stayed at about 85 MB.
- As a Windows service, with `tests/service_windows.ps1` [ran]: installed under its own account and started in
  0.5 s; TLS with the certificate's key, also after a new certificate and `reload`; ending a connection;
  started again after a crash; stopped; removed while running; a mistake in the settings and a port in use,
  each with the reason in the event log. Users of the computer can not read the key, and the service can not change its program.
- After `service remove` the profile that Windows made for the account stays, and Windows keeps it in use for
  a while [ran].
- As a systemd service, with `tests/service_linux.sh` on Ubuntu 22.04 in WSL [ran]: the same as on Windows, and a
  Proc from a library. The reasons for a failed start are in the journal. Not tested there: a restart of the computer.
- Not tested: two physical machines; memory of many idle TLS connections; Ctrl+C on Windows; macOS.

### Phase 5: legacy protocol (D1)

*Done when:* the original example programs, unmodified, run against the new server and give the same
results as against the original server.

**Built 2026-12-28.** `server/legacy.tiko` turns each old request into the new one that does the same, so
both kinds of client share the rules for files, waiting and reading ahead. Results [ran]:

- **The four original examples** ran unmodified on both servers. Texts and databases are the same, but for
  one thing: example C selects a column that its `Group By` leaves open, and SQLite 3.54.0 takes it from
  another row than 3.7.13. Plain SQLite does so without any server.
- **The 439 calls** of `calls.txt`, through the original DLLs, give the same on both servers except for those
  in `tests/golden/legacy.diff`: newer SQLite wording, and errors of the original that are not repeated.
- **Speed** with the original DLLs, all on one machine: 100,000 rows in 0.21 s (original server 0.36 s). A
  single-row select stays at 18 ms, because the old DLL waits that long itself.
- **Load:** 20 clients for 20 seconds, 18,059 requests with inserts, locks and sets given up halfway.
  Every total was exact.
- **Network:** the original DLL on Windows used the server in WSL, with settings from `import-config`. It was
  refused until its address was in `allow` and `sqlitening reload` had run.

Choices:

- A client that sends nothing for three minutes is dropped, as in the original. The old DLL gives a sign of
  life every two minutes, which does not count as using the connection.
- The old client does not tell the server when it closes a set. A set ends when its number is used again, or
  with its database.
- All these clients have the role `writer`, on this computer too.
- Names of files that are not UTF-8 are read as code page 1252.

Not tested: two physical machines, clients on Windows versions before 11.

### Phase 6: procs, exits, migration tools, documentation

Includes the API reference, migration guide and server guide. *Done when:* version 1.0 is ready.

**Built 2026-12-28.** `tiko test` passes 103 tests on Windows (debug and
release) and on Linux x86-64 [ran].

- **The original's samples**, SQLiteningProcsA and B, are ported. An unmodified PowerBASIC program called both the
  original server with the original DLLs and the new one with the ports [ran]. Results, errors and passwords are
  the same, down to 477,000 characters from one call. Two things differ: when a Proc is refused, the original
  clears the program's four parameters and the new server leaves them; and `MyF2` no longer shows a memory address.
- **Exits:** the original's sample is ported, and all six kinds were called by the running server [ran].
- **Wrong libraries**, such as the old 32-bit ones, are named in the log and the server does not start [ran].
- **Speed:** calling a Proc and coming back takes 0.11 ms on one Windows machine [ran].
- **Load:** 20 clients called Procs that write, for 12 seconds. All 1,075 calls and every row were right [ran].
- **`check-db`** names the FTS3 and R-Tree tables of a database made by the original DLL, and the trigger that
  writes to one. **`convert-text`** was tried on databases made for the tests and the original's examples [ran].
- **`import-config`** converts the passwords of Procs too.
- [API.md](API.md), [MIGRATING.md](MIGRATING.md) and [SERVER.md](SERVER.md) are written.

The author decided on 2026-12-28 that version 1.0 does not wait for the rest of [CHECK-1.0.md](CHECK-1.0.md). So these
are not tested: the guides on clean machines, a server on a physical Linux computer, a database and a PowerBASIC program
that are in real use. Two physical computers were tested with a Mac, as phase 7 tells. Also not
tested: a library as part of the Windows service.

### Phase 7: typed async API (D6)

Connections, statements and rows as objects, with typed columns and `await`. [TYPED.md](TYPED.md) is the guide.

**Built 2026-12-28**, before 1.0 is released, at the author's wish. `tiko test` passes 109 tests on Windows (debug
and release) and on Linux x86-64 [ran]. The typed API's own checks run three times: on a file, at a server, and at
one with encryption and a login.

- **One `Database` for both.** `OpenDatabase` takes a path, and `Options.Server` when it is at a server.
- **A queue per database.** One task carries out what the others ask, in order. SQL runs on the thread pool; the
  network client is awaited and uses no thread of its own. A wait for a locked database holds no thread either.
- **A transaction is an object** that keeps other tasks out and rolls back when it goes. So a cancelled task can
  leave nothing half done.
- **Cancelling** interrupts the statement, here or at the server, unless another query is half read: SQLite
  interrupts all statements of a connection together.
- **Under load:** 15 tasks on 5 databases were started and cancelled at random for 12 seconds, about 4,800 tasks,
  on files and at a server, on both systems. Every transaction was whole, and nothing stayed locked [ran]. This
  found two faults, now fixed and in the tests: a task cancelled in the moment after its transaction began left it
  open, and a cancel message could make the client wait in a busy loop.
- **Memory** of client and server stays level over 40,000 to 140,000 requests of each kind, on Windows [ran].

| One machine, `-O2` [ran] | File, Windows | Server, Windows | File, Linux (WSL) | Server, Linux (WSL) |
| --- | --- | --- | --- | --- |
| One row by its key | 0.05 ms | 0.07 ms | 0.06 ms | 0.13 ms |
| Walk over 100,000 rows of 4 columns | 68 to 81 ms | 49 to 54 ms | 50 ms | 36 ms |
| Insert 100,000 rows with `ExecMany` | 0.11 s | 0.14 s | 0.09 s | 0.11 s |
| Selects per second, 20 databases in one thread | 55,000 | 48,000 | 70,000 | 44,000 |

Named locks, files, Procs and column encryption have no typed calls.

**A client on another computer.** `tests/network_mac.sh` runs a server on Windows and the clients on a Mac:
`tests/networkcheck.tiko`, and `tests/networkload.tiko` with ten threads of `sl*` calls and ten typed tasks. It ran
through an ssh tunnel and then directly over the network, with TLS and a login [ran]. The direct way needs a rule in the
Windows firewall. The clients compile on macOS unchanged.

- It found a fault that one machine never showed: a cancel message that came together with its request, or just
  before the statement ran, had no effect. The statement went on for ever, and the client gave up after 30 s. The
  server now remembers such a message and repeats the interrupt until the request ends; so does the typed API on
  files. `tests/server_test.tiko` sends both messages in one piece.
- After that, 20 clients directly for 30 s: 6,160 requests, and every total was right. A stopped server was noticed at
  the next request.
- The times were those of the network, which had a round trip of 32 to 168 ms by `ping`: 10.5 ms for a small select,
  0.24 s for 100,000 rows.

**A server on a Mac.** `tests/network_macserver.sh` runs the server on a Mac (Apple silicon) and the same clients on
Windows. It passed directly over the network [ran]: refusals, `sl*` and typed calls, a Proc, 20 clients for 30 s with
8,212 requests and every total right, and a stop with Ctrl+C's signal. `tiko test` passes its 109 tests on macOS too. On
the Mac alone a small select takes 0.17 ms and 100,000 rows 66 ms.

- D5 stands: macOS is not a platform of the first release. There is no service for it, and `sqlitening service` says so.
- It needs OpenSSL 3 from Homebrew for accounts, certificates and encrypted columns.
- Not tested: a server on macOS that loses its network, Macs with Intel processors.

**A cable pulled out.** `tests/network_cut.sh` cuts the network between two private networks on Linux, and
`tests/network_mac.sh ... cut` turns the WLAN of a Mac off for 75 seconds, with the server on Windows [ran].

- It found that the server never noticed. It kept the open transaction and the named locks of a client that was cut
  off until `idleMinutes`, 30 at first, and nobody else could write to that database. Now the system asks a client that
  has been quiet for 15 s for a sign of life, and the connection fails after 30 s without one (`server/lost.tiko`).
- `std/aio` has no call for this, so `server/lost.tiko` relies on how it lays out a socket. When a new tiko changes
  that, the server says at its first connection that it can not notice a loss, or the two tests above fail.
- A shorter loss does no harm: after 17 s the transaction went on and was committed [ran].

| After the cut [ran] | Linux to Linux | Mac to Windows |
| --- | --- | --- |
| Others can write, and set the lost client's named lock | 28 s | 27 s |
| The server has let go of all lost connections | 30 s | 30 s |
| A client that asks every second gets error -18 | 41 s | 19 s |
| A client in the middle of rows gets it | 30 s | 30 s |

---

## 10. Testing

| Kind | What it does |
| --- | --- |
| Comparison | One list of calls runs through the original DLL (a PowerBASIC program) and the new package. Results are compared as text |
| Golden files | Recorded original results, so everyday tests need no PowerBASIC |
| Protocol | Truncated, oversized and random messages. The server must refuse them and keep running |
| Concurrency | Many clients reading, writing, locking and disconnecting mid-query, followed by an integrity check |
| Security | Path escapes, requests before login, read-only passwords, role limits |
| Speed | A short benchmark, compared with the phase 0 baseline |

Tests use only databases they create themselves.

---

## 11. Risks

| Risk | Response |
| --- | --- |
| The legacy protocol has details the source does not make obvious | Settled in phases 5 and 6 |
| tiko is before 1.0 and may change | Pin the compiler version. Report problems upstream |
| A user's database depends on FTS3 or R-Tree | `check-db` reports it. The migration guide says so at the start |
| Users rely on behaviour nobody wrote down | Comparison tests, and an early local-mode release for feedback |
| A proc library crashes the server | Only listed libraries load. A separate process is possible later |

---

## Appendix A: stored formats

**BindDat**, repeated per value: length of data plus one (uint32, little-endian), a type letter, the
data. Types: `B` blob, `T` text, `i` integer, `I` 64-bit integer, `D` double, `Z` null. Numbers are
stored as text.

| Input | Bytes |
| --- | --- |
| `abc`, `T` | `04000000 54 616263` |
| `12`, `i` | `03000000 69 3132` |
| null, `Z` | `01000000 5A` |

**Encryption**: AES-ECB, PKCS#7 padding, key of 16, 24 or 32 raw bytes. With key `0123456789ABCDEF`,
`hello world` gives `FE06BA86F7520BEA8B80318E1A4CD76C`.

**Compression**: original length (uint32, little-endian), then a zlib stream.
`hello hello hello hello` gives `17000000 789CCB48CDC9C957C8402701680308B1`.

**Both**: compressed first, then encrypted.

## Appendix B: error numbers

| No. | Meaning | No. | Meaning |
| --- | --- | --- | --- |
| -7 | No open database | -16 | Cannot connect |
| -8 | Access denied | -17 | Invalid key, or not found |
| -9 | File does not exist | -18 | Send or receive error |
| -10 | File open, get or put error | -19 | Invalid string or request |
| -11 | Lock timeout | -20 | Error at server |
| -12 | No changed rows | -21 | Miscellaneous error |
| -13 | Invalid column name or number | -22 | Too many connections |
| -14 | Invalid set number | -23 | Version conflict |
| -15 | Attach is invalid | above 0 | SQLite's own code |

## Appendix C: the 1.70 network protocol

Captured between the original client and server, and replayed from a separate program [ran], except where
marked. All numbers are little-endian.

**Request**: total length (uint32), flags (uint8), request code (int16), value 1 (uint32), value 2
(uint32), data. The fixed part is 15 bytes.

**Reply**: total length (uint32), flags (uint8), result (int16), and then, only if there is something to
return, value 1 (uint32) and data. The shortest reply is 7 bytes.

**Flag 1** means compressed: original length (uint32), then a zlib stream. A request compresses its data
only [read]. A reply compresses everything after the flags, including the result.

**Connect** (16) sends `17000` as value 1, and `user`, `computer` and `address` separated by character 8.
The result was 0 both for success and for a wrong version, so value 1 decides: -1 for success, -23 for a
different version. The data is the
connection number as text.

**Open** (17) returns the database handle as value 1. Later requests send it as value 1.

**Select** (0) sends the set number as value 2, then the statement and the ModChars, each with a uint32
length in front. The reply holds:

1. length of the column names (uint32), then the names, separated by NUL
2. length of the chunk (uint32), then the rows
3. a uint32: 0 for the last chunk, otherwise the position of the next one

Each row is its length (uint32), then for each column a length byte and the value as text. 254 means NULL.
255 means that a uint32 length follows [read].

**Get chunk** (3) sends the handle, the set number and the position. Its result is -1 when it succeeds.

**Bind** (2) sends the number of values per row, then the statement length, the statement with a NUL, and
the BindDats.

**Admin** (23) sends 1 reload [read], 2 list, 3 kill or 4 versions as value 1. Kill sends the connection
number as data. The victim is disconnected the next time the server checks its connection.

**Before connecting**, any request other than connect or admin gets -18, and the server closes the
connection.

The client asks for the error text separately (request 6), which costs a second round trip.

**Other details** that phase 5 settled, all used by the original DLLs:

- **Named locks** (4) sends four texts with their lengths: names, ModChars, a select and its ModChars. If the
  locks are set and there is a select, the reply is that of the select.
- **Copy** (13) names two open databases, the second as value 2: the client opens the copy itself first.
- **Changes** (9, 10) come back in the 16 bits of the result.
- **Sign of life** (24) has only the first seven bytes, and no answer.
- **Opening `*` and a handle** uses the database of another connection.
