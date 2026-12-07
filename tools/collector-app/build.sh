#!/bin/sh
set -eu

cd "$(dirname "$0")"
destination="${1:-../../.build/Eigonou Collector.app}"
mkdir -p "$destination/Contents/MacOS" "$destination/Contents/Resources" ../../.build/collector-swift-cache
swiftc -parse-as-library -module-cache-path ../../.build/collector-swift-cache \
    CollectorApp.swift -o "$destination/Contents/MacOS/CollectorApp"
cp Info.plist "$destination/Contents/Info.plist"
cp ../receive_collector.py "$destination/Contents/Resources/receive_collector.py"
codesign --force --sign - "$destination"
codesign --verify --strict "$destination"
