#!/bin/bash
# A cable is pulled between a client and its server, and stays out: when does each side notice?
#
#   TIKO=/path/to/tiko bash tests/network_cut.sh [SECONDS]
#
# On Linux, from the folder that holds tiko.toml. Client and server run in two private networks with a bridge
# between them, which needs no administrator rights and touches no real network.
if [ -z "$SLCUT" ]; then
    export SLCUT=$(mktemp -d); trap 'rm -rf "${SLCUT:?}"' EXIT
    "${TIKO:-tiko}" -O2 main/main.tiko -x "$SLCUT/sqlitening" && "${TIKO:-tiko}" -O2 tests/networkcut.tiko -x "$SLCUT/networkcut" || exit 2
    unshare -Urnm --pid --fork --kill-child bash "$0" "${1:-60}"
    exit
fi
cd "$SLCUT" && mount -t proc proc /proc && ip link set lo up || exit 2
unshare -n sleep 1000 & A=$!
unshare -n sleep 1000 & B=$!
sleep .3
ip link add br0 type bridge && ip link set br0 up
for x in A B; do ip link add v$x type veth peer name eth0 netns ${!x}; ip link set v$x master br0; ip link set v$x up; done
server() { nsenter -t $A -n "$@"; }
client() { nsenter -t $B -n "$@"; }
server ip addr add 10.9.0.1/24 dev eth0; server ip link set eth0 up; server ip link set lo up
client ip addr add 10.9.0.2/24 dev eth0; client ip link set eth0 up; client ip link set lo up
./sqlitening init > /dev/null; sed -i 's/^createDatabases = false/createDatabases = true/' sqlitening.toml
./sqlitening cert create --name 10.9.0.1 > /dev/null
export SQLITENING_PASSWORD=$(head -c 12 /dev/urandom | od -An -tx1 | tr -d ' \n')
echo -n "$SQLITENING_PASSWORD" | ./sqlitening user add ann --role admin --password-file - > /dev/null
server ./sqlitening serve --address 0.0.0.0 --port 5000 > server.txt 2>&1 &
sleep 1
client ./networkcut hold 10.9.0.1 ann server.pem 5000 > client.txt 2>&1 & H=$!
for i in $(seq 50); do grep -q READY client.txt && break; sleep .2; done
sleep 2; ip link set vA nomaster; echo "$(date +%T)  the cable is out"
server ./networkcut watch 5000 $1; a=$?
wait $H; b=$?
cat client.txt; [ $a = 0 ] && [ $b = 0 ] && echo "Both sides noticed." || { cat server.txt; echo FAILED; exit 1; }
