#!/bin/bash
# The server on a Mac reached with ssh, the clients on this Windows computer:
#
#   bash tests/network_macserver.sh HOST TIKO ADDRESS [SECONDS]
#
#   HOST      the Mac, as ssh knows it
#   TIKO      the compiler on the Mac
#   ADDRESS   the Mac's address in the network
#
# From the folder that holds tiko.toml, in Git Bash, with the variable TIKO naming the compiler here. Everything
# it makes is in out/nettest here and in ~/sqlitening-nettest on the Mac, which it removes again.
HOST=$1; MACTIKO=$2; ADDRESS=$3; SECONDS_=${4:-20}; PORT=51290; W=out/nettest; R=sqlitening-nettest; bad=0
[ -n "$ADDRESS" ] || { sed -n '3,11p' "$0"; exit 2; }
mkdir -p out && rm -rf out/nettest && mkdir out/nettest || exit 2
for x in networkcheck networkload; do "${TIKO:-tiko}" -O2 tests/$x.tiko -x $W/$x.exe || exit 2; done
cat > $W/server.sh <<'M'
cd ~/sqlitening-nettest || exit 2
T=$1; ADDRESS=$2; PORT=$3
"$T" --version | head -1
mkdir run; "$T" -O2 main/main.tiko -x run/sqlitening > build.txt 2>&1 && "$T" -O2 examples/SQLiteningProcsA.tiko -x run/SQLiteningProcsA.dylib >> build.txt 2>&1 || { cat build.txt; exit 2; }
cd run
./sqlitening init > /dev/null || exit 2
sed -i '' -e 's/^createDatabases = false/createDatabases = true/' -e 's/^connections = true/connections = false/' -e 's/^\[procs\]/[procs]\
A = "SQLiteningProcsA.dylib"/' sqlitening.toml
./sqlitening cert create --name $ADDRESS > /dev/null && head -c 12 /dev/urandom | od -An -tx1 | tr -d ' \n' > pw.txt && ./sqlitening user add ann --role admin --password-file pw.txt > /dev/null || exit 2
nohup ./sqlitening serve --address $ADDRESS --port $PORT > srv.txt 2>&1 < /dev/null &
echo $! > pid; sleep 1; cat srv.txt; grep -q Listening srv.txt
M
trap 'ssh $HOST "kill \$(cat $R/run/pid) 2> /dev/null; rm -rf $R"; rm -f $W/pw.txt' EXIT
ssh $HOST "rm -rf $R; mkdir -m 700 $R" && tar cz procs sldb migrate slerror codec engine sqlitening wire client server main examples security settings service admin tiko.toml -C $W server.sh | ssh $HOST "tar xz -C $R" || exit 2
ssh $HOST "zsh -lc 'bash $R/server.sh $MACTIKO $ADDRESS $PORT'" || exit 2
scp -q $HOST:$R/run/server.pem $HOST:$R/run/pw.txt $W/ || exit 2
fails( ) { grep -q "$2" $W/o.txt && echo "ok      $1: $(grep FAILED $W/o.txt | head -1 | cut -c1-170)" || { echo "FAILED  $1"; cat $W/o.txt; bad=1; }; }
echo wrong | $W/networkcheck.exe $ADDRESS ann $W/server.pem $PORT > $W/o.txt; fails "a wrong password is refused" "Access denied"
$W/networkcheck.exe $ADDRESS ann "" $PORT < $W/pw.txt > $W/o.txt; fails "without the certificate it does not connect" "FAILED  connect"
$W/networkcheck.exe $ADDRESS ann $W/server.pem $PORT < $W/pw.txt || bad=1
SQLITENING_PASSWORD=$(cat $W/pw.txt) $W/networkload.exe $ADDRESS ann $W/server.pem $PORT $SECONDS_ || bad=1
$W/networkcheck.exe $ADDRESS ann $W/server.pem $PORT wait < $W/pw.txt > $W/o.txt & C=$!
for i in $(seq 60); do grep -q 'Now stop' $W/o.txt && break; sleep .5; done; sleep 1
ssh $HOST "kill -INT \$(cat $R/run/pid); for i in 1 2 3 4 5 6 7 8 9 10; do kill -0 \$(cat $R/run/pid) 2> /dev/null || break; sleep .5; done; grep -v INFO $R/run/srv.txt; tail -1 $R/run/srv.txt"
wait $C || bad=1; grep broken $W/o.txt || { cat $W/o.txt; bad=1; }
[ $bad = 0 ] && echo "Everything passed." || echo "FAILED"
exit $bad
