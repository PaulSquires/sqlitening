# Running a SQLitening server

This guide installs a server on a clean Windows or Linux (x86-64) computer. The server is one program,
`sqlitening` (`sqlitening.exe` on Windows). `sqlitening --help` lists its commands, and
`sqlitening serve --help` explains one of them.

To build the program from this repository:

```
tiko -O2 main/main.tiko -x sqlitening.exe
```

On Linux it needs OpenSSL 3 (`libssl.so.3`, `libcrypto.so.3`) and `libtinfo.so.6`, which current distributions have,
and a system no older than the one it was built on.

## 1. Choose a folder

Give the server a folder of its own that only administrators can change, for example
`C:\Program Files\SQLitening` or `/opt/sqlitening`, and put the program there. A folder below a user's own
one does not work: a service has no access to it.

Run the commands below in that folder, in a console started as administrator, or with `sudo`. PowerShell
and Linux want `.\sqlitening` and `./sqlitening`.

```
sqlitening init
```

This writes `sqlitening.toml`, with every setting explained. Usually only two need a change:

- `data`: the folder with the databases. Clients can use every file in it, and nothing outside it.
- `createDatabases = true`, if clients may make new databases.

## 2. Try it

```
sqlitening serve
```

The server runs until Ctrl+C. Programs on the same computer can use it now, without a login:

```
slConnect( "localhost" )
slOpen( "orders.db3", "C" )
```

If only programs on this computer use the server, go on with step 5.

## 3. Allow other computers

A server that listens on the network must have a certificate, which encrypts the connections, and at
least one user. Without them it does not start.

```
sqlitening cert create --name dbserver.example.com --name 192.168.1.5
sqlitening user add ann --role admin
sqlitening user add shop --role writer
```

- `--name` is each name or address that clients connect to. This computer's own name is always included.
- The password is asked for. For scripts there is `--password-file`.
- `reader` changes nothing, `writer` works with the data, and `admin` also sees and ends connections and
  reloads the settings.

Then set `address = "0.0.0.0"` in `sqlitening.toml`, and open port 51235 (TCP) in the computer's firewall.

`server.key`, `accounts.toml` and the passwords in `sqlitening.toml` are secret. Keep these files where they are, not in the
data folder: the server does not start when one of them is there.

## 4. Connect from another computer

Copy `server.pem` to the client computer. It is not secret. In the program, before `slConnect`:

```
slSetCredentials( "shop", password, "server.pem" )
slConnect( "dbserver.example.com" )
```

If your certificate comes from a public authority, put its files in the `[tls]` section and leave out the
third parameter. The key must be in PKCS#8 form (`-----BEGIN PRIVATE KEY-----`).

A network without encryption is possible with `insecure = true` and `slConnect( server, 0, "I" )`.
Everybody on that network can then read the data and the passwords.

## 5. Start it with the system

```
sqlitening service install
sqlitening service start
```

- On Windows this makes a service named `SQLitening`. It runs under an account of its own that may read
  the server's files and write only to the data and log folders.
- The service gets the whole data folder and the whole folder of the log, so both must be the server's own.
  `service install` refuses folders of the system, and a log folder that has other files in it. For a log in
  `/var/log` use `/var/log/sqlitening/sqlitening.log`.
- On Linux it makes a user `sqlitening` and a systemd unit. `service install --print` shows the unit
  without installing anything.
- If you make a certificate or the first user later, run `service install` again. It gives the service the
  right to read the new files. It also gives the service the program and the settings file of this command;
  on Windows its account stays, unless you give another with `--account`. Then stop and start it.
- For a second server on one computer use another folder, another port, and `--name` with each `service`
  command.
- If it does not start, look in `logs/sqlitening.log`, then in Windows' event viewer (Windows logs,
  Application) or `journalctl -u sqlitening`.

`service stop` and `service remove` undo this. The files stay. On Windows so does the small profile that
Windows made for the service's account, in `C:\Windows\ServiceProfiles`.

## 6. Look after it

| Command | Purpose |
| --- | --- |
| `sqlitening status` | Address, start time, number of connections and locks |
| `sqlitening connections`, `locks` | Who is connected, and who holds a named lock |
| `sqlitening kill 17` | End connection 17 |
| `sqlitening reload` | Read the settings, users and certificate again. Addresses, ports and the data folder need a new start |
| `sqlitening user list`, `add --replace`, `remove` | Change users; then `reload`. Users who changed are disconnected |

- `--json` gives `status`, `connections` and `locks` in a form for scripts.
- From another computer add `--server NAME --certificate server.pem --user ann`.
- The log is `logs/sqlitening.log`. After 1000 KB a new one begins, and five old ones are kept.
- After three wrong passwords for a user from one address the next attempts wait, up to 8 seconds each. The
  same goes for an address after twenty for any users, except for those who have logged in from it lately.
- To back up a database while the server runs, use `slCopyDatabase`. Copying the file itself can miss
  recent changes.

## Clients that are cut off

When a client's network fails or its computer is switched off, the server notices after about 30 seconds. It then rolls
back that client's open transaction and releases its locks, so that others can go on. A shorter failure does no harm. The
client gets error -18 at its next call, and has to connect again.

## Procs and exits

Procs are functions of your own that clients call with `slRunProc`. Exits are asked when clients connect and use files.
Both come from libraries (`.dll`, on Linux `.so`) written in tiko; [API.md](API.md#procs) shows how. Name them in the settings:

```
[procs]
A = "SQLiteningProcsA.dll"

[procRules]
"AEntry1" = [ "secret" ]

[exits]
library = "SQLiteningServerExits.dll"
```

- `A` is the letter that begins the names of the library's Procs: `AEntry1` is its `Entry1`.
- A Proc without a rule needs no password. `[ ]` turns it off. Users with the role `reader` can run none.
- **A library runs inside the server, with all its rights. An error in it can end the server for everybody.**
  Use only libraries you trust, and keep them where only administrators can change them.
- After adding a library run `service install` again, so that the service may read it, and `reload`. A
  changed library, or another exit library, needs a new start of the server.

## Coming from SQLitening 1.70

```
sqlitening import-config C:\old\SQLiteningServer.cfg
```

This writes a `sqlitening.toml` with the old settings and file passwords, and says what is left to do.

- Programs written for the new version use port 51235.
- Old Proc and exit DLLs can not be loaded.
- FTS3 and R-Tree tables do not work. `sqlitening check-db orders.db3` tells whether a database has any.

[MIGRATING.md](MIGRATING.md) leads through the whole move, with databases, programs and Procs.

### Programs that stay as they are

PowerBASIC programs can use the new server with their old DLLs, without being compiled again.

1. In `sqlitening.toml`, under `[legacy]`, set `enabled = true`.
2. If they run on other computers, set `address = "0.0.0.0"` there too, and list those computers in `allow`,
   for example `allow = [ "192.168.1.7", "192.168.2.0/24" ]`. Open port 51234 (TCP) in the firewall.
3. Stop the old service, because both use port 51234, and start the new one.

**This traffic is not encrypted and has no login**, because the old DLLs know neither. Whoever is on the
list can read and change every database without a password of its own. Use it only on a network you trust.
Programs that use port 51235 are not affected.

What is different for these programs:

- They can not end connections or reload settings: `slKill` and the old administration program get -8.
  Use `sqlitening kill` and `sqlitening reload`.
- SQL can not `ATTACH` files (use `slAttach`) or load extensions.
- SQL can not set the pragmas that reach beyond its own connection: `hard_heap_limit`, `soft_heap_limit`,
  `temp_store_directory`, `data_store_directory`, `busy_timeout` (use the ModChar `T`) and `lock_proxy_file`. It gets error 23.
- A row that fails in a `slExeBind` of several rows is reported, and ends the call. The old server said
  nothing and went on.
- Change counts above 32767 are reported as 32767. The old server gave wrong numbers.
- SQLite is newer. Some error texts have other words, and a column that a `Group By` leaves open may come
  from another row than before.
- Procs work, once they are ported to a new library.
- They are not faster for single requests: the old DLL itself waits about 15 ms for each.
