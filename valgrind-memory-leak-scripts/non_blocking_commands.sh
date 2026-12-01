#!/bin/bash

VALKEY_HOST=localhost
VALKEY_PORT=7777
VALKEY_CLI_OPTS="-h ${VALKEY_HOST} -p ${VALKEY_PORT} --raw --no-auth-warning"
VALKEY_CMD="valkey-cli ${VALKEY_CLI_OPTS}"
TEST_FILE="$(dirname "$0")/../utils/data/non_blocking_commands.csv"
PROXY_BINARY="${PROXY_BINARY:-$(which valkey-proxy)}"
PROXY_CONF="${PROXY_CONF:-$(dirname "${0}")/proxy.conf}"
LOG_FILE="$(dirname "${0}")/proxy_valgrind_test.log"
VALGRIND_OPTS="--leak-check=full --show-leak-kinds=all --log-file=${LOG_FILE}"
MEMORY_LEAK_REPORT="memory_leak_report_non_blocking_commands.txt"
TEST_ITERATIONS=10
export EXIT_ON_ERROR=${EXIT_ON_ERROR:-1}
## End user editable variables
# shellcheck source=/dev/null
source "$(dirname "${0}")/../utils/logging.sh"
# shellcheck source=/dev/null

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
    test_group="${1:?"function called without specifying input"}"
    group_name="$(head -n 1 "${test_group}" | sed 's|# ||g')"
    log "INFO: Running test group: $group_name"

    valgrind ${VALGRIND_OPTS} "${PROXY_BINARY}" "${PROXY_CONF}" >proxy_${group_name}.log 2>&1 &
    local proxy_pid=$!
    if ! check_valkey_ping; then
        log "ERROR: valkey did not respond in time"
        kill $proxy_pid
        wait $proxy_pid
        return 1
    fi
    cat "${test_group}" | grep -v "# ${group_name}" | while read -r line; do
        cli_error="$(${VALKEY_CMD} ${line} 2>&1 >/dev/null)"
        # set +x
        if [[ -n "${cli_error}" ]]; then
            log "ERROR: Test '${line}' failed with error: '$cli_error'"
            if [[ ${EXIT_ON_ERROR} == 1 ]]; then
                kill -TERM $$
                exit 1
            fi
        else
            log "SUCCESS: Test '${line}' passed'"
        fi
    done

    if ! kill -TERM $proxy_pid; then
        log "ERROR: Failed to terminate Proxy"
        kill -9 $proxy_pid
    fi

    wait $proxy_pid
    parse_log_file "$group_name"
    mv "${LOG_FILE}" "${LOG_FILE}.${group_name}"
}

run_test() {
    # create a tempdir to hold test groups
    tmpdir="$(mktemp -d)"
    csplit -s -z -f "${tmpdir}/part_" "${TEST_FILE}" '/^#/' '{*}'

    for file in "${tmpdir}"/part_*; do
        run_test_group "${file}"
    done
}

run_test
