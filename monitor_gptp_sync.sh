#!/usr/bin/env bash
# Monitor gPTP timestamp sync between AM263P (UART ACM0) and this PC.
# Usage: ./monitor_gptp_sync.sh
set -u

IFACE="${IFACE:-enp0s31f6}"
PORT="${PORT:-/dev/ttyACM0}"
BAUD="${BAUD:-115200}"
AM_LOG="${AM_LOG:-/tmp/am_gptp_uart_acm0.log}"
PTP_LOG="${PTP_LOG:-/tmp/ptp4l.log}"
PHC_LOG="${PHC_LOG:-/tmp/phc2sys2.log}"
LOGGER="${LOGGER:-/tmp/am_serial_log.py}"
REFRESH="${REFRESH:-1}"

if [[ ! -f "$PHC_LOG" ]]; then
    PHC_LOG="/tmp/phc2sys.log"
fi

# Start the serial logger if it is not already running.
if [[ -f "$LOGGER" ]] && ! pgrep -f "python3 $LOGGER --port $PORT" >/dev/null 2>&1; then
    setsid nohup python3 "$LOGGER" --port "$PORT" --out "$AM_LOG" \
        >/tmp/am_serial_console.log 2>&1 </dev/null &
    sleep 0.5
fi

last_gm=""
last_phc=""
last_sync=""
last_rate=""

while true; do
    now="$(date '+%Y-%m-%d %H:%M:%S.%N %Z')"
    gm_line="$(grep -a 'assuming the grand master role' "$PTP_LOG" 2>/dev/null | tail -1)"
    phc_line="$(grep -a 'sys offset' "$PHC_LOG" 2>/dev/null | tail -1)"
    diff_line="$(grep -a 'GMdiff=' "$AM_LOG" 2>/dev/null | tail -1)"
    sync_line="$(grep -a 'gmsync=' "$AM_LOG" 2>/dev/null | tail -1)"
    rate_line="$(grep -a 'stable rate' "$AM_LOG" 2>/dev/null | tail -1)"
    stable_line="$(grep -a 'gm_stable_proc' "$AM_LOG" 2>/dev/null | tail -1)"
    link_line="$(ethtool "$IFACE" 2>/dev/null | grep 'Link detected' | head -1)"

    phc_ns="$(printf '%s\n' "$phc_line" | sed -n 's/.*offset[[:space:]]*\([-0-9][0-9]*\)[[:space:]]*s[0-9].*/\1/p' | tail -1)"
    gm_ns="$(printf '%s\n' "$diff_line" | sed -n 's/.*GMdiff=\([-0-9][0-9]*\)nsec.*/\1/p' | tail -1)"
    delta_ns=""
    if [[ -n "$phc_ns" && -n "$gm_ns" ]]; then
        delta_ns="$(awk -v p="$phc_ns" -v g="$gm_ns" 'BEGIN { d=p-g; if (d<0) d=-d; printf "%.0f", d }')"
    fi

    if [[ -n "$gm_line" ]]; then last_gm="$gm_line"; fi
    if [[ -n "$phc_line" ]]; then last_phc="$phc_line"; fi
    if [[ -n "$sync_line" ]]; then last_sync="$sync_line"; fi
    if [[ -n "$rate_line" ]]; then last_rate="$rate_line"; fi

    status="WAIT"
    if [[ -n "$delta_ns" ]]; then
        if [[ "$delta_ns" -lt 5000 ]]; then status="SYNCED (<5us)";
        elif [[ "$delta_ns" -lt 1000000 ]]; then status="OK (<1ms)";
        else status="WARN (>1ms)"; fi
    fi

    clear 2>/dev/null || true
    echo "=================================================================="
    echo " AM263P <-> PC gPTP SYNC MONITOR"
    echo "=================================================================="
    echo " PC time      : $now"
    echo " Link         : ${link_line:-no link info}"
    echo " Status       : $status"
    if [[ -n "$delta_ns" ]]; then
        echo " |AM - PC|    : ~${delta_ns} ns  (phc2sys offset - AM GMdiff)"
    else
        echo " |AM - PC|    : (chua co du lieu)"
    fi
    echo "------------------------------------------------------------------"
    echo " PC master    : ${last_gm:-chua thay 'assuming the grand master role'}"
    echo " PC PHC       : ${last_phc:-chua co log phc2sys}"
    echo " AM GMdiff    : ${diff_line:-chua co GMdiff}"
    echo " AM gmsync    : ${last_sync:-chua co gmsync}"
    echo " AM rate      : ${last_rate:-chua co 'stable rate'}"
    echo " AM GM stable : ${stable_line:-chua co gm_stable_proc}"
    echo "------------------------------------------------------------------"
    echo " Logs: $AM_LOG | $PTP_LOG | $PHC_LOG"
    echo " Ctrl-C de thoat."
    sleep "$REFRESH"
done
