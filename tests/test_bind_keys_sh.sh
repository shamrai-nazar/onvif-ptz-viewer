#!/usr/bin/env bash
# Тести для bind_keys.sh (без реального mpv).
set -u

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FAILURES=0

assert_eq() {
    local expected="$1" actual="$2" msg="$3"
    if [ "$expected" != "$actual" ]; then
        echo "FAIL: $msg (очікував: '$expected', отримав: '$actual')"
        FAILURES=$((FAILURES + 1))
    else
        echo "PASS: $msg"
    fi
}

test_source_does_not_run_main_logic() {
    local output
    output="$(timeout 2 bash -c "source '$PROJECT_DIR/bind_keys.sh'; declare -F resolve_messages >/dev/null && echo FUNCTIONS_LOADED")"
    assert_eq "FUNCTIONS_LOADED" "$output" "source не запускає основну логіку, функції доступні"
}

test_source_does_not_run_main_logic

source "$PROJECT_DIR/bind_keys.sh"

test_resolve_messages_uk_by_default() {
    LANG_UI="uk"
    resolve_messages
    assert_eq "Прив'язка клавіш PTZ" "${MSG[mpv_title]}" "LANG_UI=uk обирає українські рядки"
}

test_resolve_messages_en() {
    LANG_UI="en"
    resolve_messages
    assert_eq "PTZ Key Binding" "${MSG[mpv_title]}" "LANG_UI=en обирає англійські рядки"
}

test_resolve_messages_unknown_falls_back_to_uk() {
    LANG_UI="fr"
    resolve_messages
    assert_eq "Прив'язка клавіш PTZ" "${MSG[mpv_title]}" "невідома LANG_UI повертається до української"
}

test_resolve_messages_uk_by_default
test_resolve_messages_en
test_resolve_messages_unknown_falls_back_to_uk

if [ "$FAILURES" -gt 0 ]; then
    echo "$FAILURES тест(ів) провалено"
    exit 1
fi
echo "Усі тести пройдено"
