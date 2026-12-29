#!/bin/bash
# The server on this Windows computer, the clients on a Mac reached with ssh:
#
#   bash tests/network_mac.sh HOST TIKO ADDRESS [SECONDS]
#
#   HOST      the Mac, as ssh knows it
#   TIKO      the compiler on the Mac
#   ADDRESS   this computer's address in the network. The firewall must let the Mac in, on port 51290.
#             "tunnel": through ssh instead, which needs no firewall rule
#
# From the folder that holds tiko.toml, in Git Bash, after: tiko -O2 main/main.tiko -x out/sqlitening.exe
# Everything it makes is in out/nettest here and in ~/sqlitening-nettest on the Mac, which it removes again.
HOST=$1; MACTIKO=$2; ADDRESS=$3; SECONDS_=${4:-20}; PORT=51290; W=out/nettest; R=sqlitening-nettest
[ -n "$ADDRESS" ] && [ -f out/sqlitening.exe ] || { sed -n '3,12p' "$0"; exit 2; }
mkdir -p out && rm -rf out/nettest && mkdir out/nettest || exit 2
cp out/sqlitening.exe $W/ && cp out/SQLiteningProcsA.dll $W/ 2>/dev/null
SERVER=$ADDRESS; LISTEN=$ADDRESS; [ "$ADDRESS" = tunnel ] && { SERVER=localhost; LISTEN=127.0.0.1; }

( cd $W && ./sqlitening.exe init > /dev/null && sed -i 's/^createDatabases = false/createDatabases = true/;s/^connections = true/connections = false/' sqlitening.toml
  [ -f SQLiteningProcsA.dll ] && sed -i 's/^\[procs\]/[procs]\nA = "SQLiteningProcsA.dll"/' sqlitening.toml
  ./sqlitening.exe cert create --name localhost --name $SERVER > /dev/null
  head -c 12 /dev/urandom | od -An -tx1 | tr -d ' \n' > pw.txt
  ./sqlitening.exe user add ann --role admin --password-file pw.txt > /dev/null ) || exit 2

cat > $W/run.sh <<'M'
cd ~/sqlitening-nettest || exit 2
T=$1; SERVER=$2; PORT=$3; SECS=$4; bad=0
"$T" --version | head -1
"$T" -O2 tests/networkcheck.tiko -x ./networkcheck > build1.txt 2>&1 & "$T" -O2 tests/networkload.tiko -x ./networkload > build2.txt 2>&1 & wait
[ -x networkcheck ] && [ -x networkload ] || { cat build1.txt build2.txt; exit 2; }
fails( ) { grep -q "$2" "$3" && echo "ok      $1: $(grep FAILED "$3" | head -1 | cut -c1-150)" || { echo "FAILED  $1"; cat "$3"; bad=1; }; }
echo wrong | ./networkcheck $SERVER ann server.pem $PORT > o.txt; fails "a wrong password is refused" "Access denied" o.txt
./networkcheck $SERVER ann /dev/null $PORT < pw.txt > o.txt; fails "without the certificate it does not connect" "FAILED  connect" o.txt
./networkcheck $SERVER ann server.pem $PORT < pw.txt || bad=1
export SQLITENING_PASSWORD=$(cat pw.txt)
./networkload $SERVER ann server.pem $PORT $SECS || bad=1
echo "Waiting for the server to be stopped"
./networkcheck $SERVER ann server.pem $PORT wait < pw.txt > o.txt || bad=1; grep "broken" o.txt || { cat o.txt; bad=1; }
[ $bad = 0 ] && echo "Mac: everything passed." || echo "Mac: FAILED"
exit $bad
M
( cd $W && exec ./sqlitening.exe serve --address $LISTEN --port $PORT > srv.txt 2>&1 ) & V=$!
trap 'kill $V 2>/dev/null; ssh $HOST rm -rf $R; rm -f $W/pw.txt $W/server.key' EXIT
sleep 1; grep -q Listening $W/srv.txt || { cat $W/srv.txt; exit 2; }
ssh $HOST "rm -rf $R; mkdir -m 700 $R" && tar cz procs sldb slerror codec engine sqlitening wire client tests/networkcheck.tiko tests/networkload.tiko tiko.toml -C $W run.sh server.pem pw.txt | ssh $HOST "tar xz -C $R" || exit 2
F=""; [ "$ADDRESS" = tunnel ] && F="-o ExitOnForwardFailure=yes -R 127.0.0.1:$PORT:127.0.0.1:$PORT"
ssh $F $HOST "zsh -lc 'bash $R/run.sh $MACTIKO $SERVER $PORT $SECONDS_'" 2>&1 | while IFS= read -r line; do
    echo "$line"
    case "$line" in Waiting*) sleep 6; echo "Stopping the server"; kill $V;; esac
done
rc=${PIPESTATUS[0]}
grep -v 'INFO' $W/srv.txt | head -20
exit $rc
