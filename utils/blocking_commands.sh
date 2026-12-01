#!/bin/bash
VALKEY_HOST=${VALKEY_HOST:-localhost}
VALKEY_PORT=${VALKEY_PORT:-7777}
VALKEY_CLI_OPTS="-h ${VALKEY_HOST} -p ${VALKEY_PORT} --raw -d \n"
VALKEY_CMD="valkey-cli ${VALKEY_CLI_OPTS}"

CHANNEL="${CHANNEL:-test_channel}"
PATTERN="${PATTERN:-test_*}"
execute_valkey_command() {
    local max_retries=3
    local retry_count=0
    local result

    while [ $retry_count -lt $max_retries ]; do
        result=$(${VALKEY_CMD} "$@" 2>&1)
        if [ $? -eq 0 ]; then
            log "DEBUG: $result"
            return 0
        fi
        log "WARNING: Command failed, retrying... (Attempt $((retry_count + 1)))"
        retry_count=$((retry_count + 1))
        sleep 1
    done

    log "ERROR: Valkey command failed after $max_retries attempts: $result" >&2
    return 1
}

publish_messages() {
    log "INFO: Publishing messages to channel '$CHANNEL' on port $VALKEY_PORT"
    execute_valkey_command PUBLISH "$CHANNEL" "Message 1"
    execute_valkey_command PUBLISH "$CHANNEL" "Message 2"
    execute_valkey_command PUBLISH "$CHANNEL" "Message 3"
    execute_valkey_command PUBLISH "$CHANNEL" "Message 4"
    execute_valkey_command PUBLISH "$CHANNEL" "Message 5"
}

subscribe_pattern() {
    log "INFO: Subscribing to pattern '$PATTERN' on port $VALKEY_PORT"
    timeout 5s ${VALKEY_CMD} PSUBSCRIBE "$PATTERN" &
    PSUB_PID=$!
    sleep 2
}

subscribe_channel() {
    log "INFO: Subscribing to channel '$CHANNEL' on port $VALKEY_PORT"
    timeout 5s ${VALKEY_CMD} SUBSCRIBE "$CHANNEL" &
    SUB_PID=$!
    sleep 2
}

unsubscribe_pattern() {
    log "INFO: Unsubscribing from pattern '$PATTERN' and channel '$CHANNEL' on port $VALKEY_PORT"
    execute_valkey_command PUNSUBSCRIBE "$PATTERN"
    execute_valkey_command UNSUBSCRIBE "$CHANNEL"
    sleep 2
}

perform_pubsub_commands() {
    log "INFO: Checking the number of subscribers to channel '$CHANNEL' on port $VALKEY_PORT"
    execute_valkey_command PUBSUB NUMSUB "$CHANNEL"

    log "INFO: Checking the number of pattern subscriptions on port $VALKEY_PORT"
    execute_valkey_command PUBSUB NUMPAT

    log "INFO: Listing all channels with active subscribers on port $VALKEY_PORT"
    execute_valkey_command PUBSUB CHANNELS
}

list_subscriptions() {
    log "INFO: Listing current subscriptions on port $VALKEY_PORT"
    execute_valkey_command PUBSUB CHANNELS
}

run_pubsub_test() {
    log "INFO: Testing Valkey PUB/SUB Commands on port $VALKEY_PORT"

    subscribe_pattern || return 1
    subscribe_channel || return 1
    sleep 2

    list_subscriptions || return 1
    publish_messages || return 1
    perform_pubsub_commands || return 1
    unsubscribe_pattern || return 1
    list_subscriptions || return 1

    log "SUCCESS: PUB/SUB Test complete"
    return 0
}

run_xread_test() {
    log "INFO: Testing Valkey XREAD Commands on port $VALKEY_PORT"

    # Create streams with valid IDs
    execute_valkey_command XADD mystream * field1 value1
    local stream_id=$(execute_valkey_command XADD mystream * field2 value2)

    # Test XREAD
    log "INFO: Testing XREAD"
    execute_valkey_command XREAD COUNT 2 STREAMS mystream 0-0

    # Test XREAD BLOCK
    log "INFO: Testing XREAD BLOCK (will timeout after 5 seconds)"
    timeout 5s ${VALKEY_CMD} XREAD BLOCK 5000 COUNT 1 STREAMS mystream $stream_id

    log "SUCCESS: XREAD Test complete"
}

run_xreadgroup_test() {
    log "INFO: Testing Valkey XREADGROUP Commands on port $VALKEY_PORT"

    # Create streams and consumer groups
    execute_valkey_command XADD order_stream * order 1
    execute_valkey_command XGROUP CREATE order_stream order_processors 0-0 MKSTREAM
    execute_valkey_command XADD notification_stream * notification 1
    execute_valkey_command XGROUP CREATE notification_stream notification_handlers 0-0 MKSTREAM
    execute_valkey_command XADD sensor_data * sensor 1
    execute_valkey_command XGROUP CREATE sensor_data sensor_analyzers 0-0 MKSTREAM
    execute_valkey_command XADD event_log1 * event 1
    execute_valkey_command XADD event_log2 * event 1
    execute_valkey_command XGROUP CREATE event_log1 event_handlers 0-0 MKSTREAM
    execute_valkey_command XGROUP CREATE event_log2 event_handlers 0-0 MKSTREAM
    execute_valkey_command XADD audit_log * audit 1
    execute_valkey_command XGROUP CREATE audit_log audit_reviewers 0-0 MKSTREAM

    # Test XREADGROUP commands
    log "INFO: Testing XREADGROUP"
    execute_valkey_command XREADGROUP GROUP order_processors worker1 COUNT 10 STREAMS order_stream ">"
    timeout 5s ${VALKEY_CMD} XREADGROUP GROUP notification_handlers mobile_app BLOCK 5000 COUNT 10 STREAMS notification_stream ">"
    execute_valkey_command XREADGROUP GROUP sensor_analyzers analyzer1 NOACK STREAMS sensor_data ">"
    execute_valkey_command XREADGROUP GROUP event_handlers web_server COUNT 10 STREAMS event_log1 event_log2 ">" ">"
    execute_valkey_command XREADGROUP GROUP audit_reviewers admin2 COUNT 10 STREAMS audit_log 0-0

    log "SUCCESS: XREADGROUP Test complete"
}

run_other_commands() {
    log "INFO: Testing other Valkey commands on port $VALKEY_PORT"

    execute_valkey_command SET key1 value1
    execute_valkey_command GET key1
    execute_valkey_command HSET hash1 field1 value1
    execute_valkey_command HGET hash1 field1

    log "SUCCESS: Other commands test complete"
}
