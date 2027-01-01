# The sl* calls

```
#import "sqlitening/sqlitening"
using sqlitening
```

Parameters in brackets may be left out. Names of calls and columns are found in any case. ModChars are
letters in one text, such as `"CE"`; upper and lower case are different letters.

- **Texts** are `string`: the bytes as they are stored. Assign one to a `ustring` to work with UTF-8 text.
- **Threads:** each thread has its own connection, open database and sets. A task that uses `await` may
  move to another thread, so keep a series of calls in one thread. On Linux give `threadcreate` a stack
  size, such as `threadcreate( @Work, p, 1000000 )`.
- **New programs** can use the [typed API](TYPED.md) instead, with `await`, or both together.
- **Separators:** `slNUL`, `slBS` and `slVT` are characters 0, 8 and 11.

## Errors

Most calls return 0, or an error number: positive from SQLite, negative from SQLitening (at the end of this page).
If a program does nothing about errors, a message appears and the program ends with code 8. These
ModChars change that, in one call or with `slSetProcessMods` for all:

| ModChar | A failing call |
| --- | --- |
| `e` | Shows the message and ends the program (the start setting) |
| `E` or `E0` | Returns its number |
| `E1` | Shows the message, then returns |
| `E2` | Asks whether to go on |

| Call | |
| --- | --- |
| `slGetErrorNumber( )` | The number of the last call; 0 after a success |
| `slGetError( )` | The same with its text, such as `-7 = No open database` |
| `slOnError( handler )` | Calls `handler( number, text, statement ) as boolean` in place of the message. `true` returns the number to the caller, `false` goes on to the message. `nullptr` takes it back |

`slF` and `slFN` with a wrong column or set always show the message and end the program.

## Connections

| Call | |
| --- | --- |
| `slSetCredentials( user, password, [certificateFile] )` | The login for every later `slConnect`, in all threads. The file is needed when the server made its own certificate |
| `slConnect( [server], [port], [mods], [outData] )` | Connects this thread. `""` is this computer, port 0 is 51235. `outData` gets the connection's number. Again to the same server it does nothing. To another server, or with another login, it gives -16 and nothing changes: call `slDisconnect` first |
| `slDisconnect( )` | Ends it, and closes what is open |

Without `slConnect` everything is local. ModChars of `slConnect`:

| ModChar | |
| --- | --- |
| `Tn` | Milliseconds to wait for the server |
| `I` | To another computer without encryption; the server must allow it |
| `S` | Encryption to this computer too |
| `u`, `c` | Do not send the user's, the computer's name |

## Databases

| Call | ModChars |
| --- | --- |
| `slOpen( [fileName], [mods] )` | `C` create, `R` read only, `Tn` milliseconds to wait for a lock (10000), `f` foreign keys off |
| `slClose( )` | |
| `slIsOpen( )` | |
| `slAttach( fileName, asName, [mods] )` | |
| `slCopyDatabase( destination, [mods], [dbName] )` | `Pn` pages at a time (-1 all), `Sn` milliseconds between, `A` open the copy and close this one, `a` open the copy and put this one aside |
| `slPushDatabase( [save] )`, `slPopDatabase( [save] )` | Put the open database aside, and take it back |
| `slGetHandle( [mods], [setNumber] )` | `D` the database, `S` a set. `slOpen( str( handle ) )` in another thread uses the same database |

If a server has a password for a file, it follows the name: `slOpen( "orders.db3" & slBS & "secret" )`.

## Changing data

| Call | |
| --- | --- |
| `slExe( statements, [mods] )` | Runs one or more statements. `C`: -12 when no row changed. `R`: releases named locks afterwards |
| `slExeBind( statement, bindDats, [mods] )` | Runs one with values for its `?`. `Vn`: once for every n values |
| `slBuildBindDat( data, [mods] )` | One such value. `B` blob (as without ModChars), `T` text, `i` 32-bit and `I` 64-bit integer, `D` floating point, `Z` null. With `B` or `T` also `C`, `N` and `A` as in `slConvertDat` |
| `slBuildInsertOrUpdate( table, values, [columns], [where] )` | The SQL for an insert, or with `where` for an update (`"*"` is every row). Values are separated by `slNUL`. Numbers, `?`, `Null` and a whole `'text'` with its inner quotes doubled go in as they are, other values in quotes; so `00123` is the number 123. One that ends with `slVT` is used as it is, whatever it is. For what people type use `slExeBind` |
| `slGetChangeCount( [mods] )` | Rows changed by the last statement. `T`: since the database was opened |
| `slGetInsertID( )` | The row number of the last insert |

```
slExeBind( "Insert into Parts values( ?, ? )", slBuildBindDat( "Tire", "T" ) & slBuildBindDat( "387.5", "D" ) )
```

## Reading data

A select fills a *set*. Set 0 is used when no number is given, and several can be open at once.

| Call | |
| --- | --- |
| `slSel( statement, [setNumber], [mods] )` | Starts a select |
| `slSelBind( statement, bindDats, [setNumber], [mods] )` | The same with values for its `?` |
| `slGetRow( [setNumber], [mods] )` | -1 while there is a row; otherwise 0, and the set is closed. `C` closes it in any case |
| `slF( column, [setNumber] )`, `slFN( columnName, [setNumber] )` | A field as text. Columns count from 1 |
| `slFX( column, [mods], [setNumber] )`, `slFNX( columnName, [mods], [setNumber] )` | A converted field |
| `slIsFieldNull( column, [setNumber] )` | |
| `slSelAry( statement, a( ), [mods] )` | All rows in an array `( 1 to columns, 0 to rows )`, with the names in row 0. Declare it as `dim as string a( )` |
| `slSelStr( statement, [mods] )` | All rows in one text: fields separated by `slBS`, rows by `slVT` |
| `slCloseSet( [setNumber] )` | |
| `slPushSet( [setNumber], [save] )`, `slPopSet( [setNumber], [save] )` | Put a set aside, and take it back |
| `slGetUnusedSetNumber( )`, `slIsSetNumberValid( [setNumber] )` | |

| ModChars | |
| --- | --- |
| `slSel`, `slSelBind` | `C` close the set first (always so for set 0), `D` allow two columns with one name, `Bn` begin a transaction first (0 deferred, 1 immediate, 2 exclusive), `R` release named locks, `Fn` thousands of bytes the server sends at first |
| `slFX`, `slFNX` | `D` decrypt, `U` uncompress, `N` null as `slNUL`. Dates and times: `t` without the time, `z` without it when it is zero, `d` without the date, `y` nothing when the time is zero |
| `slSelAry` | `c` no names, and rows from 1. `Qn` one dimension, with the columns separated by character n. `Bn`. And the letters of `slFX`, each with its columns: `D3,5U2` |
| `slSelStr` | `C` names as the first row. `Qf.r` other separators, as character numbers. The rest as `slSelAry` |

## Columns, tables and files of a database

| Call | |
| --- | --- |
| `slGetColumnCount( [setNumber] )` | |
| `slGetColumnName( [column], [setNumber] )` | Column 0 gives all names, separated by `slNUL` |
| `slGetColumnNumber( columnName, [setNumber] )` | |
| `slIsColumnNameValid( columnName, [setNumber] )`, `slIsColumnNumberValid( column, [setNumber] )` | |
| `slGetTableNames( [dbName] )`, `slGetTableColumnNames( table )` | Separated by `slNUL` |
| `slIsTableNameValid( table, [dbName] )`, `slIsDatabaseNameValid( [dbName] )` | |
| `slGetDatabaseAndFileNames( )` | `main|C:\data\a.db3`, and one for each attached database, separated by `slNUL` |
| `slGetFieldDataTypes( statement )` | A digit for each field, rows separated by commas: 1 integer, 2 floating point, 3 text, 4 blob, 5 null |

## Compression and encryption

`slSetProcessMods( "K" & key )` sets the key: 16, 24 or 32 characters, alone in its call.

`slConvertDat( data, [mods] )`: `C` compress, `N` encrypt, `A` encrypt in the stronger format, `D` decrypt
either, `U` uncompress, `X` give the result in hexadecimal.

- `N` is the format of version 1.70. Equal values look equal, which is what lets
  `Where Code = <encrypted value>` work. Changes to the stored bytes are not noticed.
- `A` hides equal values, and `D` notices changed bytes. Version 1.70 can not read it.

## The server

| Call | |
| --- | --- |
| `slSetRelNamedLocks( lockNames, [mods], [statement], [setNumber], [selMods] )` | Sets and releases named locks, all or none: `"+Stock" & slVT & "-Orders"`. `Tn` milliseconds to wait, `R` release all own locks first. Then does the select, if there is one |
| `slGetFile( fileName, data, [mods] )` | Reads a file in the server's data folder |
| `slPutFile( fileName, data, [mods] )` | Writes one. `C` create it, `T` end the file after the data, `D` delete it when it is then empty. The server must have a rule for the file |
| `slRunProc( name, parm1, parm2, parm3, parm4, [mods] )` | Runs a Proc: `"AEntry1"` is `Entry1` in library `A`. A password follows an `slBS`. The four parameters go in and come back. Returns the Proc's own result |
| `slKill( connection )` | Ends another connection; for administrators |
| `slGetStatus( request )` | 1 named locks, 2 connections, 3 flags, 4 whether the server answers, 5 seconds since the last message, 6 versions |

The file name in `slGetFile` and `slPutFile` may say more:

| | |
| --- | --- |
| `name & slBS & password` | |
| `name & slBS & password & slBS & "156,487"` | Read 487 bytes from position 156 (the first is 1). For writing only the position; -1 adds to the end. Without a password two `slBS` are needed |
| `name & slVT & section & slBS & entry` | One value in an INI file. Without an entry: the names of all in the section; without a section too: the names of the sections. Writing an empty value removes the entry, and without an entry the section |

One message has room for 256 MB. A file, a row or a request that is larger gives -19, and the connection goes on. Read and write
larger files in parts, with a position.

In local mode the file calls work on local files, named locks do nothing, and `slKill` gives -16.

## For the whole thread

`slSetProcessMods( mods )`: `Kx` the encryption key (alone), `Em` and `e` what happens on errors, `R` and `r` ask to try
again when a database is busy or not, `Tn` milliseconds to wait for a lock, `L0` local mode although connected, `L1` back to the server.

## Procs

A Proc is a function in a library that runs inside the server, beside the data.
[SQLiteningProcsA](../examples/SQLiteningProcsA.tiko) and [SQLiteningProcsB](../examples/SQLiteningProcsB.tiko)
are complete examples.

```
#cmdline "-dll -mt"
#import "sqlitening/sqlitening"
using sqlitening

function Total( byval db as uinteger, byval connection as int64, byref parm1 as int32, byref parm2 as int32, _
                byref parm3 as string, byref parm4 as string ) as int32
    if db = 0 then return SQLitening_NoOpenDatabase
    slOpen( str( db ) )                     '' the database that the client has open
    parm3 = slSelStr( "Select sum( Price ) from Parts" )
    return slGetErrorNumber( )
end function
slAddProc( "Total", @Total )

function SQLiteningLibrary cdecl alias "SQLiteningLibrary" ( byval host as any ptr, byval table as any ptr ) as int32 export
    return slLibrary( host, table )
end function
```

- Compile it with `tiko -O2 orders.tiko -x orders.dll` (`.so` on Linux). [SERVER.md](SERVER.md#procs-and-exits) says how a
  server uses it. In local mode library `A` is `SQLiteningProcsA.dll` (or `.so`) beside the program.
- The last function must be in the library's main file, exactly like this.
- `slOpen` with a file name opens another database, from the server's data folder.
- An `sl*` call in a library never shows a message or ends anything: it returns its number.
- What a Proc leaves open is closed when it returns. The client's own database stays open.
- Procs run on several threads at once, so shared variables need a mutex.
- The library stays loaded, so shared variables keep their values. A new version needs a new start of the server.
- A crash in a Proc ends the whole server.
- To call SQLite itself use `engine.Sqlite( )`, never a second copy of SQLite. See `CreateFunction` in the example.

## Exits

An exit library is asked when clients connect and use files. A server has at most one.
[SQLiteningServerExits](../examples/SQLiteningServerExits.tiko) is a complete example. What holds for Procs holds for exits.

| Call in the library | When the exit is called | Its result |
| --- | --- | --- |
| `slOnConnect( @f )` | A client has connected and logged in | Not 0 refuses it; the client gets -8 |
| `slOnDisconnect( @f )` | It has gone, or was refused | |
| `slOnAccess( @f )` | Before a file is used or a Proc runs | Not 0 refuses that, and is the client's error number |
| `slOnOpen( @f )` | A database was opened; the place to add SQL functions | Not 0 closes it again |
| `slOnStart( @f )`, `slOnStop( @f )` | The server starts, has stopped | Not 0 from the first: it does not start |

- `slConnection` tells who the client is: `Number`, `User`, `Computer`, `Address`, and `Account`, its login.
  Trust only `Address` and `Account`: the client chooses the others.
- The kinds of access are `slGetFileAccess`, `slPutFileAccess`, `slOpenAccess`, `slAttachAccess` and `slRunProcAccess`.
- `slServerLog( text )` writes a line to the server's log.

## Error numbers

| Number | Constant | |
| --- | --- | --- |
| -7 | `SQLitening_NoOpenDatabase` | |
| -8 | `SQLitening_AccessDenied` | Wrong password or login, or not allowed |
| -9 | `SQLitening_FileDoesNotExist` | |
| -10 | `SQLitening_FileOpenGetPutError` | |
| -11 | `SQLitening_LockTimeout` | A named lock was not free in time |
| -12 | `SQLitening_NochangedRows` | Only with ModChar `C` |
| -13 | `SQLitening_InvalidColumnNameNumber` | Also two columns with one name |
| -14 | `SQLitening_InvalidSetNumber` | |
| -15 | `SQLitening_AttachIsInvalid` | `ATTACH` in SQL at a server; use `slAttach` |
| -16 | `SQLitening_CanNotConnect` | |
| -17 | `SQLitening_InvalidKeyOrNotFound` | Also an INI entry that is not there |
| -18 | `SQLitening_SendOrReceiveError` | The connection broke |
| -19 | `SQLitening_InvalidStringOrRequest` | Also a Proc that is not there |
| -20 | `SQLitening_ErrorAtServer` | |
| -21 | `SQLitening_MiscError` | |
| -22 | `SQLitening_MaxConnections` | |
| -23 | `SQLitening_VersionConflict` | Client and server do not fit, such as an old port number |

Of SQLite's own, 5 (`SQLite_Busy`) means that somebody else held a lock too long, and 19 (`SQLite_Dups`) that a
constraint failed, such as a key that exists already.
