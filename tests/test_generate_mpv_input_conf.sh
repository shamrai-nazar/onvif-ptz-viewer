#!/usr/bin/env bash
# Тести для camera-viewer.sh (без фізичної камери/mpv).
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
    output="$(timeout 2 bash -c "source '$PROJECT_DIR/camera-viewer.sh'; declare -F generate_mpv_input_conf >/dev/null && echo FUNCTIONS_LOADED")"
    assert_eq "FUNCTIONS_LOADED" "$output" "source не запускає основну логіку, функції доступні"
}

test_source_does_not_run_main_logic

# Джерелимо напряму, щоб мати доступ до generate_mpv_input_conf() у поточній оболонці.
source "$PROJECT_DIR/camera-viewer.sh"

test_defaults_when_no_keybindings_file() {
    local tmpdir; tmpdir="$(mktemp -d)"
    CONFIG_DIR="$tmpdir"
    PTZ_SCRIPT="/fake/ptz_move.sh"
    KEYBINDINGS_FILE="$CONFIG_DIR/keybindings.conf"
    rm -f "$KEYBINDINGS_FILE"

    generate_mpv_input_conf

    local content expected
    content="$(cat "$CONFIG_DIR/mpv-input.conf")"
    expected='MBTN_BACK run "/fake/ptz_move.sh" "left"
MBTN_FORWARD run "/fake/ptz_move.sh" "right"
WHEEL_UP run "/fake/ptz_move.sh" "up"
WHEEL_DOWN run "/fake/ptz_move.sh" "down"'

    assert_eq "$expected" "$content" "дефолтні прив'язки, коли keybindings.conf відсутній"
    rm -rf "$tmpdir"
}

test_override_from_keybindings_file() {
    local tmpdir; tmpdir="$(mktemp -d)"
    CONFIG_DIR="$tmpdir"
    PTZ_SCRIPT="/fake/ptz_move.sh"
    KEYBINDINGS_FILE="$CONFIG_DIR/keybindings.conf"
    cat > "$KEYBINDINGS_FILE" <<'EOF'
a=left
b=right
EOF

    generate_mpv_input_conf

    local content expected
    content="$(cat "$CONFIG_DIR/mpv-input.conf")"
    expected='a run "/fake/ptz_move.sh" "left"
b run "/fake/ptz_move.sh" "right"
WHEEL_UP run "/fake/ptz_move.sh" "up"
WHEEL_DOWN run "/fake/ptz_move.sh" "down"'

    assert_eq "$expected" "$content" "часткове перевизначення з keybindings.conf, решта — дефолти"
    rm -rf "$tmpdir"
}

test_invalid_direction_falls_back_to_default() {
    local tmpdir; tmpdir="$(mktemp -d)"
    CONFIG_DIR="$tmpdir"
    PTZ_SCRIPT="/fake/ptz_move.sh"
    KEYBINDINGS_FILE="$CONFIG_DIR/keybindings.conf"
    cat > "$KEYBINDINGS_FILE" <<'EOF'
x=diagonal
c=up
EOF

    generate_mpv_input_conf

    local content expected
    content="$(cat "$CONFIG_DIR/mpv-input.conf")"
    expected='MBTN_BACK run "/fake/ptz_move.sh" "left"
MBTN_FORWARD run "/fake/ptz_move.sh" "right"
c run "/fake/ptz_move.sh" "up"
WHEEL_DOWN run "/fake/ptz_move.sh" "down"'

    assert_eq "$expected" "$content" "невалідний напрямок ігнорується, валідний рядок застосовується"
    rm -rf "$tmpdir"
}

test_no_trailing_newline_last_line_processed() {
    local tmpdir; tmpdir="$(mktemp -d)"
    CONFIG_DIR="$tmpdir"
    PTZ_SCRIPT="/fake/ptz_move.sh"
    KEYBINDINGS_FILE="$CONFIG_DIR/keybindings.conf"
    printf 'a=left\nb=right' > "$KEYBINDINGS_FILE"

    generate_mpv_input_conf

    local content expected
    content="$(cat "$CONFIG_DIR/mpv-input.conf")"
    expected='a run "/fake/ptz_move.sh" "left"
b run "/fake/ptz_move.sh" "right"
WHEEL_UP run "/fake/ptz_move.sh" "up"
WHEEL_DOWN run "/fake/ptz_move.sh" "down"'

    assert_eq "$expected" "$content" "остання строка без переводу на новий рядок обробляється коректно"
    rm -rf "$tmpdir"
}

test_last_line_wins_on_duplicate_direction() {
    local tmpdir; tmpdir="$(mktemp -d)"
    CONFIG_DIR="$tmpdir"
    PTZ_SCRIPT="/fake/ptz_move.sh"
    KEYBINDINGS_FILE="$CONFIG_DIR/keybindings.conf"
    cat > "$KEYBINDINGS_FILE" <<'EOF'
a=left
b=left
EOF

    generate_mpv_input_conf

    local content expected
    content="$(cat "$CONFIG_DIR/mpv-input.conf")"
    expected='b run "/fake/ptz_move.sh" "left"
MBTN_FORWARD run "/fake/ptz_move.sh" "right"
WHEEL_UP run "/fake/ptz_move.sh" "up"
WHEEL_DOWN run "/fake/ptz_move.sh" "down"'

    assert_eq "$expected" "$content" "при дублюванні напрямку перемагає остання строка"
    rm -rf "$tmpdir"
}

test_resolve_messages_uk_by_default() {
    LANG_UI="uk"
    resolve_messages
    assert_eq "Камера" "${MSG[mpv_title]}" "LANG_UI=uk обирає українські рядки"
}

test_resolve_messages_en() {
    LANG_UI="en"
    resolve_messages
    assert_eq "Camera" "${MSG[mpv_title]}" "LANG_UI=en обирає англійські рядки"
}

test_resolve_messages_unknown_falls_back_to_uk() {
    LANG_UI="fr"
    resolve_messages
    assert_eq "Камера" "${MSG[mpv_title]}" "невідома LANG_UI повертається до української"
}

test_defaults_when_no_keybindings_file
test_override_from_keybindings_file
test_invalid_direction_falls_back_to_default
test_no_trailing_newline_last_line_processed
test_last_line_wins_on_duplicate_direction
test_resolve_messages_uk_by_default
test_resolve_messages_en
test_resolve_messages_unknown_falls_back_to_uk

if [ "$FAILURES" -gt 0 ]; then
    echo "$FAILURES тест(ів) провалено"
    exit 1
fi
echo "Усі тести пройдено"
