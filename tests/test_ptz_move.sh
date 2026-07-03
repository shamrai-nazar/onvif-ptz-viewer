#!/usr/bin/env bash
# Тести для ptz_move.py: перевіряють, що аргумент velocity реально долітає
# в тіло ONVIF-запиту, через фейковий HTTP-сервер (без реальної камери).
set -u

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FAILURES=0
PORT=18899

start_server() {
    local capture="$1"
    python3 "$PROJECT_DIR/tests/fake_onvif_server.py" "$capture" "$PORT" &
    SERVER_PID=$!
    sleep 0.3
}

stop_server() {
    kill "$SERVER_PID" 2>/dev/null
    wait "$SERVER_PID" 2>/dev/null
}

test_explicit_velocity_argument_is_used() {
    local capture; capture="$(mktemp)"
    start_server "$capture"

    python3 "$PROJECT_DIR/ptz_move.py" 127.0.0.1 "$PORT" PROFILE_000 left 0.05 0.9 >/dev/null 2>&1

    stop_server

    if grep -q 'x="-0.9"' "$capture"; then
        echo "PASS: явно переданий velocity потрапляє в тіло запиту"
    else
        echo "FAIL: явно переданий velocity не знайдено в тілі запиту"
        cat "$capture"
        FAILURES=$((FAILURES + 1))
    fi
    rm -f "$capture"
}

test_default_velocity_used_when_omitted() {
    local capture; capture="$(mktemp)"
    start_server "$capture"

    python3 "$PROJECT_DIR/ptz_move.py" 127.0.0.1 "$PORT" PROFILE_000 left 0.05 >/dev/null 2>&1

    stop_server

    if grep -q 'x="-0.7"' "$capture"; then
        echo "PASS: дефолтний velocity (0.7) використовується, якщо аргумент не переданий"
    else
        echo "FAIL: дефолтний velocity не знайдено в тілі запиту"
        cat "$capture"
        FAILURES=$((FAILURES + 1))
    fi
    rm -f "$capture"
}

test_explicit_velocity_argument_is_used
test_default_velocity_used_when_omitted

if [ "$FAILURES" -gt 0 ]; then
    echo "$FAILURES тест(ів) провалено"
    exit 1
fi
echo "Усі тести пройдено"
