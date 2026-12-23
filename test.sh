#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build
# Everything but the app's own entry point.
sources=()
for file in Sources/*.swift Sources/Shell/*.swift; do
    if [[ $file != Sources/Headroom.swift ]]; then sources+=("$file"); fi
done
swiftc -swift-version 5 -parse-as-library "${sources[@]}" Tests/HeadroomTest.swift -o .build/headroom-test
.build/headroom-test
swiftc -swift-version 5 -parse-as-library Sources/Shell/*.swift Sources/Mark.swift Tests/UpdateTest.swift -o .build/update-test
.build/update-test
