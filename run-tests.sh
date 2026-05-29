#!/usr/bin/env bash
# Runs the patch-logic tests inside the official PowerShell Docker image,
# so you can verify the fix on macOS/Linux without a Windows machine.
set -euo pipefail

cd "$(dirname "$0")"

IMAGE="mcr.microsoft.com/powershell:latest"

echo "Pulling $IMAGE (first run only)..."
docker pull "$IMAGE" >/dev/null

echo "Running tests..."
docker run --rm -v "$PWD":/work -w /work "$IMAGE" \
    pwsh -NoProfile -File test/Test-Patcher.ps1
