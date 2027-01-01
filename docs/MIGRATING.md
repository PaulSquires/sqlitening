# Moving from SQLitening 1.70

There are two ways, and you can use both at once:

- **Keep the program.** It runs unchanged with its old DLLs, against the new server.
- **Port the program to tiko.** The `sl*` calls have the same names, parameters and error numbers.

A 32-bit PowerBASIC program can not load the new client. If it uses only local mode, there is nothing to
gain without porting it.

## 1. Check the databases

Do this first, on a copy or while nobody changes them. Both commands only read.

```
sqlitening check-db C:\Data\orders.db3 C:\Data\stock.db3
```

It runs SQLite's integrity check and names what does not work with this version:

- **Full-text (FTS3, FTS4, FTS5) and R-Tree tables can not be used any more**, nor can a table be changed whose
  trigger writes to one. If you depend on them, stay with 1.70 for that database.
- Anything else that the newer SQLite refuses.

It also notes texts that are not UTF-8; see step 4. The exit code is 1 when there is a problem.

## 2. Move the server

[SERVER.md](SERVER.md) has the whole installation. For an existing one:

1. `sqlitening import-config C:\old\SQLiteningServer.cfg` writes the new settings file, with the ports, hosts and passwords of
   files and Procs. It says what is left to do.
2. Set `data` to the folder of the databases.
3. If old programs stay, turn on `[legacy]`:
   [Programs that stay as they are](SERVER.md#programs-that-stay-as-they-are) says how, and what is different for them.
4. Stop the old service and start the new one. Do not run both on the same databases: named locks of one mean nothing to the other.

Old Proc and exit DLLs are 32-bit and can not be loaded. Step 5 is about them.

## 3. Port a program

| PowerBASIC | tiko |
| --- | --- |
| `#INCLUDE "SQLitening.inc"` | `#import "sqlitening/sqlitening"` and `using sqlitening` |
| `$BS`, `$VT`, `$NUL` | `slBS`, `slVT`, `slNUL` |
| `%SQLitening_AccessDenied` | `SQLitening_AccessDenied` |
| `"a" + b$` | `"a" & b` |
| `Dim a() As String` for `slSelAry` | `dim as string a( )`, never `a( any )` |
| `Thread Create Work(x) To h` | `h = threadcreate( @Work, p, 1000000 )`. The size is needed on Linux |

The rest is ordinary PowerBASIC to tiko work. The four original examples are ported in [examples](../examples).

A ported program uses the new server's own port, 51235. **If it passes 51234 to `slConnect`, change that** or leave the
port out. Over a network it needs a login: add `slSetCredentials` before `slConnect`.

### What behaves differently

| | |
| --- | --- |
| `slPutFile` without a position | Replaces the whole file. In local mode 1.70 left the rest of a longer file. To write over only the beginning, give position 1 |
| `slExeBind` with several rows, at a server | A row that fails is reported and ends the call. 1.70 skipped it and reported success |
| Change counts above 32767, at a server | Are right. 1.70 gave wrong numbers |
| Decrypting with the wrong key, uncompressing what is not compressed | Give -17 and -19. 1.70 gave rubbish and success |
| Fractional numbers as text | Show up to 17 digits: a third is `0.33333333333333332` |
| `slGetError` after a success | Is always `0 = No error` |
| `slBuildInsertOrUpdate` with a value like `'a' \|\| 'b'` | Is a text, and put in quotes. 1.70 used it as SQL. End it with `slVT` for that |
| `ATTACH` in SQL, at a server | Gives -15. Use `slAttach` |
| `pragma busy_timeout = N` in SQL, at a server | Gives 23. Use the ModChar `T` of `slOpen` |
| `slGetFile` on an open database | Is refused. Use `slCopyDatabase` |
| Error messages of a console program | Are printed, and there is no "Retry?" question |

[Section 3.5 of the design](DESIGN.md#35-behaviour-that-changes) has the complete list with reasons.

Encryption stays compatible: `N` writes and `D` reads the format of 1.70. The new `A` is stronger, but only new
programs can read it.

## 4. Convert old texts

PowerBASIC programs usually store texts in Windows' code page, where `é` is one byte. New programs expect UTF-8. In such
a text they show `�` instead of accented letters. Plain English text is the same in both.

See what there is:

```
sqlitening convert-text C:\Data\orders.db3
```

Then make a converted copy:

```
sqlitening convert-text C:\Data\orders.db3 C:\Data\orders-new.db3
```

- **Only when no old program uses the database any more.** Old programs show converted texts wrongly.
- Stop the server, or at least the programs, first. Changes made after the copy are not in it.
- Look at the samples. If they are wrong, name the right code page, such as `--codepage 1250`.
- **Look out for columns with encrypted or compressed values.** A column stays as it is when any of its values
  looks like binary data, but a few short encrypted values can look like text. Name such a column with
  `--skip Orders.Secret`. If the command keeps a column that should be converted, use `--include Orders.Memo`.
- Texts that are UTF-8 already are not changed, nor are blobs.
- If two texts of a unique column become the same, the command stops and says which column. No copy is left then.
- The old file is never changed.

Encrypted and compressed texts hold the old code page inside, which the command does not see. Convert those in
a program of your own: read, decrypt, convert, encrypt, write.

## 5. Port Procs and exits

The calls inside are the ordinary `sl*` calls now, not the `slm*` functions of `SQLiteningS.inc`.
[API.md](API.md#procs) explains the frame of a library, and the original's samples are ported in
[examples](../examples).

| 1.70 | Now |
| --- | --- |
| `Entry1` exported from `SQLiteningProcsA.dll` | A function added with `slAddProc( "Entry1", @Entry1 )` |
| First parameter: the database handle | The same. `slOpen( str( db ) )` uses it |
| Second parameter: a TCP file number | The number of the connection, for exits and the log. Nothing can be sent to the client through it |
| The other four parameters | The same |
| `slmExe`, `slmPrep`, `slmStep` | `slExe`, `slSel`, `slGetRow`, `slF` |
| The DLL is loaded and unloaded for each call | It stays loaded, and shared variables keep their values |
| ModChars `L`, `U`, `u` of `slRunProc` | Are accepted, and nothing depends on them |
| Any DLL in the server's folder | Only those named under `[procs]` in the settings |
| `>AEntry1 = secret` in the FACT section | `"AEntry1" = [ "secret" ]` under `[procRules]` |
| `SQLiteningServerExits.dll` with numbered exits | `slOnConnect`, `slOnAccess` and so on, and `[exits]` in the settings |

Users with the role `reader` can not run Procs, because a Proc can change data.
