#!/bin/bash
# Tests for the variable checks in railway-start.sh: bash test/railway-start.test.sh
# Sources the script without running main() and calls one function per case
# in a subshell, so no case can leak variables into the next.
set -u
SCRIPT="$(cd "$(dirname "$0")/.." && pwd)/railway-start.sh"
failures=0
cases=0

check() { # check <description> <expected> <actual>
  cases=$((cases + 1))
  if [[ "$2" == "$3" ]]; then
    printf 'ok   %s\n' "$1"
  else
    printf 'FAIL %s: expected [%s] got [%s]\n' "$1" "$2" "$3"
    failures=$((failures + 1))
  fi
}

run() { # run <env assignments...> -- <shell code>; prints the code's stdout only
  local assignments=()
  while [[ "$1" != "--" ]]; do assignments+=("$1"); shift; done
  shift
  env -i PATH="$PATH" ${assignments[@]+"${assignments[@]}"} RAILWAY_START_LIBRARY_ONLY=1 bash -c "source '$SCRIPT'; $1" 2>/dev/null
}

quiet='log() { :; }'

# PORT
check "default port" "20128" "$(run -- "$quiet; setup_network; echo \$PORT")"
check "valid port kept" "8080" "$(run PORT=8080 -- "$quiet; setup_network; echo \$PORT")"
check "leading zeros normalised" "8080" "$(run PORT=08080 -- "$quiet; setup_network; echo \$PORT")"
check "text port falls back" "20128" "$(run PORT=abc -- "$quiet; setup_network; echo \$PORT")"
check "port 0 falls back" "20128" "$(run PORT=0 -- "$quiet; setup_network; echo \$PORT")"
check "port 70000 falls back" "20128" "$(run PORT=70000 -- "$quiet; setup_network; echo \$PORT")"
check "live ws port falls back" "20128" "$(run PORT=20132 -- "$quiet; setup_network; echo \$PORT")"
check "API_PORT removed" "unset" "$(run API_PORT=20129 -- "$quiet; setup_network; echo \${API_PORT:-unset}")"
check "bad hostname falls back" "yes" "$(run OMNIROUTE_HOSTNAME=127.0.0.1 -- "$quiet; setup_network; [[ \$OMNIROUTE_HOSTNAME == :: || \$OMNIROUTE_HOSTNAME == 0.0.0.0 ]] && echo yes")"
check "0.0.0.0 kept" "0.0.0.0" "$(run OMNIROUTE_HOSTNAME=0.0.0.0 -- "$quiet; setup_network; echo \$OMNIROUTE_HOSTNAME")"

# Memory (container_limit_mb stubbed)
mem() { run "$@" -- "$quiet; container_limit_mb() { echo \$FAKE_LIMIT; }; setup_memory; echo \$OMNIROUTE_MEMORY_MB"; }
check "heap is half of 953 MB" "476" "$(mem FAKE_LIMIT=953)"
check "heap capped at 1024" "1024" "$(mem FAKE_LIMIT=8192)"
check "heap floor 160" "160" "$(mem FAKE_LIMIT=256)"
check "unknown limit uses 1024" "1024" "$(mem FAKE_LIMIT=)"
check "valid request kept" "2048" "$(mem FAKE_LIMIT=8192 OMNIROUTE_MEMORY_MB=2048)"
check "invalid request is automatic" "256" "$(mem FAKE_LIMIT=512 OMNIROUTE_MEMORY_MB=lots)"
check "too small request is automatic" "256" "$(mem FAKE_LIMIT=512 OMNIROUTE_MEMORY_MB=64)"

# Password
pw() { run "$@" -- "$quiet; random_hex() { echo RANDOM_LOCK; }; setup_password; echo \"\$RAILWAY_PASSWORD_STATE:\$INITIAL_PASSWORD:\${OMNIROUTE_PASSWORD:-gone}\""; }
check "valid password" "set:correct-horse-battery:gone" "$(pw OMNIROUTE_PASSWORD=correct-horse-battery)"
check "empty password locks" "locked:RANDOM_LOCK:gone" "$(pw OMNIROUTE_PASSWORD=)"
check "short password locks" "locked:RANDOM_LOCK:gone" "$(pw OMNIROUTE_PASSWORD=short)"
check "long password locks" "locked:RANDOM_LOCK:gone" "$(pw OMNIROUTE_PASSWORD="$(printf 'a%.0s' $(seq 1 201))")"
check "multi-line password locks" "locked:RANDOM_LOCK:gone" "$(pw OMNIROUTE_PASSWORD=$'line-one\nline-two')"
check "leading space locks" "locked:RANDOM_LOCK:gone" "$(pw OMNIROUTE_PASSWORD=' leading-space')"
check "placeholder locks" "locked:RANDOM_LOCK:gone" "$(pw OMNIROUTE_PASSWORD=ChangeMe)"
check "INITIAL_PASSWORD alias" "set:alias-password-1:gone" "$(pw INITIAL_PASSWORD=alias-password-1)"
check "OMNIROUTE_PASSWORD wins" "set:primary-password:gone" "$(pw OMNIROUTE_PASSWORD=primary-password INITIAL_PASSWORD=alias-password-1)"
check "200 characters accepted" "set" "$(run OMNIROUTE_PASSWORD="$(printf 'b%.0s' $(seq 1 200))" -- "$quiet; setup_password; echo \$RAILWAY_PASSWORD_STATE")"
check "random_hex is 64 hex chars" "64" "$(run -- 'h=$(random_hex); [[ $h =~ ^[0-9a-f]+$ ]] && echo ${#h}')"

# API key
key() { run "$@" -- "$quiet; setup_api_key; echo \"\${OMNIROUTE_API_KEY:-unset}:\$REQUIRE_API_KEY\""; }
check "valid key kept" "test-abcdefghijklmnopqrstuvwxyz0123:true" "$(key OMNIROUTE_API_KEY=test-abcdefghijklmnopqrstuvwxyz0123)"
check "short key dropped" "unset:true" "$(key OMNIROUTE_API_KEY=test-short)"
check "key with space dropped" "unset:true" "$(key OMNIROUTE_API_KEY='test-abcdefghij klmnopqrstuvwxyz0123')"
check "empty key" "unset:true" "$(key OMNIROUTE_API_KEY=)"
check "REQUIRE_API_KEY forced on" "unset:true" "$(key REQUIRE_API_KEY=false)"

# Booleans
check "is_true yes" "y" "$(run -- 'is_true " Yes " && echo y || echo n')"
check "is_true junk" "n" "$(run -- 'is_true maybe && echo y || echo n')"

printf '%d cases, %d failures\n' "$cases" "$failures"
(( failures == 0 ))
