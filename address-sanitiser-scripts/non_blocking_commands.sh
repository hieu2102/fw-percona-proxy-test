#!/bin/bash
# This script only test if valkey-cli write anything to stderr
## Begin user editable variables
VALKEY_HOST=localhost
VALKEY_PORT=7777
VALKEY_CLI_OPTS="-h ${VALKEY_HOST} -p ${VALKEY_PORT} --raw --no-auth-warning"
VALKEY_CMD="valkey-cli ${VALKEY_CLI_OPTS}"
TEST_FILE="$(dirname "$0")/../utils/data/non_blocking_commands.csv"
PROXY_BINARY="${PROXY_BINARY:-$(which valkey-proxy)}"
PROXY_CONF="${PROXY_CONF:-$(dirname "${0}")/proxy.conf}"
PROXY_LOG_FILE="valkey-proxy.log"
PROXY_PID=
LOG_FILE="proxy_asan_build.log"
ASAN_OPTIONS="verbosity=2:log_path=${LOG_FILE}"
export EXIT_ON_ERROR=${EXIT_ON_ERROR:-1}
## End user editable variables
#shellcheck source=/dev/null
source "$(dirname "${0}")/../utils/logging.sh"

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
function check_proxy_status() {
    output="$(pgrep -c "${PROXY_BINARY_NAME}")"
    if [[ $output -eq 0 ]]; then
        log "ERROR: valkey-proxy is not running"
        exit 1
    fi
}

function run_test() {
    test_group="${1:?"function called without specifying input"}"
    group_name="$(head -n 1 "${test_group}" | sed 's|# ||g')"
    log "INFO: Running test group ${group_name}"
    cat "${test_group}" | grep -v "# ${group_name}" | while read -r line; do
        check_proxy_status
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
}

start_proxy
log "INFO: Execute FLUSHALL before running tests"
$VALKEY_CMD FLUSHALL SYNC

# create a tempdir to hold test groups
tmpdir="$(mktemp -d)"
csplit -s -z -f "${tmpdir}/part_" "${TEST_FILE}" '/^#/' '{*}'

for file in "${tmpdir}"/part_*; do
    run_test "${file}"
done
kill_proxy
