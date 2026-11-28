#!/usr/bin/env bash
# Generic native macOS desktop launcher for any Apple Silicon iOS project using FlowCanvasKit.
# Builds the iOS app for "My Mac (Designed for iPad)", wraps it in an Apple-Silicon WrappedBundle,
# and opens it directly as a native macOS resizable desktop window (no iPad Simulator needed).
set -euo pipefail

PROJECT=""
WORKSPACE=""
SCHEME=""
WRAPPER_NAME=""
LAUNCH_FLAG="--flow-canvas"
CONFIGURATION="Debug"
EXTRA_ARGS=()

while [[ $# -gt 0 ]]; do
  case "$1" in
    --project)
      PROJECT="$2"; shift 2 ;;
    --workspace)
      WORKSPACE="$2"; shift 2 ;;
    --scheme)
      SCHEME="$2"; shift 2 ;;
    --wrapper-name)
      WRAPPER_NAME="$2"; shift 2 ;;
    --launch-flag)
      LAUNCH_FLAG="$2"; shift 2 ;;
    --configuration)
      CONFIGURATION="$2"; shift 2 ;;
    --)
      shift; EXTRA_ARGS+=("$@"); break ;;
    *)
      EXTRA_ARGS+=("$1"); shift ;;
  esac
done

if [[ -z "$SCHEME" ]]; then
  echo "Usage: run-macos-canvas.sh (--project App.xcodeproj | --workspace App.xcworkspace) --scheme <Scheme> [--wrapper-name MyAppCanvas.app] [--launch-flag --flow-canvas] [-- extra-args]" >&2
  exit 1
fi

CONTAINER_ARGS=()
if [[ -n "$WORKSPACE" ]]; then
  CONTAINER_ARGS=(-workspace "$WORKSPACE")
elif [[ -n "$PROJECT" ]]; then
  CONTAINER_ARGS=(-project "$PROJECT")
else
  echo "❌ Either --project or --workspace is required." >&2
  exit 1
fi

WRAPPER_NAME="${WRAPPER_NAME:-${SCHEME}Canvas.app}"

echo "==> Resolving build settings for scheme '$SCHEME' (Designed for iPad)..."
BUILD_SETTINGS="$(xcodebuild "${CONTAINER_ARGS[@]}" -scheme "$SCHEME" -configuration "$CONFIGURATION" -destination "platform=macOS,variant=Designed for iPad" TARGETED_DEVICE_FAMILY="1,2" -showBuildSettings 2>/dev/null)"
TARGET_BUILD_DIR="$(echo "$BUILD_SETTINGS" | awk -F ' = ' '/ TARGET_BUILD_DIR = / {print $2; exit}')"
FULL_PRODUCT_NAME="$(echo "$BUILD_SETTINGS" | awk -F ' = ' '/ FULL_PRODUCT_NAME = / {print $2; exit}')"
EXECUTABLE_NAME="$(echo "$BUILD_SETTINGS" | awk -F ' = ' '/ EXECUTABLE_NAME = / {print $2; exit}')"

echo "==> Building native macOS desktop target ($FULL_PRODUCT_NAME)..."
BUILD_LOG="$(mktemp -t flow-canvas-build.XXXXXX)"
trap 'rm -f "$BUILD_LOG"' EXIT
if ! xcodebuild "${CONTAINER_ARGS[@]}" \
  -scheme "$SCHEME" \
  -configuration "$CONFIGURATION" \
  -destination "platform=macOS,variant=Designed for iPad" \
  TARGETED_DEVICE_FAMILY="1,2" \
  build >"$BUILD_LOG" 2>&1; then
  grep -E "error:|BUILD FAILED" "$BUILD_LOG" | tail -n 30 >&2 || cat "$BUILD_LOG" >&2
  exit 1
fi

BUILT_APP="$TARGET_BUILD_DIR/$FULL_PRODUCT_NAME"
if [[ ! -f "$BUILT_APP/$EXECUTABLE_NAME" ]]; then
  echo "❌ Built executable not found at $BUILT_APP/$EXECUTABLE_NAME" >&2
  exit 1
fi

STAGE_WRAPPER="$(dirname "$TARGET_BUILD_DIR")/$WRAPPER_NAME"
pkill -f "Wrapper/$FULL_PRODUCT_NAME/$EXECUTABLE_NAME" 2>/dev/null || true
rm -rf "$STAGE_WRAPPER"
mkdir -p "$STAGE_WRAPPER/Wrapper"
cp -R "$BUILT_APP" "$STAGE_WRAPPER/Wrapper/$FULL_PRODUCT_NAME"
ln -s "Wrapper/$FULL_PRODUCT_NAME" "$STAGE_WRAPPER/WrappedBundle"

echo "==> Launching native macOS Flow Canvas window ($WRAPPER_NAME)..."
open -n "$STAGE_WRAPPER" --args "$LAUNCH_FLAG" "${EXTRA_ARGS[@]}"
