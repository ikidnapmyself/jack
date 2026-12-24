#!/usr/bin/env bats

load test_helper

setup() {
  setup_stubs
  export JACK_UNAME=Linux
  stub_cmd docker ''
  stub_cmd ss 'cat <<"OUT"
State  Recv-Q Send-Q Local Address:Port Peer Address:Port Process
LISTEN 0 4096 0.0.0.0:22 0.0.0.0:*
LISTEN 0 4096 [::]:22 [::]:*
LISTEN 0 4096 127.0.0.53%lo:53 0.0.0.0:*
LISTEN 0 511 127.0.0.1:3000 0.0.0.0:* users:(("next server",pid=7,fd=3))
LISTEN 0 511 [::1]:3001 [::]:*
LISTEN 0 511 *:8080 *:*
LISTEN 0 511 10.0.0.5:5432 0.0.0.0:*
LISTEN 0 511 [::ffff:127.0.0.1]:9000 *:*
LISTEN 0 511 203.0.113.9:9100 0.0.0.0:*
OUT'
}

teardown() {
  stop_listener
}

rows() {
  JACK_FORMAT=json "$JACK" port exposed "$@" | jq -r 'select(.block == "row") | .cells | join(" ")'
}

@test "exposed classifies addresses and merges IPv4 with IPv6" {
  run rows
  [ "$output" = "22 open * -
53 local 127.0.0.53 -
3000 local 127.0.0.1 next server
3001 local ::1 -
5432 private 10.0.0.5 -
8080 open * -
9000 local 127.0.0.1 -
9100 open 203.0.113.9 -" ]
}

@test "exposed lists the non-local ports in the verdict and exits 0" {
  run "$JACK" port exposed
  [ "$status" -eq 0 ]
  [[ "$output" == *"listening beyond this machine: 22, 5432, 8080, 9100"* ]]
}

@test "exposed with a local port exits 0" {
  run "$JACK" port exposed 3000
  [ "$status" -eq 0 ]
  [[ "$output" == *"only reachable from this machine"* ]] || false
  [[ "$output" != *"8080"* ]]
}

@test "exposed with an open, private or unused port exits 1" {
  run "$JACK" port exposed 8080
  [ "$status" -eq 1 ]
  run "$JACK" port exposed 5432
  [ "$status" -eq 1 ]
  run "$JACK" port exposed 4444
  [ "$status" -eq 1 ]
  [[ "$output" == *"no TCP listeners on port 4444"* ]]
}

@test "exposed names containers, expands ranges and skips unpublished and udp ports" {
  stub_cmd docker 'echo "relay|127.0.0.1:3000->3000/tcp, 9999/tcp"
echo "web|0.0.0.0:8080-8081->80-81/tcp, [::]:8080-8081->80-81/tcp, :::7001->7001/tcp, 0.0.0.0:7000->7000/udp"'
  run rows
  [[ "$output" == *"3000 local 127.0.0.1 docker:relay"* ]] || false
  [[ "$output" == *"8080 open * docker:web"* ]] || false
  [[ "$output" == *"8081 open * docker:web"* ]] || false
  [[ "$output" == *"7001 open * docker:web"* ]] || false
  [[ "$output" != *"9999"* ]] || false
  [[ "$output" != *"7000"* ]]
}

@test "exposed suggests a loopback mapping for an open Docker port" {
  stub_cmd docker 'echo "web|0.0.0.0:8080->80/tcp"'
  run "$JACK" port exposed 8080
  [ "$status" -eq 1 ]
  [[ "$output" == *"127.0.0.1:8080:<container port>"* ]]
}

@test "exposed still works without docker access and says so" {
  stub_cmd docker 'echo "permission denied while trying to connect" >&2; exit 1'
  run "$JACK" port exposed 3000
  [ "$status" -eq 0 ]
  [[ "$output" == *"no access to docker"* ]]
}

@test "exposed fails when sockets cannot be read" {
  stub_cmd ss 'exit 1'
  run "$JACK" port exposed
  [ "$status" -eq 1 ]
  [[ "$output" == *"ss failed"* ]]
}

@test "exposed reads netstat on macOS and names from lsof" {
  export JACK_UNAME=Darwin
  stub_cmd netstat 'cat <<"OUT"
tcp4 0 0 127.0.0.1.3000 *.* LISTEN
tcp6 0 0 *.5000 *.* LISTEN
tcp6 0 0 fe80::1%lo0.6000 *.* LISTEN
tcp4 0 0 192.168.1.5.50000 1.2.3.4.443 ESTABLISHED
OUT'
  stub_cmd lsof 'printf "p1\ncControl Center\nf3\nn*:5000\n"'
  run rows
  [ "$output" = "3000 local 127.0.0.1 -
5000 open * Control Center
6000 local fe80::1 -" ]
}

@test "exposed finds a real loopback listener" {
  unset JACK_UNAME
  rm "$STUB_DIR/ss"
  port="$(free_port)"
  start_listener "$port"
  run "$JACK" port exposed "$port"
  [ "$status" -eq 0 ]
  [[ "$output" == *"127.0.0.1"* ]]
}

@test "exposed and probe reject bad arguments" {
  run "$JACK" port exposed abc
  [ "$status" -eq 2 ]
  run "$JACK" port exposed 1 2
  [ "$status" -eq 2 ]
  run "$JACK" port probe example.test
  [ "$status" -eq 2 ]
  run "$JACK" port probe -e 80
  [ "$status" -eq 2 ]
  run "$JACK" port probe example.test 0
  [ "$status" -eq 2 ]
}

@test "probe tells an open port from a closed one" {
  unset JACK_UNAME
  port="$(free_port)"
  run "$JACK" port probe 127.0.0.1 "$port"
  [ "$status" -eq 1 ]
  [[ "$output" == *"not reachable from here"* ]] || false
  start_listener "$port"
  run "$JACK" port probe 127.0.0.1 "$port"
  [ "$status" -eq 0 ]
  [[ "$output" == *"reachable from here"* ]]
}

@test "probe does not report an unresolved host as closed" {
  stub_cmd nc 'echo "nc: getaddrinfo for host: Name or service not known" >&2; exit 1'
  run "$JACK" port probe nope.test 3000
  [ "$status" -eq 2 ]
  [[ "$output" == *"cannot resolve host"* ]]
}
