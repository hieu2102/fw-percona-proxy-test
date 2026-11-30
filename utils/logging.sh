#!/bin/bash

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
    PASSED* | SUCCESS*) COLOR=$GREEN ;;
    INFO*) COLOR=$YELLOW ;;
    DEBUG*) COLOR=$DIM ;;
    *) COLOR=$NC ;;
    esac
    printf "${CUR_TIME} : ${COLOR}$1${NC}\n"
}
