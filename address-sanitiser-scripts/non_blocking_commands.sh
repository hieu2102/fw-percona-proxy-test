#!/bin/bash
# This file only test if valkey-cli write anything to stderr
## Begin user editable variables
VALKEY_HOST=localhost
VALKEY_PORT=7777
VALKEY_CLI_OPTS="-h ${VALKEY_HOST} -p ${VALKEY_PORT} --raw --no-auth-warning"
VALKEY_CMD="valkey-cli ${VALKEY_CLI_OPTS}"
PROXY_BINARY_NAME="valkey-proxy"
TEST_FILE="$(dirname "$0")/data/non_blocking_commands.csv"
export EXIT_ON_ERROR=${EXIT_ON_ERROR:-1}
## End user editable variables

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
MAGENTA='\033[0;35m'
BOLD='\033[1m'
DIM='\033[2m'
NC='\033[0m'

function log() {
    CUR_TIME="$(date)"
    case "${1}" in
    FAILED* | ERROR*) COLOR=$RED ;;
    PASSED* | SUCCESS*)
        COLOR=$GREEN
        ;;
    INFO*)
        COLOR=$YELLOW
        ;;
    DEBUG*)
        COLOR=$DIM
        ;;
    esac
    printf "${CUR_TIME} : ${COLOR}$1${NC}\n"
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

log "INFO: Execute FLUSHALL before running tests"
$VALKEY_CMD FLUSHALL SYNC

# create a tempdir to hold test groups
tmpdir="$(mktemp -d)"
csplit -s -z -f "${tmpdir}/part_" "${TEST_FILE}" '/^#/' '{*}'

for file in "${tmpdir}"/part_*; do
    run_test "${file}"
done
