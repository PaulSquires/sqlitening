# Checks before version 1.0

**Version 1.0 was released without the rest of this list** (2027-01-01). It stays for whoever wants to do it.

What is left to test needs clean machines, and a person who follows the guide. Part 1 takes most of the time; do it
once on Windows and once on Linux.

**You need**

- A clean Windows and a clean Linux computer, both x86-64; Linux as new as Ubuntu 22.04. Virtual machines will do.
- For part 2: two separate physical computers with a network between them.
- The packages `sqlitening-check-windows.zip` and `sqlitening-check-linux.tar.gz`. Each has the server, the test client
  `networkcheck`, a library with a sample Proc, and the guides.

**The rule:** do only what [SERVER.md](SERVER.md) says. This list says which part to read, not how to do it. **Wherever
you have to guess, or something else happens than the guide says, write it down.** That is a mistake in the guide.

PowerShell and Linux want `.\` or `./` before the name of a program.

## 1. Install from the guide

Do this on Windows, then on Linux. In step 1 of the guide put the whole package in the folder, not only the server.

| | Do | Expect | Windows | Linux |
| --- | --- | --- | --- | --- |
| 1 | Steps 1 and 2 of the guide, with `createDatabases = true` | "Listening on 127.0.0.1:51235" | ☐ | ☐ |
| 2 | In a second console: `networkcheck localhost` | "Everything worked." It also says that there is no library of Procs | ☐ | ☐ |
| 3 | End the server with Ctrl+C | It says "Stopped" and the console is back at once | ☐ | ☐ |
| 4 | Step 3 of the guide. Give `cert create` the computer's address with `--name`, and make a user `ann` who is an administrator | It asks for the password twice and does not show it | ☐ | ☐ |
| 5 | Step 5 of the guide | `sqlitening status` answers | ☐ | ☐ |
| 6 | `networkcheck localhost ann server.pem` | "Everything worked." | ☐ | ☐ |
| 7 | "Procs and exits" in the guide, with the library `SQLiteningProcsA` of the package as `A` and no password. Then line 6 again | Now it says "a Proc" | ☐ | ☐ |
| 8 | Restart the computer. Do not start anything. Then line 6 again | "Everything worked." | ☐ | ☐ |

## 2. Two physical computers

The server is on one computer, installed as in part 1, and the client on the other. Do it with the server on Windows, and
again with the server on Linux. Follow step 4 of the guide, but use `networkcheck` in place of a program of your own.
`SERVER` is the name or address that you gave to `cert create`.

| | Do | Expect | Server on Windows | Server on Linux |
| --- | --- | --- | --- | --- |
| 9 | `networkcheck SERVER ann server.pem` | "Everything worked." Write down its times | ☐ | ☐ |
| 10 | The same with a wrong password | "Access denied" | ☐ | ☐ |
| 11 | `networkcheck SERVER` | It can not connect, because it does not know the certificate | ☐ | ☐ |
| 12 | `networkcheck SERVER ann server.pem 51235 wait`. When it says so, stop the service | It notices the broken connection. Write down after how long | ☐ | ☐ |
| 13 | The same, but cut the network: pull the cable, or turn off the WLAN. Leave it so for a minute | The same, within a minute. Then the network again, and line 9 works | ☐ | ☐ |

## 3. A real database of version 1.70

On a **copy** of a database that is in use, with [MIGRATING.md](MIGRATING.md), steps 1 and 4:

| | Do | Expect | Done |
| --- | --- | --- | --- |
| 14 | `sqlitening check-db` | No problem, or one that you understand from its text | ☐ |
| 15 | `sqlitening convert-text`, first without a new file | The samples look right, accented letters too | ☐ |
| 16 | The same with a new file. Open that in a program that shows UTF-8, such as DB Browser for SQLite | The texts are right, and columns with encrypted values are unchanged | ☐ |
| 17 | One of your own PowerBASIC programs with its old DLLs, after "Programs that stay as they are" in the guide | It works as before | ☐ |

## 4. Remove it

| | Do | Expect | Windows | Linux |
| --- | --- | --- | --- | --- |
| 18 | `service remove`, then delete the folder | The service is gone. On Windows a small profile stays, as the guide says | ☐ | ☐ |

## What to send back

- The numbers of the lines that went wrong, with what you saw.
- Where the guide was unclear.
- The times from lines 9, 12 and 13.
- `logs/sqlitening.log` of a server that did not work. It has names of users and addresses, but no passwords.

The list is done when every line is ticked and no guide needs a guess.
