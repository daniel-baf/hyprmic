#!/usr/bin/env bash
# Test suite for hyprmic. Every external command (easyeffects, pactl, pgrep,
# pkill, setsid, notify-send) is replaced by a stub that keeps its state in a
# scratch directory, so the tests never touch the real audio setup.
#
# Usage: tests/run.sh
set -u

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HYPRMIC="$ROOT/hyprmic"
PASS=0
FAIL=0
FAILED=()

# --------------------------------------------------------------------------
# Stubs
# --------------------------------------------------------------------------
make_stubs() {
    local bin="$1/bin"
    mkdir -p "$bin"

    cat >"$bin/easyeffects" <<'EOF'
#!/usr/bin/env bash
echo "$*" >>"$STATE/ee.log"
case "$1" in
    -b)
        case "$2" in
            3) cat "$STATE/bypass" ;;
            1|2) echo "$2" >"$STATE/bypass" ;;
        esac ;;
    --bypass-toggle)
        if [ "$(cat "$STATE/bypass")" = 1 ]; then echo 2 >"$STATE/bypass"; else echo 1 >"$STATE/bypass"; fi ;;
    -a) cat "$STATE/preset" ;;
    -l) echo "$2" >"$STATE/preset" ;;
    --microphone-monitoring)
        case "$2" in
            3) cat "$STATE/monitor" ;;
            1|2) echo "$2" >"$STATE/monitor" ;;
        esac ;;
    --microphone-monitoring-toggle)
        if [ "$(cat "$STATE/monitor")" = 1 ]; then echo 2 >"$STATE/monitor"; else echo 1 >"$STATE/monitor"; fi ;;
    --service-mode) touch "$STATE/running" ;;
    -q) rm -f "$STATE/running" ;;
esac
EOF

    cat >"$bin/pgrep" <<'EOF'
#!/usr/bin/env bash
[ -f "$STATE/running" ]
EOF

    cat >"$bin/setsid" <<'EOF'
#!/usr/bin/env bash
[ "$1" = "-f" ] && shift
"$@"
EOF

    cat >"$bin/pkill" <<'EOF'
#!/usr/bin/env bash
echo "$*" >>"$STATE/pkill.log"
EOF

    cat >"$bin/notify-send" <<'EOF'
#!/usr/bin/env bash
echo "$*" >>"$STATE/notify.log"
EOF

    cat >"$bin/pactl" <<'EOF'
#!/usr/bin/env bash
echo "$*" >>"$STATE/pactl.log"
case "$1" in
    get-default-source) echo "alsa_input.test-mic" ;;
    get-source-volume)
        v="$(cat "$STATE/volume")"
        echo "Volume: front-left: 1 /  ${v}% / 0.00 dB,   front-right: 1 /  ${v}% / 0.00 dB"
        echo "        balance 0.00" ;;
    set-source-volume) echo "${3%\%}" >"$STATE/volume" ;;
    get-source-mute) echo "Mute: $(cat "$STATE/mute")" ;;
    set-source-mute)
        if [ "$(cat "$STATE/mute")" = yes ]; then echo no >"$STATE/mute"; else echo yes >"$STATE/mute"; fi ;;
    list)
        echo "1	alsa_input.test-mic	PipeWire	s24le 2ch 48000Hz	RUNNING"
        [ -f "$STATE/running" ] && echo "2	easyeffects_source	PipeWire	float32le 2ch 48000Hz	RUNNING" ;;
esac
exit 0
EOF

    chmod +x "$bin"/*
}

# Fresh scratch environment for one test. Defaults: EasyEffects running,
# processing on, preset "Alpha", mic at 50 %, not muted, monitoring off.
setup() {
    T="$(mktemp -d)"
    export STATE="$T/state"
    mkdir -p "$STATE" "$T/data/presets" "$T/xdg-data" "$T/xdg-config"
    make_stubs "$T"
    touch "$STATE/running" "$STATE/ee.log" "$STATE/pkill.log" "$STATE/notify.log" "$STATE/pactl.log"
    echo 2 >"$STATE/bypass"
    echo Alpha >"$STATE/preset"
    echo 50 >"$STATE/volume"
    echo no >"$STATE/mute"
    echo 2 >"$STATE/monitor"
    echo '{"input":{"name":"alpha"}}' >"$T/data/presets/Alpha.json"
    echo '{"input":{"name":"beta"}}' >"$T/data/presets/Beta.json"
    export PATH="$T/bin:/usr/bin:/bin"
    export XDG_DATA_HOME="$T/xdg-data"
    export XDG_CONFIG_HOME="$T/xdg-config"
    export HYPRMIC_DATA_DIR="$T/data/presets"
    export HYPRMIC_PRESET="Alpha"
    export HYPRMIC_START_TIMEOUT=1
    unset HYPRMIC_SIGNAL HYPRMIC_NOTIFY HYPRMIC_SOURCE HYPRMIC_MENU HYPRMIC_LAUNCHERS
    PRESETS="$XDG_DATA_HOME/easyeffects/input"
    mkdir -p "$PRESETS"
    cp "$T/data/presets/"*.json "$PRESETS/"
}

teardown() { rm -rf "$T"; }

# run <args...>: runs hyprmic, captures OUT, ERR and RC.
run() {
    OUT="$("$HYPRMIC" "$@" 2>"$T/stderr")"
    RC=$?
    ERR="$(cat "$T/stderr")"
}

# --------------------------------------------------------------------------
# Assertions
# --------------------------------------------------------------------------
CURRENT=""
fail() { echo "    FAIL: $*"; CURRENT_FAILED=1; }
assert_eq() { [ "$1" = "$2" ] || fail "${3:-value}: expected [$2], got [$1]"; }
assert_contains() { case "$1" in *"$2"*) ;; *) fail "${3:-output}: [$1] does not contain [$2]" ;; esac; }
assert_not_contains() { case "$1" in *"$2"*) fail "${3:-output}: [$1] contains [$2]" ;; esac; }
json() { printf '%s' "$OUT" | jq -r "$1"; }

t() {
    CURRENT="$1"
    CURRENT_FAILED=0
    setup
    "$1"
    teardown
    if [ "$CURRENT_FAILED" = 0 ]; then
        PASS=$((PASS + 1)); echo "ok   $1"
    else
        FAIL=$((FAIL + 1)); FAILED+=("$1"); echo "FAIL $1"
    fi
}

# --------------------------------------------------------------------------
# Tests
# --------------------------------------------------------------------------
test_status_waybar_processing_on() {
    run status --waybar
    assert_eq "$RC" 0 "exit code"
    assert_eq "$(json .class)" on "class"
    assert_eq "$(json .alt)" on "alt"
    assert_contains "$(json .tooltip)" "Preset: Alpha" "tooltip"
    assert_contains "$(json .tooltip)" "Gain: 50%" "tooltip"
}

test_status_waybar_bypass() {
    echo 1 >"$STATE/bypass"
    run status --waybar
    assert_eq "$RC" 0 "exit code"
    assert_eq "$(json .class)" bypass "class"
    assert_contains "$(json .tooltip)" "Processing: off" "tooltip"
}

test_status_waybar_muted_wins_over_processing() {
    echo yes >"$STATE/mute"
    run status --waybar
    assert_eq "$(json .class)" muted "class"
}

test_status_waybar_offline_never_launches_easyeffects() {
    rm -f "$STATE/running"
    run status --waybar
    assert_eq "$RC" 0 "exit code"
    assert_eq "$(json .class)" offline "class"
    assert_eq "$(cat "$STATE/ee.log")" "" "easyeffects calls"
}

test_status_plain_text() {
    run status
    assert_eq "$RC" 0 "exit code"
    assert_contains "$OUT" "processing: on"
    assert_contains "$OUT" "preset: Alpha"
    assert_contains "$OUT" "gain: 50%"
    assert_contains "$OUT" "muted: no"
}

test_toggle_flips_bypass_and_refreshes_waybar() {
    run toggle
    assert_eq "$RC" 0 "exit code"
    assert_eq "$(cat "$STATE/bypass")" 1 "bypass state"
    assert_contains "$(cat "$STATE/pkill.log")" "-RTMIN+11 waybar" "waybar signal"
    assert_contains "$(cat "$STATE/notify.log")" "off" "notification"
}

test_signal_override() {
    export HYPRMIC_SIGNAL=14
    run toggle
    assert_contains "$(cat "$STATE/pkill.log")" "-RTMIN+14 waybar" "waybar signal"
}

test_notify_can_be_disabled() {
    export HYPRMIC_NOTIFY=0
    run toggle
    assert_eq "$(cat "$STATE/notify.log")" "" "notifications"
}

test_on_and_off_set_explicit_state() {
    run off
    assert_eq "$(cat "$STATE/bypass")" 1 "after off"
    run on
    assert_eq "$(cat "$STATE/bypass")" 2 "after on"
}

test_toggle_when_offline_fails_with_hint() {
    rm -f "$STATE/running"
    run toggle
    assert_eq "$RC" 1 "exit code"
    assert_contains "$ERR" "EasyEffects is not running (run: hyprmic start)" "stderr"
    assert_eq "$(cat "$STATE/ee.log")" "" "easyeffects calls"
}

test_preset_next_cycles_and_wraps() {
    run preset next
    assert_eq "$RC" 0 "exit code"
    assert_eq "$(cat "$STATE/preset")" Beta "first next"
    run preset next
    assert_eq "$(cat "$STATE/preset")" Alpha "wraps around"
}

test_preset_by_name() {
    run preset Beta
    assert_eq "$RC" 0 "exit code"
    assert_eq "$(cat "$STATE/preset")" Beta "loaded preset"
}

test_preset_unknown_name_is_rejected() {
    run preset Gamma
    assert_eq "$RC" 1 "exit code"
    assert_contains "$ERR" "unknown preset: Gamma" "stderr"
    assert_not_contains "$(cat "$STATE/ee.log")" "-l" "easyeffects calls"
}

test_preset_list_marks_current() {
    run preset list
    assert_eq "$RC" 0 "exit code"
    assert_contains "$OUT" "* Alpha"
    assert_contains "$OUT" "  Beta"
}

test_gain_relative_is_clamped_to_100() {
    echo 95 >"$STATE/volume"
    run gain +10
    assert_eq "$RC" 0 "exit code"
    assert_eq "$(cat "$STATE/volume")" 100 "volume"
}

test_gain_relative_is_clamped_to_0() {
    echo 5 >"$STATE/volume"
    run gain -10
    assert_eq "$(cat "$STATE/volume")" 0 "volume"
}

test_gain_absolute_and_show() {
    run gain 70
    assert_eq "$(cat "$STATE/volume")" 70 "volume"
    run gain
    assert_eq "$OUT" "70%" "shown gain"
}

test_gain_targets_configured_source() {
    export HYPRMIC_SOURCE=alsa_input.other
    run gain 60
    assert_contains "$(cat "$STATE/pactl.log")" "set-source-volume alsa_input.other 60%" "pactl call"
}

test_gain_rejects_garbage() {
    run gain loud
    assert_eq "$RC" 2 "exit code"
    assert_contains "$ERR" "invalid gain: loud" "stderr"
}

test_mute_toggles() {
    run mute
    assert_eq "$RC" 0 "exit code"
    assert_eq "$(cat "$STATE/mute")" yes "mute state"
}

test_monitor_toggles() {
    run monitor
    assert_eq "$RC" 0 "exit code"
    assert_eq "$(cat "$STATE/monitor")" 1 "monitor state"
}

test_install_presets_does_not_overwrite_without_force() {
    rm -f "$PRESETS"/*.json
    run install-presets
    assert_eq "$RC" 0 "exit code"
    assert_eq "$(cat "$PRESETS/Alpha.json")" '{"input":{"name":"alpha"}}' "copied preset"
    echo '{"mine":true}' >"$PRESETS/Alpha.json"
    run install-presets
    assert_eq "$(cat "$PRESETS/Alpha.json")" '{"mine":true}' "user edit kept"
    run install-presets --force
    assert_eq "$(cat "$PRESETS/Alpha.json")" '{"input":{"name":"alpha"}}' "forced overwrite"
}

test_start_when_offline_spawns_service_and_loads_preset() {
    rm -f "$STATE/running" "$PRESETS"/*.json
    echo Beta >"$STATE/preset"
    run start
    assert_eq "$RC" 0 "exit code"
    assert_contains "$(cat "$STATE/ee.log")" "--service-mode" "service started"
    assert_eq "$(cat "$STATE/preset")" Alpha "default preset loaded"
    assert_eq "$([ -f "$PRESETS/Beta.json" ] && echo yes)" yes "presets installed"
}

test_start_when_running_does_not_spawn_twice() {
    run start
    assert_eq "$RC" 0 "exit code"
    assert_not_contains "$(cat "$STATE/ee.log")" "--service-mode" "easyeffects calls"
}

test_config_file_sets_default_preset() {
    rm -f "$STATE/running"
    unset HYPRMIC_PRESET
    mkdir -p "$XDG_CONFIG_HOME/hyprmic"
    echo 'HYPRMIC_PRESET="Beta"' >"$XDG_CONFIG_HOME/hyprmic/config"
    run start
    assert_eq "$(cat "$STATE/preset")" Beta "preset from config file"
}

# menu_picks <pattern>...: the fake launcher picks, on its Nth call, the
# first line matching the Nth pattern (grep -E); with no pattern it cancels.
menu_picks() {
    {
        echo '#!/usr/bin/env bash'
        echo "n=\$(cat '$STATE/menu-count' 2>/dev/null || echo 0); echo \$((n+1)) > '$STATE/menu-count'"
        echo "echo \"\$@\" >> '$STATE/menu-args'"
        echo 'items="$(cat)"; printf "%s\n" "$items" >> "'"$STATE"'/menu-items"'
        echo 'case "$n" in'
        local i=0 pat
        for pat in "$@"; do
            echo "  $i) printf '%s\n' \"\$items\" | grep -m1 -E -- '$pat' ;;"
            i=$((i + 1))
        done
        echo '  *) exit 1 ;;'
        echo 'esac'
    } >"$T/bin/fake-menu"
    chmod +x "$T/bin/fake-menu"
    export HYPRMIC_MENU="$T/bin/fake-menu"
}

test_menu_toggles_processing() {
    menu_picks 'Processing'
    run menu
    assert_eq "$RC" 0 "exit code"
    assert_eq "$(cat "$STATE/bypass")" 1 "bypass state"
    assert_contains "$(cat "$STATE/menu-items")" "Processing: on" "menu shows state"
}

test_menu_changes_preset() {
    menu_picks 'Preset' '^Beta$'
    run menu
    assert_eq "$RC" 0 "exit code"
    assert_eq "$(cat "$STATE/preset")" Beta "loaded preset"
}

test_menu_sets_gain() {
    menu_picks 'Gain' '^70%$'
    run menu
    assert_eq "$(cat "$STATE/volume")" 70 "volume"
}

test_menu_mutes() {
    menu_picks 'mute'
    run menu
    assert_eq "$(cat "$STATE/mute")" yes "mute state"
}

test_menu_toggles_monitoring() {
    menu_picks 'Hearing yourself'
    run menu
    assert_eq "$(cat "$STATE/monitor")" 1 "monitor state"
}

test_menu_cancel_changes_nothing() {
    menu_picks
    run menu
    assert_eq "$RC" 0 "exit code"
    assert_eq "$(cat "$STATE/bypass")" 2 "bypass state"
    assert_not_contains "$(cat "$STATE/ee.log")" "-l" "no preset loaded"
    assert_eq "$(cat "$STATE/pkill.log")" "" "waybar not signalled"
}

test_menu_offers_start_when_offline() {
    rm -f "$STATE/running"
    menu_picks 'Start EasyEffects'
    run menu
    assert_eq "$RC" 0 "exit code"
    assert_contains "$(cat "$STATE/ee.log")" "--service-mode" "service started"
}

test_menu_uses_the_first_installed_launcher() {
    unset HYPRMIC_MENU
    export HYPRMIC_LAUNCHERS="no-such-launcher rofi wofi"
    printf '#!/usr/bin/env bash\necho "$@" > "%s/rofi-args"\ncat > /dev/null\n' "$STATE" >"$T/bin/rofi"
    chmod +x "$T/bin/rofi"
    run menu
    assert_eq "$RC" 0 "exit code"
    assert_eq "$(cat "$STATE/rofi-args")" "-dmenu -i -p Microphone" "rofi arguments"
}

test_menu_without_a_launcher_fails() {
    unset HYPRMIC_MENU
    export HYPRMIC_LAUNCHERS="no-such-launcher"
    run menu
    assert_eq "$RC" 1 "exit code"
    assert_contains "$ERR" "no menu launcher found" "stderr"
}

test_unknown_command_prints_usage() {
    run frobnicate
    assert_eq "$RC" 2 "exit code"
    assert_contains "$ERR" "unknown command: frobnicate" "stderr"
    assert_contains "$ERR" "Usage: hyprmic" "stderr"
}

test_help() {
    run help
    assert_eq "$RC" 0 "exit code"
    assert_contains "$OUT" "Usage: hyprmic"
    assert_contains "$OUT" "preset [list|next|NAME]"
    assert_contains "$OUT" "menu"
}

# --------------------------------------------------------------------------
for fn in $(declare -F | awk '{print $3}' | grep '^test_'); do
    t "$fn"
done
echo
echo "$PASS passed, $FAIL failed"
[ "$FAIL" = 0 ] || { printf '  %s\n' "${FAILED[@]}"; exit 1; }
