#!/bin/sh
# Checks the Swift code with the Command Line Tools alone (no Xcode), as on the
# 2017 MacBook where `swift build` fails looking for Xcode's platform files.
#   ./check.sh            compile SpinwallKit and SpinwallUI, run the offline checks
#   ./check.sh --online   also ask Apple's catalogue for a real album
set -e
cd "$(dirname "$0")"
OUT="${TMPDIR:-/tmp}/spinwall-check"
TARGET="$(uname -m)-apple-macos13"
mkdir -p "$OUT"

echo "Compiling SpinwallKit…"
swiftc -parse-as-library -emit-library -emit-module -module-name SpinwallKit \
  -target "$TARGET" -emit-module-path "$OUT/SpinwallKit.swiftmodule" \
  -o "$OUT/libSpinwallKit.dylib" -Xlinker -install_name -Xlinker @rpath/libSpinwallKit.dylib \
  Sources/SpinwallKit/*.swift

echo "Type-checking SpinwallUI…"
swiftc -typecheck -module-name SpinwallUI -target "$TARGET" -I "$OUT" Sources/SpinwallUI/*.swift

echo "Running kit-check…"
swiftc -target "$TARGET" -I "$OUT" -L "$OUT" -lSpinwallKit -Xlinker -rpath -Xlinker "$OUT" \
  -o "$OUT/kit-check" Sources/kit-check/main.swift
"$OUT/kit-check" "$@"
