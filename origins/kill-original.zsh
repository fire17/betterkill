# Override kill to accept a PORT or process name; otherwise pass through to /bin/kill.
kill() {
  if [[ $# -eq 1 && "$1" != -* ]]; then
    if [[ "$1" =~ ^[0-9]+$ ]]; then
      local pids
      pids=$(lsof -ti:"$1" || true)
      if [[ -z "$pids" ]]; then
        echo "No process running on port $1"
        return 0
      fi

      /bin/kill -9 $pids || true
      local after
      after=$(lsof -ti:"$1" || true)
      if [[ -z "$after" ]]; then
        echo "Killed process(es) on port $1"
        return 0
      fi

      echo "Failed to kill process(es) on port $1"
      return 1
    fi

    # Not a port number: treat as process name
    local name_pids
    name_pids=$(pgrep -f "$1" || true)
    if [[ -z "$name_pids" ]]; then
      echo "No process found matching name $1"
      return 0
    fi

    /bin/kill -9 $name_pids || true
    local after_name
    after_name=$(pgrep -f "$1" || true)
    if [[ -z "$after_name" ]]; then
      echo "Killed process(es) matching name $1"
      return 0
    fi

    echo "Failed to kill process(es) matching name $1"
    return 1
  fi

  /bin/kill "$@"
}
