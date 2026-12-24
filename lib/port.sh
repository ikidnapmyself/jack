JACK_DESC="List and kill processes on TCP ports"
JACK_ABOUT="Shows which program listens on which TCP port, and can stop it. Also shows which ports other machines can reach. Listing and checking are read-only. Killing ends a running program, so unsaved work inside it is lost."
JACK_DOC_list="List TCP listeners, optionally for one port"
JACK_DOC_exposed="Show which ports listen beyond this machine, Docker included, no sudo needed"
JACK_DOC_probe="Try to connect to a port on another machine, to check it from outside"
JACK_DOC_kill="Kill whatever listens on a port, SIGTERM then SIGKILL"
JACK_USAGE_list="[port]"
JACK_USAGE_exposed="[port]"
JACK_USAGE_probe="<host> <port>"
JACK_USAGE_kill="<port> [-y]"
JACK_ASK_list="no"
JACK_ASK_exposed="no"
JACK_INFO_list="Shows which program listens on which TCP port, with pid, user and full command. Give a port to look at just that one. Read-only. Useful when something says the port is already in use."
JACK_INFO_exposed="Shows the address every TCP port listens on. local means only this machine can connect. private means a private network address. open means every interface or a public address. A firewall may still block an open port, but ports published by Docker usually skip ufw. Give a port to check just that one, it exits 0 only when the port is local. Works without sudo, though programs of other users may show as a dash. Read-only."
JACK_INFO_probe="Opens a TCP connection to a host and port and closes it again, with a 3 second limit. Run it from a different machine than the server, otherwise the firewall is not tested. Exits 0 when the port is reachable, 1 when it is not and 2 when the host name does not resolve. Sends no data."
JACK_INFO_kill="Stops whatever listens on a port. Sends a polite stop first and a forced kill if the program ignores it for about 3 seconds. Shows what it will stop and asks first. Unsaved work in that program is lost."

_port_rows() {
  lsof -nP -iTCP -sTCP:LISTEN 2>/dev/null | awk -v want="${1:-}" '
    NR > 1 {
      p = $(NF - 1)
      sub(/.*:/, "", p)
      if (want == "" || p == want) print p, $2, $3
    }' | sort -n -u -k1,1 -k2,2
}

_port_cmdline() {
  ps -o command= -p "$1" 2>/dev/null
}

_port_pick_kill() {
  require_cmd lsof
  local port pid user
  _port_rows | awk '!seen[$1]++' | while read -r port pid user; do
    printf '%s  %s (pid %s, %s)\n' "$port" "$(ps -o comm= -p "$pid" | sed 's|.*/||')" "$pid" "$user"
  done
}

port_list() {
  require_cmd lsof
  if [ $# -gt 0 ]; then
    validate_port "$1"
  fi

  local rows port pid user
  rows="$(_port_rows "${1:-}")"
  if [ -z "$rows" ]; then
    echo "no TCP listeners${1:+ on port $1}" >&2
    return 1
  fi

  jack_table PORT:6 PID:7 USER:12 COMMAND
  while read -r port pid user; do
    jack_row "$port" "$pid" "$user" "$(_port_cmdline "$pid")"
  done <<< "$rows"
}

_port_docker_rows() {
  command -v docker >/dev/null 2>&1 || return 0
  local out
  if ! out="$(docker ps --format '{{.Names}}|{{.Ports}}' 2>&1)"; then
    case "$out" in
      *"permission denied"*) echo "no access to docker, published ports may be missing or unnamed" >&2 ;;
    esac
    return 0
  fi
  printf '%s\n' "$out" | awk -F'|' '{
    n = split($2, maps, ", ")
    for (i = 1; i <= n; i++) {
      if (maps[i] !~ /->.*\/tcp$/) continue
      host = maps[i]
      sub(/->.*/, "", host)
      ports = host
      sub(/.*:/, "", ports)
      addr = substr(host, 1, length(host) - length(ports))
      last = split(ports, range, "-")
      for (p = range[1] + 0; p <= range[last] + 0; p++) print 2, addr p, "docker:" $1
    }
  }'
}

# lsof without root only sees your own processes, so sockets come from ss or netstat.
_port_socket_rows() {
  local os="${JACK_UNAME:-$(uname -s)}" out
  case "$os" in
    Linux)
      require_cmd ss
      out="$(ss -tlnp 2>/dev/null)" || die "ss failed"
      printf '%s\n' "$out" | awk '$1 == "LISTEN" {
        name = ""
        if (match($0, /users:\(\("[^"]*"/)) name = substr($0, RSTART + 9, RLENGTH - 10)
        print (name == "" ? 0 : 1), $4, (name == "" ? "-" : name)
      }'
      ;;
    Darwin)
      require_cmd netstat
      out="$(netstat -anW -p tcp 2>/dev/null)" || die "netstat failed"
      printf '%s\n' "$out" | awk '$6 == "LISTEN" { sub(/\.[0-9]+$/, ":&", $4); sub(/:\./, ":", $4); print 0, $4, "-" }'
      lsof -nP -iTCP -sTCP:LISTEN -Fcn 2>/dev/null | awk '
        /^c/ { name = substr($0, 2) }
        /^n/ { print 1, substr($0, 2), name }'
      ;;
    *) die "unsupported OS: $os" ;;
  esac
}

_port_exposure() {
  awk -v want="$1" '
    function reach(a) {
      if (a ~ /^127\./ || a == "::1") return "local"
      if (a ~ /^(10|192\.168|169\.254|172\.(1[6-9]|2[0-9]|3[01])|100\.(6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7]))\./) return "private"
      if (a ~ /^(fe[89ab]|f[cd])[0-9a-f]*:/) return "private"
      return "open"
    }
    {
      rank = $1
      port = addr = $2
      sub(/.*:/, "", port)
      if (want != "" && port != want) next
      addr = substr(addr, 1, length(addr) - length(port) - 1)
      gsub(/[][]/, "", addr)
      lo = (addr ~ /%lo[0-9]*$/)
      sub(/%.*/, "", addr)
      sub(/^::ffff:/, "", addr)
      if (addr == "" || addr == "0.0.0.0" || addr == "::") addr = "*"
      key = port " " addr
      if (lo) loop[key] = 1
      if (!(key in best) || rank > best[key]) {
        best[key] = rank
        sub(/^[^ ]+ [^ ]+ /, "")
        prog[key] = $0
      }
    }
    END {
      for (key in best) {
        split(key, k, " ")
        print key, (key in loop ? "local" : reach(k[2])), prog[key]
      }
    }' | sort -k1,1n -k2,2
}

port_exposed() {
  [ $# -le 1 ] || die_usage "usage: $(jack_usage port exposed)"
  [ $# -eq 0 ] || validate_port "$1"

  local sockets published rows port addr reach prog open docker_open
  sockets="$(_port_socket_rows)" || return 1
  published="$(_port_docker_rows)"
  rows="$(printf '%s\n%s\n' "$sockets" "$published" | grep . | _port_exposure "${1:-}")"
  if [ -z "$rows" ]; then
    echo "no TCP listeners${1:+ on port $1}" >&2
    return 1
  fi

  jack_table PORT:6 REACH:8 ADDRESS:24 PROGRAM
  while read -r port addr reach prog; do
    jack_row "$port" "$reach" "$addr" "$prog"
  done <<< "$rows"

  open="$(printf '%s\n' "$rows" | awk '$3 != "local" && !seen[$1]++ { printf "%s%s", sep, $1; sep = ", " }')"
  jack_gap
  if [ -z "$open" ]; then
    jack_kv Verdict:8 "only reachable from this machine" ok
    return 0
  fi
  jack_kv Verdict:8 "listening beyond this machine: $open" warn
  docker_open="$(printf '%s\n' "$rows" | awk '$3 == "open" && $4 ~ /^docker:/ { print $1; exit }')"
  if [ -n "$docker_open" ]; then
    jack_note "Docker ports usually skip ufw. To keep one local, publish it as 127.0.0.1:$docker_open:<container port>."
  fi
  [ $# -eq 0 ]
}

port_probe() {
  [ $# -eq 2 ] || die_usage "usage: $(jack_usage port probe)"
  case "$1" in
    ''|-*|*[!A-Za-z0-9.:_%-]*) die_usage "invalid host: $1" ;;
  esac
  validate_port "$2"
  require_cmd nc

  local out limit=-w
  [ "${JACK_UNAME:-$(uname -s)}" != Darwin ] || limit=-G
  if out="$(nc -zv "$limit" 3 "$1" "$2" 2>&1)"; then
    jack_kv "$1 port $2:0" "reachable from here" warn
    return 0
  fi
  case "$out" in
    *getaddrinfo*|*"not known"*|*"esolve"*|*"name resolution"*)
      echo "cannot resolve host: $1" >&2
      return 2
      ;;
  esac
  jack_kv "$1 port $2:0" "not reachable from here" ok
  return 1
}

_port_alive() {
  local state
  state="$(ps -o stat= -p "$1" 2>/dev/null)"
  [ -n "$state" ] && [ "${state#Z}" = "$state" ]
}

_port_terminate() {
  local pid="$1" err i

  if ! err="$(kill -TERM "$pid" 2>&1)"; then
    if _port_alive "$pid"; then
      echo "${RED}$pid: $err${RESET}" >&2
      return 2
    fi
    echo "$pid already gone"
    return 0
  fi

  for i in 1 2 3 4 5 6; do
    if ! _port_alive "$pid"; then
      echo "${GREEN}$pid terminated${RESET}"
      return 0
    fi
    sleep 0.5
  done

  kill -KILL "$pid" 2>/dev/null
  for i in 1 2 3 4 5; do
    _port_alive "$pid" || break
    sleep 0.2
  done
  if _port_alive "$pid"; then
    echo "${RED}$pid survived SIGKILL${RESET}" >&2
    return 1
  fi
  echo "${YELLOW}$pid killed with SIGKILL${RESET}"
}

port_kill() {
  require_cmd lsof

  local port="" assume_yes=0 arg
  for arg in "$@"; do
    case "$arg" in
      -y) assume_yes=1 ;;
      -*) die_usage "unknown option: $arg" ;;
      *)
        [ -z "$port" ] || die_usage "usage: $(jack_usage port kill)"
        port="$arg"
        ;;
    esac
  done
  [ -n "$port" ] || die_usage "usage: $(jack_usage port kill)"
  validate_port "$port"

  local pids pid count
  pids="$(_port_rows "$port" | awk '{print $2}' | sort -un)"
  if [ -z "$pids" ]; then
    echo "nothing listening on port $port" >&2
    return 1
  fi

  for pid in $pids; do
    printf '%s  %s  %s\n' "$pid" "$(ps -o user= -p "$pid" | tr -d ' ')" "$(_port_cmdline "$pid")"
  done

  count="$(printf '%s\n' "$pids" | wc -l | tr -d ' ')"
  if [ "$assume_yes" -eq 0 ]; then
    confirm "Kill $count process(es)?" || { echo "aborted" >&2; return 1; }
  fi

  local fresh live=""
  fresh="$(_port_rows "$port" | awk '{print $2}' | sort -un)"
  for pid in $pids; do
    case " $(echo $fresh) " in
      *" $pid "*) live="$live $pid" ;;
    esac
  done
  if [ -z "$live" ]; then
    echo "nothing listening on port $port" >&2
    return 1
  fi

  local rc failed=0 denied=0
  for pid in $live; do
    rc=0
    _port_terminate "$pid" || rc=$?
    case "$rc" in
      0) ;;
      2) failed=1; denied=1 ;;
      *) failed=1 ;;
    esac
  done

  if [ "$denied" -eq 1 ]; then
    echo "permission denied, try: sudo jack port kill $port -y" >&2
  fi
  return "$failed"
}
