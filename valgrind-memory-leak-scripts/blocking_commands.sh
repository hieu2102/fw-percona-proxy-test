#!/bin/bash

PROXY_BINARY="${PROXY_BINARY:-$(which valkey-proxy)}"
PROXY_CONF="${PROXY_CONF:-$(dirname "${0}")/proxy.conf}"
LOG_FILE="$(dirname "${0}")/proxy_valgrind_test.log"
VALGRIND_OPTS="--leak-check=full --show-leak-kinds=all --log-file=${LOG_FILE}"
MEMORY_LEAK_REPORT="memory_leak_report_blocking_commands.txt"

export EXIT_ON_ERROR=${EXIT_ON_ERROR:-1}
## End user editable variables
# shellcheck source=/dev/null
source "$(dirname "${0}")/../utils/logging.sh"
# shellcheck source=/dev/null
source "$(dirname "${0}")/../utils/blocking_commands.sh"

parse_log_file() {
    sleep 10
    echo "Running test group: $1" >>$MEMORY_LEAK_REPORT
    awk '/LEAK SUMMARY:/,/suppressed:/' $LOG_FILE >>$MEMORY_LEAK_REPORT
    echo >>$MEMORY_LEAK_REPORT # Add a blank line for readability
}

check_valkey_ping() {
    local timeout=30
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

run_test_group() {
    local group_name="$1"

    log "INFO: Running test group: $group_name"

    valgrind ${VALGRIND_OPTS} "${PROXY_BINARY}" "${PROXY_CONF}" >build_output_${group_name}.log 2>&1 &
    local proxy_pid=$!

    if ! check_valkey_ping; then
        log "ERROR: valkey did not respond in time"
        kill $proxy_pid
        wait $proxy_pid
        return 1
    fi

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

    if ! kill -TERM $proxy_pid; then
        log "ERROR: Failed to terminate Proxy"
        kill -9 $proxy_pid
    fi

    wait $proxy_pid
    parse_log_file "$group_name"
    mv "${LOG_FILE}" "${LOG_FILE}.${group_name}"
}

# Run test groups
run_test_group "pubsub"
run_test_group "xread"
run_test_group "xreadgroup"
run_test_group "other"
