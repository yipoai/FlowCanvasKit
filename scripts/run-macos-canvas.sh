#!/usr/bin/env bash
# Zero-config native macOS desktop & iPad Simulator launcher for ANY iOS project using FlowCanvasKit.
# Usage inside any iOS repo root:
#   ./run-macos-canvas.sh                          # Auto-detects .xcworkspace/.xcodeproj & scheme, launches native macOS window (falls back to iPad Sim if unsigned/unsupported)
#   ./run-macos-canvas.sh --scheme MyApp --host mac
set -euo pipefail

WORK_DIR="$(pwd)"
PROJECT=""
WORKSPACE=""
SCHEME=""
WRAPPER_NAME=""
LAUNCH_FLAG="--flow-canvas"
CONFIGURATION="Debug"
HOST_MODE="auto" # auto | mac | sim
SIM_ID=""
EXTRA_ARGS=()

require_arg() {
  if [[ "$2" -lt 2 ]]; then
    echo "❌ Option '$1' requires a value." >&2
    exit 2
  fi
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dir)
      require_arg "$1" $#; WORK_DIR="$2"; shift 2 ;;
    --project)
      require_arg "$1" $#; PROJECT="$2"; shift 2 ;;
    --workspace)
      require_arg "$1" $#; WORKSPACE="$2"; shift 2 ;;
    --scheme)
      require_arg "$1" $#; SCHEME="$2"; shift 2 ;;
    --wrapper-name)
      require_arg "$1" $#; WRAPPER_NAME="$2"; shift 2 ;;
    --launch-flag)
      require_arg "$1" $#; LAUNCH_FLAG="$2"; shift 2 ;;
    --configuration)
      require_arg "$1" $#; CONFIGURATION="$2"; shift 2 ;;
    --host)
      require_arg "$1" $#; HOST_MODE="$2"; shift 2 ;;
    --sim-id)
      require_arg "$1" $#; SIM_ID="$2"; shift 2 ;;
    --)
      shift; EXTRA_ARGS+=("$@"); break ;;
    *)
      EXTRA_ARGS+=("$1"); shift ;;
  esac
done

cd "$WORK_DIR"

# 1. Auto-discover .xcworkspace or .xcodeproj if omitted
if [[ -z "$WORKSPACE" && -z "$PROJECT" ]]; then
  FOUND_WS="$(find . -maxdepth 2 -name "*.xcworkspace" ! -path "*.xcodeproj/*" | LC_ALL=C sort | head -n 1 || true)"
  if [[ -n "$FOUND_WS" ]]; then
    WORKSPACE="${FOUND_WS#./}"
  else
    FOUND_PROJ="$(find . -maxdepth 2 -name "*.xcodeproj" | LC_ALL=C sort | head -n 1 || true)"
    if [[ -n "$FOUND_PROJ" ]]; then
      PROJECT="${FOUND_PROJ#./}"
    fi
  fi
fi

CONTAINER_ARGS=()
if [[ -n "$WORKSPACE" ]]; then
  CONTAINER_ARGS=(-workspace "$WORKSPACE")
elif [[ -n "$PROJECT" ]]; then
  CONTAINER_ARGS=(-project "$PROJECT")
else
  echo "❌ No .xcworkspace or .xcodeproj found in $WORK_DIR. Pass --project or --workspace explicitly." >&2
  exit 1
fi

# 2. Auto-discover primary app scheme if omitted
if [[ -z "$SCHEME" ]]; then
  CONTAINER_STEM="$(basename "${WORKSPACE:-$PROJECT}" | sed -E 's/\.(xcworkspace|xcodeproj)$//')"
  SCHEME="$(CONTAINER_STEM="$CONTAINER_STEM" xcodebuild "${CONTAINER_ARGS[@]}" -list -json 2>/dev/null | python3 -c '
import json, os, sys
raw = sys.stdin.read().strip()
if not raw:
    print("")
    raise SystemExit(0)
try:
    data = json.loads(raw)
except json.JSONDecodeError:
    print("")
    raise SystemExit(0)
stem = os.environ.get("CONTAINER_STEM", "").lower()
info = data.get("workspace") or data.get("project") or {}
schemes = info.get("schemes") or []
targets = set((data.get("project") or {}).get("targets") or [])
non_test = [s for s in schemes if not any(x in s.lower() for x in ("test", "uitest", "snapshot", "benchmark"))]
exact = [s for s in non_test if s.lower() == stem]
in_targets = [s for s in non_test if s in targets]
prefix = [s for s in non_test if stem and s.lower().startswith(stem)]
contains = [s for s in non_test if stem and stem in s.lower()]
picked = (exact or in_targets or prefix or contains or non_test or schemes or [""])[0]
print(picked)
' || true)"
  if [[ -z "$SCHEME" ]]; then
    echo "❌ Could not auto-detect an Xcode scheme. Pass --scheme <SchemeName>." >&2
    exit 1
  fi
fi

WRAPPER_NAME="${WRAPPER_NAME:-${SCHEME}Canvas.app}"
echo "==> Target: ${WORKSPACE:-$PROJECT} · Scheme: $SCHEME · Host: $HOST_MODE"

try_launch_macos() {
  echo "==> Building native macOS desktop target (My Mac · Designed for iPad)..."
  local settings
  settings="$(xcodebuild "${CONTAINER_ARGS[@]}" -scheme "$SCHEME" -configuration "$CONFIGURATION" \
    -destination "platform=macOS,variant=Designed for iPad" \
    TARGETED_DEVICE_FAMILY="1,2" \
    SUPPORTS_MAC_DESIGNED_FOR_IPHONE_IPAD=YES \
    SUPPORTS_XR_DESIGNED_FOR_IPHONE_IPAD=NO \
    -showBuildSettings 2>/dev/null)" || return 1

  local target_build_dir full_product_name executable_name
  target_build_dir="$(echo "$settings" | awk -F ' = ' '/ TARGET_BUILD_DIR = / {print $2; exit}')"
  full_product_name="$(echo "$settings" | awk -F ' = ' '/ FULL_PRODUCT_NAME = / {print $2; exit}')"
  executable_name="$(echo "$settings" | awk -F ' = ' '/ EXECUTABLE_NAME = / {print $2; exit}')"

  local build_log
  build_log="$(mktemp -t flow-canvas-mac.XXXXXX)"
  if ! xcodebuild "${CONTAINER_ARGS[@]}" \
    -scheme "$SCHEME" \
    -configuration "$CONFIGURATION" \
    -destination "platform=macOS,variant=Designed for iPad" \
    TARGETED_DEVICE_FAMILY="1,2" \
    SUPPORTS_MAC_DESIGNED_FOR_IPHONE_IPAD=YES \
    SUPPORTS_XR_DESIGNED_FOR_IPHONE_IPAD=NO \
    build >"$build_log" 2>&1; then
    grep -E "error:|BUILD FAILED" "$build_log" | tail -n 25 >&2 || true
    rm -f "$build_log"
    return 1
  fi
  rm -f "$build_log"

  local built_app="$target_build_dir/$full_product_name"
  [[ -f "$built_app/$executable_name" ]] || return 1

  local stage_wrapper
  stage_wrapper="$(dirname "$target_build_dir")/$WRAPPER_NAME"
  local kill_pattern
  kill_pattern="$(printf '%s' "Wrapper/$full_product_name/$executable_name" | sed -E 's/[][\\.^$*+?(){}|]/\\&/g')"
  pkill -f "$kill_pattern" 2>/dev/null || true
  rm -rf "$stage_wrapper"
  mkdir -p "$stage_wrapper/Wrapper"
  cp -R "$built_app" "$stage_wrapper/Wrapper/$full_product_name"
  ln -s "Wrapper/$full_product_name" "$stage_wrapper/WrappedBundle"

  echo "==> Launching native macOS Flow Canvas window ($WRAPPER_NAME)..."
  open -n "$stage_wrapper" --args "$LAUNCH_FLAG" ${EXTRA_ARGS[@]+"${EXTRA_ARGS[@]}"}
  echo "==> Ready! Shortcuts: ⌘0 Fit All · ⌘1~⌘9 Lanes · ⌘+ / ⌘- Zoom"
  return 0
}

launch_simulator() {
  if [[ -z "$SIM_ID" ]]; then
    SIM_ID="$(xcrun simctl list devices available | awk -F '[()]' '/iPad Pro.*Booted/ {print $2; exit}')"
  fi
  if [[ -z "$SIM_ID" ]]; then
    SIM_ID="$(xcrun simctl list devices available | awk -F '[()]' '/iPad Pro/ {print $2; exit}')"
  fi
  if [[ -z "$SIM_ID" ]]; then
    SIM_ID="$(xcrun simctl list devices available | awk -F '[()]' '/Booted/ {print $2; exit}')"
  fi
  if [[ -z "$SIM_ID" ]]; then
    echo "❌ No available iOS/iPadOS Simulator found." >&2
    exit 1
  fi

  xcrun simctl boot "$SIM_ID" 2>/dev/null || true
  SIM_APP="$(xcode-select -p)/Applications/Simulator.app"
  if [[ -d "$SIM_APP" ]]; then
    open -a "$SIM_APP" --args -CurrentDeviceUDID "$SIM_ID" || true
  else
    open -a Simulator --args -CurrentDeviceUDID "$SIM_ID" || true
  fi

  local settings target_build_dir full_product_name bundle_id
  settings="$(xcodebuild "${CONTAINER_ARGS[@]}" -scheme "$SCHEME" -configuration "$CONFIGURATION" -destination "id=$SIM_ID" TARGETED_DEVICE_FAMILY="1,2" -showBuildSettings 2>/dev/null)"
  target_build_dir="$(echo "$settings" | awk -F ' = ' '/ TARGET_BUILD_DIR = / {print $2; exit}')"
  full_product_name="$(echo "$settings" | awk -F ' = ' '/ FULL_PRODUCT_NAME = / {print $2; exit}')"
  bundle_id="$(echo "$settings" | awk -F ' = ' '/ PRODUCT_BUNDLE_IDENTIFIER = / {print $2; exit}')"

  echo "==> Building Simulator target ($SIM_ID)..."
  xcodebuild "${CONTAINER_ARGS[@]}" \
    -scheme "$SCHEME" \
    -configuration "$CONFIGURATION" \
    -destination "id=$SIM_ID" \
    TARGETED_DEVICE_FAMILY="1,2" \
    CODE_SIGNING_ALLOWED=NO \
    build | tail -n 10

  xcrun simctl install "$SIM_ID" "$target_build_dir/$full_product_name"
  xcrun simctl terminate "$SIM_ID" "$bundle_id" 2>/dev/null || true
  xcrun simctl launch "$SIM_ID" "$bundle_id" "$LAUNCH_FLAG" ${EXTRA_ARGS[@]+"${EXTRA_ARGS[@]}"}
}

case "$HOST_MODE" in
  mac)
    try_launch_macos
    ;;
  sim)
    launch_simulator
    ;;
  auto)
    if ! try_launch_macos; then
      echo "⚠️  Native macOS Designed-for-iPad build failed (e.g. missing team signing or iOS-only binary SDK); falling back to Simulator..."
      launch_simulator
    fi
    ;;
  *)
    echo "❌ Unknown --host '$HOST_MODE' (expected auto, mac, or sim)." >&2
    exit 1
    ;;
esac
