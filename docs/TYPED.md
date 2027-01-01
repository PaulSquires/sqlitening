# The typed, awaited API

```
#cmdline "-mt"
#import "std/async"
#import "sqlitening/sldb"
```

`sldb` is for new programs: typed values, results in place of error numbers, and `await`, so that one
thread can serve many tasks. The [`sl*` calls](API.md) stay as they are. Both use the same databases and
servers, and one program may use both.

```
async function Main( ) as int32
    dim as sldb.DatabaseResult opened = await sldb.OpenDatabase( "orders.db3" )
    if opened.IsOk( ) = false then print opened.Failure( ).Message( ) : return 1
    dim as sldb.Database db = opened.Value( )
    for each await r in db.Query( "select Item, Price from Orders where Price > ?", sldb.Params( ).Add( 9.99 ) )
        if r.IsOk( ) = false then print r.Failure( ).Message( ) : exit for
        print r.Value( ).AsText( "Item" ), r.Value( ).AsFloat64( "Price" )
    next
    return 0
end function

end async.Run( Main( ) )
```

[examples/TypedAsync.tiko](../examples/TypedAsync.tiko) is a whole program.

- Nothing runs until it is awaited, or started with `async.Start`.
- Every result is a `Result`: ask `IsOk( )`, then `Value( )` or `Failure( )`. A failure has a `Number( )`,
  [the same as in the `sl*` calls](API.md#error-numbers), and a `Message( )`.
- Texts are `ustring`.

## Opening

`await sldb.OpenDatabase( path, options )` gives a `Database`. The path `":memory:"` is a database in memory.

| Option | At first | |
| --- | --- | --- |
| `Create` | `false` | Make the file when it is not there |
| `ReadOnly` | `false` | |
| `ForeignKeys` | `true` | |
| `BusyMs` | 10000 | How long to wait for a lock that somebody else holds |
| `Server` | `""` | A name or address opens the database at that server. `""` opens a file |
| `Port` | 0 | 0 is 51235 |
| `User`, `Password` | `""` | The login |
| `CertificateFile` | `""` | A copy of the server's certificate, when it is a private one |
| `Plain` | `false` | No encryption, for a server that runs `insecure` |
| `Encrypt` | `false` | Encrypt also to a server on this computer |
| `WaitMs` | 30000 | How long to wait for the server's answer; 0 is for ever |
| `DatabasePassword` | `""` | For a file that has one at the server |
| `SendUser`, `SendComputer` | `true` | Tell the server the names it shows in its list of connections |

A `Database` is one connection. Copies of it are the same one, and it closes when the last copy is gone, or
with `await db.Close( )`. It works only in the `async.Run` that opened it.

Tasks may share a `Database`: what they ask is done one after another. To have things done at the same
time, open several.

## Asking

| Call | Gives |
| --- | --- |
| `await db.Exec( sql, params )` | `Changed`: `Rows` and `LastInsertId`. Without parameters the text may hold several statements |
| `await db.ExecMany( sql, rows )` | The same for one statement run with each of the rows, an `Array( of sldb.Params )`. All of them are stored, or none |
| `for each await r in db.Query( sql, params )` | The rows as they come. A failure is the last one. Leaving the loop ends the query |
| `await db.QueryAll( sql, params )` | An `Array( of sldb.Row )` |
| `await db.QueryOne( sql, params )` | An `Optional( of sldb.Row )`: the first row, or none |
| `db.Prepare( sql )` | A `Statement` with the same calls, without `sql` |

`Rows` does not count what triggers changed. What changes during a walk over rows is not seen by that walk.

**Parameters** take the place of each `?`, in order, with the type they are given in:
`sldb.Params( ).Add( 5 ).Add( 2.5 ).Add( "Ann" ).Add( true ).AddNull( )`. An `Array( of ubyte )` is a blob.
A `boolean` is stored as 1 or 0.

## Rows

A column is a number from 0, or a name in capitals or not.

| Call | |
| --- | --- |
| `AsInt64`, `AsFloat64`, `AsText`, `AsBoolean`, `AsBlob` | The value. Another type is converted as SQLite's `CAST` does. Null gives 0, `""` or `false` |
| `IsNull`, `Kind` | `Kind` is `VALUE_INT64`, `VALUE_FLOAT64`, `VALUE_TEXT`, `VALUE_BLOB` or `VALUE_NULL` |
| `ColumnCount( )`, `ColumnName( i )`, `HasColumn( name )` | |
| `Into( x )` | Fills the fields of `x` from the columns with the same names |

A column that the row does not have ends the program with runtime error 6, like an index outside an array.
`Into` gives failure -13 instead. It gives -21 when a value does not fit in an `int32` field, which then stays as it was.

```
type Part
    derive fields
    as int64 id
    as ustring description
    as sldb.OptionalText note           '' the column may be null
end type
```

The fields for `Into` may be `int32`, `int64`, `float32`, `float64`, `boolean`, `ustring`, or for columns that
can be null `sldb.OptionalInt64`, `OptionalFloat64` and `OptionalText`.

## Transactions

```
dim as sldb.TransactionResult t = await db.Begin( )
if t.IsOk( ) = false then return false
dim as sldb.Transaction tx = t.Value( )
dim as sldb.ExecResult e = await tx.Exec( "update Accounts set Sum = Sum - 5 where ID = 1" )
if e.IsOk( ) then e = await tx.Exec( "update Accounts set Sum = Sum + 5 where ID = 2" )
if e.IsOk( ) = false then return false          '' rolled back
dim as sldb.BoolResult c = await tx.Commit( )
return c.IsOk( )
```

A `Transaction` has the calls of a `Database`, and `Commit( )` and `RollBack( )`. When its last copy goes
without `Commit`, it is rolled back.

- While it is open, what other tasks ask of the same `Database` waits, so nothing of theirs ends up in it.
- **Use `tx` inside it, not `db`:** asking `db` waits for the end of the transaction, and fails after `BusyMs`
  with error 5.
- `Begin( )` takes the right to write at once. `Begin( sldb.TRANSACTION_DEFERRED )` is for reading only, and
  is the one that a read-only database needs.
- Use `Begin( )`, not the SQL text `begin`, which would not keep other tasks out.

## Cancelling

Cancelling a task withdraws what it waits for, so `async.WithTimeout` limits any call:

```
dim as Optional( of sldb.RowsResult ) r = await async.WithTimeout( 2000, db.QueryAll( sql ) )
```

A statement that is running is interrupted, and changes nothing. It may have finished just before, though: to
know what was stored, use a transaction. While another query on the same `Database` is only half read, SQLite
could not interrupt one without the other, so the statement then runs to its end and its result is dropped.

## Not here

Named locks, files at the server, Procs, `ATTACH`, copying a database, and the server's own calls have only
`sl*` calls. The `C`, `N` and `A` ModChars, which compress and encrypt columns, also belong to the `sl*` calls:
`AsBlob` gives such a value as it is stored.
