#!/usr/bin/env bash
set -euo pipefail

# Build the native executable locally with GraalVM 25, package it via
# Dockerfile-native, and optionally push it to Docker Hub.
#
# Usage:
#   ./build-native.sh [TAG] [--push] [--skip-compile]
#
# Examples:
#   ./build-native.sh                              # build chuntungho/explorer:latest
#   ./build-native.sh v1.2 --push                  # compile, build :v1.2, and push
#   ./build-native.sh v1.2 --skip-compile --push   # rebuild the image from the existing binary and push
#
# Environment:
#   IMAGE_REPO   image repository (default: chuntungho/explorer)

IMAGE_REPO="${IMAGE_REPO:-chuntungho/explorer}"
TAG="latest"
PUSH=false
SKIP_COMPILE=false

usage() {
  sed -n '4,16p' "$0" | sed 's/^# \{0,1\}//'
}

for arg in "$@"; do
  case "$arg" in
    --push)
      PUSH=true
      ;;
    --skip-compile)
      SKIP_COMPILE=true
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    -*)
      echo "Unknown option: $arg" >&2
      exit 1
      ;;
    *)
      TAG="$arg"
      ;;
  esac
done

IMAGE="${IMAGE_REPO}:${TAG}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

# Ensure GraalVM (native-image) is available on PATH (load SDKMAN if installed)
if ! command -v native-image >/dev/null 2>&1; then
  if [[ -s "${HOME}/.sdkman/bin/sdkman-init.sh" ]]; then
    set +u
    # shellcheck source=/dev/null
    source "${HOME}/.sdkman/bin/sdkman-init.sh"
    set -u
  fi
fi

if [[ "$SKIP_COMPILE" == false ]]; then
  if ! command -v native-image >/dev/null 2>&1; then
    echo "Error: native-image not found. Install GraalVM 25 (e.g. 'sdk install java 25.6.5.1-graalce')." >&2
    exit 1
  fi
  echo "==> Using $(native-image --version | head -n 1)"
  echo "==> Running ./gradlew nativeCompile"
  ./gradlew nativeCompile
fi

NATIVE_BINARY="build/native/nativeCompile/explorer"
if [[ ! -x "$NATIVE_BINARY" ]]; then
  echo "Error: $NATIVE_BINARY not found. Run without --skip-compile first." >&2
  exit 1
fi

if ! command -v docker >/dev/null 2>&1; then
  echo "Error: docker not found." >&2
  exit 1
fi

echo "==> Building Docker image: ${IMAGE}"
docker build \
  --provenance=false \
  --sbom=false \
  -f Dockerfile-native \
  -t "${IMAGE}" \
  .

if [[ "$PUSH" == true ]]; then
  echo "==> Pushing Docker image: ${IMAGE}"
  docker push "${IMAGE}"
fi

echo "==> Done: ${IMAGE}"