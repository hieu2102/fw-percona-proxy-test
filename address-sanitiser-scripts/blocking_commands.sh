#!/bin/bash

PROXY_BINARY="${PROXY_BINARY:-$(which valkey-proxy)}"
PROXY_CONF="${PROXY_CONF:-$(dirname "${0}")/proxy.conf}"
PROXY_LOG_FILE="valkey-proxy.log"
PROXY_PID=

LOG_FILE="proxy_asan_build.log"
ASAN_OPTIONS="verbosity=2:log_path=${LOG_FILE}"
export EXIT_ON_ERROR=${EXIT_ON_ERROR:-1}
## End user editable variables
# shellcheck source=/dev/null
source "$(dirname "${0}")/../utils/logging.sh"
# shellcheck source=/dev/null
source "$(dirname "${0}")/../utils/blocking_commands.sh"

check_valkey_ping() {
    local timeout=600
    local start_time=$(date +%s)
    while true; do
        if ${VALKEY_CMD} PING 2>/dev/null | grep -q "PONG"; then
            log "INFO: Valkey cluster is responsive"
            return 0
        fi
        if [ $(($(date +%s) - start_time)) -gt $timeout ]; then
            log "ERROR: Timed out waiting for Valkey cluster to respond"
            return 1
        fi
        sleep 1
    done
}
check_proxy_and_ping_valkey() {
    if ! check_valkey_ping; then
        log "ERROR: Valkey did not respond in time"
        return 1
    fi
}

start_proxy() {
    check_built_with_asan="$(ldd "${PROXY_BINARY}" | grep asan)"
    if [[ -z "${check_built_with_asan}" ]]; then
        log "ERROR: ${PROXY_BINARY} is not built with address sanitizer flag, exitting"
        exit 1
    fi
    if [[ ! -f "${PROXY_CONF}" ]]; then
        log "ERROR: no proxy.conf file found in '$(dirname "${PROXY_CONF}")/', exitting"
        exit 1
    fi
    ASAN_OPTIONS="${ASAN_OPTIONS}" nohup "${PROXY_BINARY}" "${PROXY_CONF}" >"${PROXY_LOG_FILE}" &
    PROXY_PID=$!
    check_proxy_and_ping_valkey
}

kill_proxy() {
    kill -TERM $PROXY_PID
    wait $PROXY_PID
    log "INFO: valkey-proxy running at PID $PROXY_PID terminated"
}

run_test_group() {
    local group_name="$1"
    echo "======================================"
    log "INFO: Running test group: $group_name"

    case "$group_name" in
    "pubsub")
        run_pubsub_test
        ;;
    "xread")
        run_xread_test
        ;;
    "xreadgroup")
        run_xreadgroup_test
        ;;
    "other")
        run_other_commands
        ;;
    *)
        log "ERROR: Unknown test group: $group_name"
        return 1
        ;;
    esac

    if ! check_proxy_and_ping_valkey; then
        log "ERROR: Proxy or Valkey failed after $group_name"
        return 1
    fi
}

# Run test groups
start_proxy
if ! check_proxy_and_ping_valkey; then
    log "ERROR: Unable to connect to Redis"
    exit 1
fi

if ! run_test_group "pubsub"; then
    log "ERROR: Tests for pubsub - Failed"
fi

if ! run_test_group "xread"; then
    log "ERROR: Tests for xread - Failed"
fi

if ! run_test_group "xreadgroup"; then
    log "ERROR: Tests for xreadgroup - Failed"
fi

if ! run_test_group "other"; then
    log "ERROR: Tests for other commands - Failed"
fi

kill_proxy
log "SUCCESS: Completed testing for all commands"
