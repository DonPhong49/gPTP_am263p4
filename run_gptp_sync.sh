#!/usr/bin/env bash
# Load AM263P gPTP app if needed, start PC gPTP master, then open the live monitor.
# Usage: ./run_gptp_sync.sh
set -u

PROJ="/home/mrb49/workspace_ccstheia/gptp_app_am263px-lp-dp83869_am263px-lp_r5fss0-0_freertos_ti-arm-clang"
CCXML="$PROJ/targetConfigs/AM263Px.ccxml"
OUT="$PROJ/Release/gptp_app_am263px-lp-dp83869_am263px-lp_r5fss0-0_freertos_ti-arm-clang.out"
LOADTI="/home/mrb49/ti/ccs2100/ccs/ccs_base/scripting/examples/loadti/loadti.sh"
MON="/home/mrb49/workspace_ccstheia/monitor_gptp_sync.sh"
PORT="${PORT:-/dev/ttyACM0}"
AM_LOG="${AM_LOG:-/tmp/am_gptp_uart_acm0.log}"
IFACE="${IFACE:-enp0s31f6}"

# 1) UART logger
if ! pgrep -f "python3 /tmp/am_serial_log.py --port $PORT" >/dev/null 2>&1; then
    echo "[RUN] Start UART logger $PORT @ 115200 -> $AM_LOG"
    setsid nohup python3 /tmp/am_serial_log.py --port "$PORT" --out "$AM_LOG" \
        >/tmp/am_serial_console.log 2>&1 </dev/null &
    sleep 0.5
fi

# 2) AM app alive? Recent gmsync line and log updated within 20s
alive=0
if [[ -f "$AM_LOG" ]] && tail -n 300 "$AM_LOG" 2>/dev/null | grep -qa 'gmsync=true'; then
    if (( $(date +%s) - $(stat -c %Y "$AM_LOG") < 20 )); then
        alive=1
    fi
fi

if (( alive == 0 )); then
    echo "[RUN] AM app chua chay (hoac log cu) -> nap qua XDS110/JTAG..."
    "$LOADTI" -c "$CCXML" -cpu Cortex_R5_0 -r -a "$OUT" > /tmp/loadti_run.log 2>&1
    sleep 6
    if ! tail -n 300 "$AM_LOG" 2>/dev/null | grep -qa 'TSN CPSW App'; then
        echo "[RUN] Khong thay banner app tren $PORT."
        echo "[RUN] Kiem tra nguon/cap board; neu vua nap lai nhieu lan, hay power-cycle board roi chay lai."
        tail -25 /tmp/loadti_run.log 2>/dev/null
        exit 1
    fi
fi

# 3) PC gPTP master
if ! pgrep -x ptp4l >/dev/null 2>&1 || ! pgrep -x phc2sys >/dev/null 2>&1; then
    echo "[RUN] Khoi dong ptp4l + phc2sys (pkexec se hoi mat khau)..."
    /usr/bin/pkexec bash -c '
        cp /tmp/gptp-master.cfg /etc/linuxptp/gptp-master.cfg
        pkill -x ptp4l 2>/dev/null || true
        pkill -x phc2sys 2>/dev/null || true
        nohup phc2sys -s CLOCK_REALTIME -c enp0s31f6 -O 0 -L 0 -m > /tmp/phc2sys2.log 2>&1 &
        sleep 1
        nohup ptp4l -i enp0s31f6 -f /etc/linuxptp/gptp-master.cfg -m -l 6 -q > /tmp/ptp4l.log 2>&1 &
    '
    sleep 2
fi

# 4) Live monitor
exec "$MON"
