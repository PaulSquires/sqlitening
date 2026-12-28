# Running a SQLitening server

This guide installs a server on a clean Windows or Linux (x86-64) computer. The server is one program,
`sqlitening` (`sqlitening.exe` on Windows). `sqlitening --help` lists its commands, and
`sqlitening serve --help` explains one of them.

To build the program from this repository:

```
tiko -O2 main/main.tiko -x sqlitening.exe
```

On Linux it needs OpenSSL 3 (`libssl.so.3`, `libcrypto.so.3`), which current distributions have.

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

`server.key` and `accounts.toml` are secret. Keep them where they are, not in the data folder.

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
- On Linux it makes a user `sqlitening` and a systemd unit. `service install --print` shows the unit
  without installing anything.
- If you make a certificate or the first user later, run `service install` again. It gives the service the
  right to read the new files.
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
| `sqlitening reload` | Read the settings, users and certificate again. Address, port and data folder need a new start |
| `sqlitening user list`, `add --replace`, `remove` | Change users; then `reload`. Users who changed are disconnected |

- `--json` gives `status`, `connections` and `locks` in a form for scripts.
- From another computer add `--server NAME --certificate server.pem --user ann`.
- The log is `logs/sqlitening.log`. After 1000 KB a new one begins, and five old ones are kept.
- Several wrong passwords from one address make the next attempts wait, up to 8 seconds each.
- To back up a database while the server runs, use `slCopyDatabase`. Copying the file itself can miss
  recent changes.

## Coming from SQLitening 1.70

```
sqlitening import-config C:\old\SQLiteningServer.cfg
```

This writes a `sqlitening.toml` with the old settings and file passwords, and says what is left to do.

- The new server uses port 51235. The old programs' protocol, on port 51234, is not supported yet, so
  programs must be ported first.
- Procs are not supported yet.
- FTS3 and R-Tree tables do not work.
