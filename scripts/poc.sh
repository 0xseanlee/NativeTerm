#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-only
set -euo pipefail
cd "$(dirname "$0")/.."
root="$PWD"
derived="$root/.build/poc"
bundle=org.nativeterm.poc
mkdir -p docs/logs

build() {
    xcodebuild -project NativeTerm.xcodeproj -scheme NativeTerm -configuration Release \
        -sdk "$1" -destination "generic/platform=$2" -derivedDataPath "$derived" \
        CODE_SIGNING_ALLOWED=NO build
}

run_probe() (
    local mode="$1" device="${SIMULATOR_ID:-booted}" limit="${NATIVETERM_SMOKE_LIMIT:-50}"
    local app="$derived/Build/Products/Release-iphonesimulator/NativeTerm.app"
    local container result evidence attempt
    local launch=(--smoke)
    if [[ "$mode" == packages ]]; then
        launch=(--packages)
        limit=450
    fi
    marker="$(mktemp -t nativeterm-run)"
    trap 'rm -f "$marker"' EXIT
    xcrun simctl terminate "$device" "$bundle" 2>/dev/null || true
    xcrun simctl install "$device" "$app"
    xcrun simctl launch "$device" "$bundle" ${launch[@]+"${launch[@]}"}
    container="$(xcrun simctl get_app_container "$device" "$bundle" data)"
    result=''
    for (( attempt=0; attempt<limit; attempt++ )); do
        result="$(find "$container/Documents" -name result.json -newer "$marker" -print -quit)"
        [[ -z "$result" ]] || break
        sleep 0.5
    done
    rm "$marker"
    trap - EXIT
    if [[ -z "$result" ]]; then
        xcrun simctl spawn "$device" log show --last 2m --predicate 'process == "NativeTerm"' --style compact
        printf 'No result.json produced within the probe deadline.\n' >&2
        return 1
    fi
    evidence="$(dirname "$result")"
    local log_name
    for log_name in result.json stdout.log stderr.log pty.log; do
        if [[ -f "$evidence/$log_name" ]]; then
            printf '\n%s\n' "$log_name"
            cat "$evidence/$log_name"
            printf '\n'
        fi
    done
    python3 - "$evidence" "$mode" <<'PY'
import json
from pathlib import Path
import sys

directory, mode = Path(sys.argv[1]), sys.argv[2]
result = json.loads((directory / "result.json").read_text())
assert (result["boot"], result["ptyExit"]) == (0, 23), result
stdout = (directory / "stdout.log").read_bytes()
stderr = (directory / "stderr.log").read_bytes()
tty = (directory / "pty.log").read_bytes().replace(b"\r\n", b"\n")
assert b"24 40\n" in tty and "PTY received: 終端輸入\n".encode() in tty, tty
if mode == "packages":
    assert result["packageProbe"] and result["shellExit"] == 0, result
    assert "Python heredoc: 繁體中文\n".encode() in stdout, stdout
    assert b"\n3.10\n" in stdout and b"git version " in stdout and b"OpenSSH_" in stderr
else:
    assert not result["packageProbe"] and result["shellExit"] == 37, result
    assert stdout == "繁體中文 stdin\naarch64\nPIPELINE\nredirected\nSIGUSR1 handled\n".encode(), stdout
    assert stderr == b"stderr marker\n", stderr
print(f"PASS: {mode} assertions")
PY
)

package() (
    local app="$derived/Build/Products/Release-iphoneos/NativeTerm.app"
    local ipa="$root/.build/NativeTerm-unsigned.ipa"
    xcrun vtool -show-build "$app/NativeTerm"
    test ! -f "$app/embedded.mobileprovision"
    stage="$(mktemp -d -t nativeterm-ipa)"
    trap 'rm -rf "$stage"' EXIT
    mkdir "$stage/Payload"
    ditto --norsrc --noextattr --noqtn "$app" "$stage/Payload/NativeTerm.app"
    (cd "$stage" && /usr/bin/zip -qr NativeTerm-unsigned.ipa Payload)
    unzip -tq "$stage/NativeTerm-unsigned.ipa"
    mv "$stage/NativeTerm-unsigned.ipa" "$ipa"
    shasum -a 256 "$ipa"
)

ui_test() {
    local evidence="$1" mode="$2" device result probe_id container status=0 export_status=0
    local allowance=140 maximum=180
    local filter=(-skip-testing:NativeTermUITests/TerminalUITests/testPersistentAlpine
                  -skip-testing:NativeTermUITests/TerminalUITests/testLegacyAlpineMigration)
    if [[ "$mode" == persistence ]]; then
        filter=(-only-testing:NativeTermUITests/TerminalUITests/testPersistentAlpine)
        allowance=360
        maximum=420
    elif [[ "$mode" == migration ]]; then
        filter=(-only-testing:NativeTermUITests/TerminalUITests/testLegacyAlpineMigration)
    elif [[ "$mode" == top ]]; then
        filter=(-only-testing:NativeTermUITests/TerminalUITests/testBundledTopMemory)
    elif [[ "$mode" == initial ]]; then
        filter=(-only-testing:NativeTermUITests/TerminalUITests/testInitialLocalWorkflow
                -only-testing:NativeTermUITests/TerminalUITests/testLocalShellControls)
        allowance=240
        maximum=300
    elif [[ "$mode" == phone ]]; then
        filter=(-only-testing:NativeTermUITests/TerminalUITests/testPhoneShortcutsAndZoom
                -only-testing:NativeTermUITests/TerminalUITests/testLocalShellControls
                -only-testing:NativeTermUITests/TerminalUITests/testSelectionSearchAndColor
                -only-testing:NativeTermUITests/TerminalUITests/testLocalFullScreenTUI)
    fi
    device="$(xcrun simctl list devices booted -j | python3 -c '
import json, os, sys
requested = os.environ.get("SIMULATOR_ID", "booted").lower()
devices = json.load(sys.stdin)["devices"]
matches = [entry["udid"] for runtime, entries in devices.items()
           if runtime.startswith("com.apple.CoreSimulator.SimRuntime.iOS-")
           for entry in entries if requested in ("booted", entry["udid"].lower())]
if len(matches) != 1:
    sys.exit("Boot one iOS Simulator or set SIMULATOR_ID to its booted UDID.")
print(matches[0])
')"
    if [[ "$mode" == initial ]]; then
        export TEST_RUNNER_NATIVETERM_FIXTURE_SHA="$(python3 "$root/scripts/initial_fixture.py" "$evidence/fixture.sh")"
        printf 'Synthetic 1 MiB script SHA-256 %s\n' "$TEST_RUNNER_NATIVETERM_FIXTURE_SHA"
        export TEST_RUNNER_NATIVETERM_PASTE_FIXTURE_ID="$(uuidgen)"
        local fixture_root
        fixture_root="$(xcrun simctl get_app_container "$device" "$bundle" data)/Documents/InitialWorkflowFixtures"
        mkdir -p "$fixture_root"
        cp "$evidence/fixture.sh" "$fixture_root/$TEST_RUNNER_NATIVETERM_PASTE_FIXTURE_ID.sh"
    fi
    result="$root/.build/${evidence##*/}.xcresult"
    if [[ "$mode" == migration ]]; then
        container="$(xcrun simctl get_app_container "$device" "$bundle" data)"
        printf '%s\n' "$device" > "$evidence/device.txt"
        python3 -u scripts/phase3_migration.py seed "$evidence" "$container" "$3"
        local valid invalid
        read -r valid invalid < "$evidence/roots.txt"
        export TEST_RUNNER_NATIVETERM_MIGRATION_VALID="$valid"
        export TEST_RUNNER_NATIVETERM_MIGRATION_INVALID="$invalid"
    fi
    xcodebuild -project NativeTerm.xcodeproj -scheme NativeTerm -configuration Release \
        -destination "platform=iOS Simulator,id=$device" -derivedDataPath "$derived" \
        -parallel-testing-enabled NO -test-timeouts-enabled YES \
        -default-test-execution-time-allowance "$allowance" -maximum-test-execution-time-allowance "$maximum" \
        -collect-test-diagnostics never \
        -resultBundlePath "$result" "${filter[@]}" test || status=$?
    if [[ -d "$result" ]]; then
        xcrun xcresulttool get test-results summary --path "$result" > "$evidence/summary.json" || export_status=$?
        xcrun xcresulttool export attachments --path "$result" --output-path "$evidence/screenshots" --filter '*.png' || export_status=$?
    fi
    local probe_ids
    probe_ids="$(sed -n 's/^UI guest evidence \([A-F0-9-]*\)$/\1/p' "$evidence/run.log" | sort -u)"
    if [[ -n "$probe_ids" ]]; then
        container="$(xcrun simctl get_app_container "$device" "$bundle" data)" || export_status=$?
        if [[ -n "$container" ]]; then
            mkdir -p "$evidence/guest"
            while IFS= read -r probe_id; do
                cp -R "$container/Documents/UITestEvidence/$probe_id" "$evidence/guest/" || export_status=$?
            done <<< "$probe_ids"
        fi
    fi
    printf 'Evidence: %s\n' "$evidence"
    return "$((status != 0 ? status : export_status))"
}

case "${1:-}" in
    simulator) build iphonesimulator 'iOS Simulator' 2>&1 | tee docs/logs/nativeterm-simulator-build.log ;;
    smoke) run_probe smoke 2>&1 | tee docs/logs/nativeterm-simulator-smoke.log ;;
    packages) run_probe packages 2>&1 | tee docs/logs/nativeterm-simulator-packages.log ;;
    stability)
        shift
        evidence="$(mktemp -d "$root/docs/logs/phase1-stability.XXXXXX")"
        python3 -u scripts/phase1.py "$@" --evidence "$evidence" 2>&1 | tee "$evidence/run.log"
        ;;
    sessions)
        shift
        evidence="$(mktemp -d "$root/docs/logs/phase2-sessions.XXXXXX")"
        python3 -u scripts/phase1.py --sessions --runs 1 "$@" --evidence "$evidence" 2>&1 | tee "$evidence/run.log"
        ;;
    ui)
        evidence="$(mktemp -d "$root/docs/logs/phase2-ui.XXXXXX")"
        ui_test "$evidence" ui 2>&1 | tee "$evidence/run.log"
        ;;
    top)
        evidence="$(mktemp -d "$root/docs/logs/phase3-top-ui.XXXXXX")"
        ui_test "$evidence" top 2>&1 | tee "$evidence/run.log"
        ;;
    phone)
        evidence="$(mktemp -d "$root/docs/logs/phase4-phone.XXXXXX")"
        ui_test "$evidence" phone 2>&1 | tee "$evidence/run.log"
        ;;
    initial)
        evidence="$(mktemp -d "$root/docs/logs/initial-workflow.XXXXXX")"
        ui_test "$evidence" initial 2>&1 | tee "$evidence/run.log"
        ;;
    persistence)
        evidence="$(mktemp -d "$root/docs/logs/phase3-persistence.XXXXXX")"
        (ui_test "$evidence" persistence && python3 -u scripts/phase3.py "$evidence") 2>&1 | tee "$evidence/run.log"
        ;;
    migration)
        if [[ $# != 2 ]]; then
            printf 'Usage: scripts/poc.sh migration /path/to/synthetic/legacy/Alpine\n' >&2
            exit 2
        fi
        evidence="$(mktemp -d "$root/docs/logs/phase3-migration.XXXXXX")"
        (ui_test "$evidence" migration "$2" &&
            live_container="$(xcrun simctl get_app_container "$(cat "$evidence/device.txt")" "$bundle" data)" &&
            python3 -u scripts/phase3_migration.py verify "$evidence" "$live_container") 2>&1 | tee "$evidence/run.log"
        ;;
    device) build iphoneos iOS 2>&1 | tee docs/logs/nativeterm-device-build.log ;;
    ipa) package 2>&1 | tee docs/logs/nativeterm-unsigned-ipa.log ;;
    *) printf 'Usage: scripts/poc.sh {simulator|smoke|packages|stability [--runs N]|sessions|ui|top|phone|initial|persistence|migration <legacy-fixture>|device|ipa}\n' >&2; exit 2 ;;
esac
