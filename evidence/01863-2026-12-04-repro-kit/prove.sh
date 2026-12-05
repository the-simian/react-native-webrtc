#!/usr/bin/env bash
# Drives the #1848 reproduction app through each reload scenario on a connected
# emulator and records, at every step, the recording sessions AudioService holds
# for the app. Prerequisites: Metro running on 8081 for this app, one emulator.
#
# usage: ./prove.sh <app.apk> <output-dir> [scenario ...]
# scenarios: midcall noCall afterHangup video muted releasedTrack connecting screenStart screenActive twoReloads
set -uo pipefail

APK=$1
OUT=$2
shift 2
SCENARIOS=("$@")
[ ${#SCENARIOS[@]} -eq 0 ] && SCENARIOS=(midcall)

PKG=com.rnwreloadrepro
ADB=${ADB:-adb}
mkdir -p "$OUT"
LOG="$OUT/transcript.txt"
: >"$LOG"

adb_() { "$ADB" "$@"; }
say() { echo "$*" | tee -a "$LOG"; }
now() { date +%H:%M:%S; }

sessions() {
  adb_ shell dumpsys audio |
    sed -n '/RecordActivityMonitor/,/Events log/p' |
    grep "pack:$PKG" | grep -o 'session:[0-9]*' | cut -d: -f2 | tr '\n' ' '
}

pid() { adb_ shell pidof "$PKG" | tr -d '\r'; }

check() { # check <label>
  say "  [$(now)] $1: pid=$(pid) recording sessions: [$(sessions)]"
}

bounds_of() { # bounds_of <exact text>: prints "x y" of the element's center
  adb_ shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1
  local b
  b=$(adb_ shell cat /sdcard/ui.xml | grep -o "text=\"$1\"[^>]*bounds=\"[^\"]*\"" | grep -o 'bounds="[^"]*"' | head -1)
  [ -z "$b" ] && return 1
  read -r x1 y1 x2 y2 < <(echo "$b" | grep -o '[0-9]*' | tr '\n' ' ')
  echo "$(((x1 + x2) / 2)) $(((y1 + y2) / 2))"
}

tap() { # tap <button text>; app buttons render their labels in uppercase
  local xy
  xy=$(bounds_of "$(echo "$1" | tr '[:lower:]' '[:upper:]')") || xy=$(bounds_of "$1") || {
    say "  !! '$1' not found"
    return 1
  }
  adb_ shell input tap $xy
  say "  [$(now)] tap '$1'"
}

wait_for_text() { # wait_for_text <exact text> <timeout s>
  for _ in $(seq 1 "$2"); do
    bounds_of "$1" >/dev/null && return 0
    sleep 1
  done
  say "  !! timed out waiting for '$1' on screen"
  return 1
}

projection_services() { adb_ shell dumpsys activity services "$PKG" | grep -c 'ServiceRecord{.*MediaProjectionService'; }

app_log_count() { adb_ logcat -d | grep -c "$1"; }

wait_for_log() { # wait_for_log <pattern> <previous count> <timeout s>
  for _ in $(seq 1 "$3"); do
    [ "$(app_log_count "$1")" -gt "$2" ] && return 0
    sleep 1
  done
  say "  !! timed out waiting for: $1"
  return 1
}

loads() { app_log_count 'Running "RnwReloadRepro"'; }

reload() {
  local before
  before=$(loads)
  tap 'Reload JS'
  wait_for_log 'Running "RnwReloadRepro"' "$before" 60 && say "  [$(now)] JS reloaded"
  sleep 3
}

start_call() { # start_call [video]
  local before
  before=$(app_log_count 'RNW_REPRO call connected')
  if [ "${1:-}" = video ]; then tap 'Start video call'; else tap 'Start call'; fi
  wait_for_log 'RNW_REPRO call connected' "$before" 30 && say "  [$(now)] call connected"
  sleep 2
}

shot() { adb_ exec-out screencap -p >"$OUT/$1.png"; }

launch() {
  adb_ shell am force-stop "$PKG"
  adb_ logcat -c
  adb_ logcat -b crash -c
  adb_ shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
  wait_for_log 'Running "RnwReloadRepro"' 0 120
  for _ in $(seq 1 60); do
    adb_ shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1
    adb_ shell cat /sdcard/ui.xml | grep -q 'START CALL' && break
    sleep 2
  done
  APP_PID=$(pid)
  say "  [$(now)] launched, pid=$APP_PID"
}

finish() { # finish <scenario>: crash and pid checks, then this process's log lines
  local crashes
  crashes=$(adb_ logcat -d -b crash | grep -c "$PKG")
  say "  result: pid at start=$APP_PID, pid now=$(pid), crash-buffer entries for app=$crashes"
  adb_ logcat -d --pid="$APP_PID" |
    grep -E 'RNW_REPRO|invalidate\(\)|PeerConnectionFactory was initialized|WebRtcAudioRecordExternal: (startRecording|stopRecording)|microphone conflict|onCamera(Opening|Closed)|MediaProjection|ScreenCapturer|SurfaceTextureHelper: dispose|failed to|Exception' |
    grep -vE 'SoftException|hidden method' \
      >"$OUT/$1-logcat.txt"
}

say "APK: $(basename "$APK") sha256=$(sha256sum "$APK" | cut -d' ' -f1)"
say "Device: $(adb_ shell getprop ro.product.model | tr -d '\r'), Android API $(adb_ shell getprop ro.build.version.sdk | tr -d '\r')"
say "Date: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
adb_ install -r -g "$APK" >/dev/null && say "Installed."

for s in "${SCENARIOS[@]}"; do
  say ""
  say "== $s"
  launch
  case $s in
  midcall)
    check 'before call'
    start_call
    check 'in call'
    shot midcall-1-in-call
    reload
    check 'after reload'
    sleep 10
    check 'after reload +10 s'
    sleep 20
    check 'after reload +30 s'
    shot midcall-2-after-reload
    start_call
    check 'second call'
    say "  microphone conflict warnings so far: $(app_log_count 'Potential microphone conflict')"
    tap 'Hang up'
    sleep 5
    check 'second call hung up'
    shot midcall-3-after-hangup
    ;;
  noCall)
    reload
    check 'after reload with no call'
    start_call
    check 'call after reload'
    tap 'Hang up'
    sleep 5
    check 'hung up'
    ;;
  afterHangup)
    start_call
    tap 'Hang up'
    sleep 5
    check 'hung up'
    reload
    check 'after reload'
    start_call
    check 'call after reload'
    tap 'Hang up'
    sleep 5
    check 'hung up'
    ;;
  video)
    start_call video
    check 'in video call'
    reload
    check 'after reload'
    say "  camera opened: $(app_log_count onCameraOpening), camera closed: $(app_log_count onCameraClosed)"
    start_call video
    check 'video call after reload'
    tap 'Hang up'
    sleep 5
    check 'hung up'
    ;;
  muted)
    start_call
    tap 'Toggle mute'
    sleep 1
    tap 'Toggle mute'
    sleep 1
    tap 'Toggle mute'
    sleep 2
    check 'muted in call'
    reload
    check 'after reload while muted'
    start_call
    check 'call after reload'
    tap 'Hang up'
    sleep 5
    check 'hung up'
    ;;
  releasedTrack)
    start_call
    tap 'Release audio track'
    sleep 2
    check 'audio track released, stream kept'
    reload
    check 'after reload'
    say "  'failed to dispose' warnings: $(app_log_count 'failed to dispose')"
    start_call
    check 'call after reload'
    tap 'Hang up'
    sleep 5
    check 'hung up'
    ;;
  connecting)
    for i in $(seq 1 10); do
      before=$(loads)
      tap 'Start call, reload when connecting'
      wait_for_log 'Running "RnwReloadRepro"' "$before" 60
      sleep 4
      check "round $i: reloaded during connecting"
    done
    say "  reloads that landed while connecting: $(app_log_count 'into connecting')"
    say "  recordings started before a reload: $(app_log_count 'WebRtcAudioRecordExternal: startRecording')"
    start_call
    check 'call after the rounds'
    tap 'Hang up'
    sleep 5
    check 'hung up'
    ;;
  screenStart)
    before=$(loads)
    tap 'Share screen, then reload'
    wait_for_text 'Start now' 20
    shot screenStart-1-prompt
    tap 'Start now'
    wait_for_log 'Running "RnwReloadRepro"' "$before" 60 && say "  [$(now)] JS reloaded"
    sleep 5
    say "  screen capture started: $(app_log_count 'Media projection service started'), screen tracks created: $(app_log_count 'ScreenCapturerAndroid'), projection stopped: $(app_log_count 'Dispatch stop')"
    say "  projection services running after reload: $(projection_services)"
    ;;
  screenActive)
    tap 'Share screen'
    wait_for_text 'Start now' 20
    tap 'Start now'
    wait_for_log 'RNW_REPRO screen sharing' 0 30 && say "  [$(now)] screen sharing"
    sleep 2
    say "  projection services running while sharing: $(projection_services)"
    reload
    sleep 3
    say "  projection services running after reload: $(projection_services)"
    ;;
  twoReloads)
    start_call
    check 'in call'
    before=$(loads)
    tap 'Reload JS'
    sleep 3
    tap 'Reload JS'
    wait_for_log 'Running "RnwReloadRepro"' $((before + 1)) 60
    sleep 3
    say "  JS loads during scenario: $(($(loads) - before))"
    check 'after two reloads'
    start_call
    check 'call after reloads'
    tap 'Hang up'
    sleep 5
    check 'hung up'
    ;;
  esac
  finish "$s"
done
