#!/bin/bash
# Installs the server as a systemd service, tests it, and removes it again.
#
#   sudo bash service_linux.sh            the whole test
#   bash service_linux.sh --rehearse      without root: runs the server in a console instead of as a service
#
# It uses its own service name, account, folder and port, listens on this computer only, and changes no
# firewall rule. It refuses to run if any of these exists already.
# The programs are looked for beside this script, then in out/linux. They are made on Linux with:
#   tiko -O2 main/main.tiko -x out/linux/sqlitening
#   tiko -O2 tests/servicecheck.tiko -x out/linux/servicecheck
#   tiko -O2 examples/SQLiteningProcsA.tiko -x out/linux/SQLiteningProcsA.so

umask 022
export LC_ALL=C
name=SQLiteningTest
unit=sqliteningtest.service
unitfile=/etc/systemd/system/$unit
account=sqlitening-test
port=51298
folder=/opt/sqlitening-test
rehearse=
[ "$1" = --rehearse ] && { rehearse=1; folder=${TMPDIR:-/tmp}/sqlitening-test; }

here=$( cd "$( dirname "$0" )" && pwd )
programs=$here
[ -f "$programs/sqlitening" ] || programs=$( cd "$here/../out/linux" 2>/dev/null && pwd )
report=$here/service-test-linux.log
[ "$programs" = "$here" ] || report=$programs/service-test-linux.log
exe=$folder/sqlitening
client=$folder/servicecheck
failed=0
made_folder= made_unit= made_account= console= busy= held=

say( ) { printf '%s\n' "$*"; printf '%s\n' "$*" >> "$report"; }

# run COMMAND...: keeps what it says in OUT and its exit code in CODE
run( ) { OUT=$( timeout 60 "$@" 2>&1 < /dev/null ); CODE=$?; }
said( ) { grep -Eq -- "$1" <<< "$OUT"; }
good( ) { [ "$CODE" -eq 0 ]; }

# check WHAT TEST...: OUT is shown when the test fails
check( ) {
    local what=$1; shift
    if "$@"; then say "ok      $what"; return; fi
    failed=$(( failed + 1 ))
    say "FAILED  $what"
    [ -n "$OUT" ] && say "$( sed 's/^/        /' <<< "$OUT" )"
}

wait_until( ) {         # SECONDS TEST...
    local n=$(( $1 * 5 )); shift
    while [ $n -gt 0 ]; do "$@" && return 0; sleep 0.2; n=$(( n - 1 )); done
    return 1
}

setting( ) {            # sed expression; in place, so that the file keeps its owner and rights
    local text
    text=$( sed "$1" "$folder/sqlitening.toml" )
    if [ "$text" = "$( cat "$folder/sqlitening.toml" )" ]; then OUT="no change by: $1"; check 'the settings file is as expected' false; fi
    printf '%s\n' "$text" > "$folder/sqlitening.toml"
}

prop( ) { systemctl show -p "$1" "$unit" | cut -d= -f2-; }
work( ) { run "$client" work $port "$@"; }
same( ) { [ "$1" = "$2" ]; }
not( ) { ! "$@"; }
as( ) { local who=$1; shift; runuser -u "$who" -- "$@"; }
journal( ) { OUT=$( journalctl -u "$unit" --since "@$since" --no-pager -o cat 2>&1 ); }
journal_says( ) { journal; said "$1"; }
back_again( ) { [ "$( prop ActiveState )" = active ] && [ "$( prop MainPID )" != "$old" ] && [ "$( prop MainPID )" != 0 ]; }
find_held( ) {
    number=$( "$exe" connections --json 2>/dev/null | tr -d '\n' | tr '}' '\n' | grep '"user": *"ann"' | grep -Eo '"number": *"?[0-9]+' | grep -Eo '[0-9]+' | head -1 )
    [ -n "$number" ]
}

clean_up( ) {
    trap - EXIT INT TERM
    cd /
    local p
    for p in $held $busy $console; do kill "$p" 2>/dev/null; wait "$p" 2>/dev/null; done
    if [ -n "$made_unit" ] && [ -e "$unitfile" ]; then
        systemctl disable --now "$unit" > /dev/null 2>&1
        rm -f "$unitfile"
        systemctl daemon-reload
    fi
    [ -n "$made_unit" ] && systemctl reset-failed "$unit" > /dev/null 2>&1
    [ -f "$folder/logs/sqlitening.log" ] && [ -n "$made_folder" ] && cp "$folder/logs/sqlitening.log" "${report%.log}-server.log"
    [ -n "$made_folder" ] && rm -rf "$folder"
    if [ -n "$made_account" ] && id "$account" > /dev/null 2>&1; then userdel "$account" > /dev/null 2>&1; fi
    if [ -n "$made_folder" ] && [ -e "$folder" ]; then say "note    could not remove $folder"; fi
    if [ -n "$made_unit" ] && [ -e "$unitfile" ]; then say "note    could not remove $unitfile"; fi
    if [ -n "$made_account" ] && id "$account" > /dev/null 2>&1; then say "note    could not remove the account $account"; fi
    say ''
    if [ $failed -gt 0 ]; then say "$failed checks FAILED"; else say 'Every check passed.'; fi
    say "Report: $report"
    [ $failed -eq 0 ]; exit
}

# ---------------------------------------------------------------- before anything is changed

stop( ) { echo "$*"; exit 1; }
[ "$( uname -m )" = x86_64 ] || stop "The programs are for x86-64, and this computer is $( uname -m )."
for f in sqlitening servicecheck SQLiteningProcsA.so; do
    [ -f "$programs/$f" ] || stop "$f is missing: see the top of this script."
done
if [ -z "$rehearse" ]; then
    [ "$( id -u )" -eq 0 ] || stop "Run this with sudo."
    [ -d /run/systemd/system ] || stop "This system was not started by systemd. Nothing was changed."
    [ -e "$unitfile" ] && stop "$unitfile exists already. Nothing was changed."
    id "$account" > /dev/null 2>&1 && stop "The account $account exists already. Nothing was changed."
fi
[ -e "$folder" ] && stop "$folder exists already. Nothing was changed."
( exec 3<> /dev/tcp/127.0.0.1/$port ) 2>/dev/null && stop "Port $port is in use. Nothing was changed."

: > "$report" || stop "Can not write $report"
say "Service test, $( date '+%F %T' ), $( . /etc/os-release; echo "$PRETTY_NAME" ), $( systemctl --version | head -1 )"
[ -n "$rehearse" ] && say 'Rehearsal: nothing is installed.'
trap 'say "FAILED  the script was stopped"; failed=$(( failed + 1 )); clean_up' INT TERM
trap 'say "FAILED  the script ended too early"; failed=$(( failed + 1 )); clean_up' EXIT
since=$( date +%s )
pw=$( cat /proc/sys/kernel/random/uuid )

# ---------------------------------------------------------------- as the guide says

made_folder=1
mkdir "$folder" && cd "$folder" || exit 1
cp "$programs/sqlitening" "$programs/servicecheck" "$programs/SQLiteningProcsA.so" . && chmod 755 sqlitening servicecheck
run "$exe" init;                                    check 'init' good
setting "s/^port = [0-9]*/port = $port/"
setting 's/^createDatabases = false/createDatabases = true/'
setting 's/^#A = .*/A = "SQLiteningProcsA.so"/'
run "$exe" cert create;                             check 'cert create' good
( umask 077; printf '%s' "$pw" > pw.txt )
run "$exe" user add ann --role admin --password-file pw.txt; check 'user add' good

if [ -n "$rehearse" ]; then
    "$exe" serve > console.txt 2>&1 & console=$!
    sleep 1
else
    made_unit=1 made_account=1
    run "$exe" service install --name $name --account $account; check 'service install' good
    OUT=$( cat "$unitfile" 2>&1 );                  check 'systemd accepts the unit' systemd-analyze verify "$unitfile"
    OUT=$( prop User );                             check 'runs under its own account' same "$OUT" "$account"
    OUT=$( systemctl is-enabled "$unit" 2>&1 );     check 'starts with the system' same "$OUT" enabled
    run "$exe" service start --name $name;          check 'service start' good
    say "        state $( prop ActiveState ), process $( prop MainPID )"
fi

# ---------------------------------------------------------------- does it work

run "$exe" status;                                  check 'status' good
work;                                               check 'a client without encryption' said 'rows: *1'
work ann "$pw" server.pem;                          check 'a client with TLS and login (uses the key)' said 'rows: *2'
work ann wrong server.pem;                          check 'a wrong password is refused' said 'Access denied'
run "$client" proc $port;                           check 'a Proc from a library' said 'proc: *0 *88 NewParm3'
OUT=$( ls -l logs 2>&1 );                           check 'the log is written' test -s logs/sqlitening.log

"$client" hold $port ann "$pw" server.pem > held.txt 2>&1 & held=$!
OUT='no such connection';                           check 'the connection is listed' wait_until 10 find_held
run "$exe" kill "$number";                          check 'kill' good
wait $held; held=
OUT=$( cat held.txt );                              check 'the client notices it was ended' said 'ended: *-18'

# ---------------------------------------------------------------- changes while it runs

run "$exe" cert create --force;                     check 'a new certificate' good
run "$exe" reload;                                  check 'reload' good
work ann "$pw" server.pem;                          check 'TLS with the new certificate' said 'rows: *3'
run "$exe" user add bob --password-file pw.txt;     check 'a second user' good
run "$exe" reload
work bob "$pw" server.pem;                          check 'the second user can log in' said 'rows: *4'

if [ -n "$rehearse" ]; then
    kill -TERM $console; wait $console; CODE=$?; console=
    OUT=$( tail -5 console.txt; echo "exit code $CODE" ); check 'it ends as systemd asks it to, with code 0' good
    setting 's/^port = /prot = /'
    run "$exe" serve;                               check 'a mistake in the settings: the reason is said' said 'prot is not a setting'
else
    # ------------------------------------------------------------ only what it needs
    for f in server.key accounts.toml sqlitening.toml; do
        OUT=$( ls -l $f );                          check "the service can read $f" as $account test -r $f
                                                    check "the service can not change $f" not as $account test -w $f
                                                    check "other users can not read $f" not as nobody test -r $f
    done
    OUT=$( ls -l sqlitening );                      check 'the service can not change its program' not as $account test -w sqlitening
    OUT=$( prop ProtectSystem );                    check 'systemd keeps it out of other folders' same "$OUT" strict

    # ------------------------------------------------------------ crash, install again, stop
    old=$( prop MainPID )
    kill -9 "$old"
    OUT='not running again after 20 s';             check 'it is started again after a crash' wait_until 20 back_again
    sleep 1
    work ann "$pw" server.pem;                      check 'TLS after the crash' said 'rows: *5'
    run "$exe" service install --name $name --account $account; check 'install a second time' good
    work ann "$pw" server.pem;                      check 'it still works' said 'rows: *6'
    run "$exe" service stop --name $name;           check 'service stop' good
    OUT="$( prop ActiveState ) $( prop Result )";   check 'it ended without an error' same "$OUT" 'inactive success'

    # ------------------------------------------------------------ a mistake in the settings
    since=$( date +%s )
    setting 's/^port = /prot = /'
    run "$exe" service start --name $name;          check 'a mistake in the settings: start says so' not good
                                                    check 'the message says where to look' said 'journalctl -u'
    say "        $OUT"
                                                    check 'the journal has the reason' wait_until 5 journal_says 'prot is not a setting'
    run "$exe" service stop --name $name
    setting 's/^prot = /port = /'

    # ------------------------------------------------------------ a port that another program has
    since=$( date +%s )
    mkdir busy && cp sqlitening busy/
    ( cd busy && exec ./sqlitening serve --port $port --data . ) > busy.txt 2>&1 & busy=$!
    sleep 1
    run "$exe" service start --name $name;          check 'a port in use: start says so' not good
                                                    check 'the journal has that reason too' wait_until 5 journal_says "$port"
    kill $busy; wait $busy; busy=
    run "$exe" service stop --name $name
    run "$exe" service start --name $name;          check 'it starts again when that is right' good
    work ann "$pw" server.pem;                      check 'and works' said 'rows: *7'

    # ------------------------------------------------------------ away with it
    old=$( prop MainPID )
    run "$exe" service remove --name $name;         check 'service remove, while it runs' good
    OUT=$( ls -l "$unitfile" 2>&1 );                check 'the unit is gone' not test -e "$unitfile"
    OUT="process $old";                             check 'the server has ended' not test -e "/proc/$old"
    OUT=$( ls -l );                                 check 'the database is still there' test -s data/check.db3
fi
clean_up
