#!/bin/bash
# Runs AutoHush's tests on a macOS older than the one it's built on, where
# Xcode 27 isn't installed (CI's macos-15 and macos-26 runners).
#
#   older-macos-tests.sh make <kit.tar>   on the Xcode 27 runner, after
#       `swift build --build-tests`: packs the test bundles, Xcode's testing
#       frameworks, Swift's runtime and swiftpm-testing-helper into one tar
#       (a tar keeps the frameworks' symlinks, which an artifact's zip drops).
#   older-macos-tests.sh run <kit.tar>    on the older runner, in a checkout
#       at the same path: unpacks it and runs every bundle the way
#       `swift test` does, with the copied frameworks found through
#       DYLD_FRAMEWORK_PATH and DYLD_LIBRARY_PATH. Exits 1 when a bundle
#       fails, or when fewer bundles ran than the kit holds.
#
# The bundles read sources through #filePath, so the checkout must be at the
# path they were built at (the same on every GitHub macOS runner); `run`
# checks it. For macOS 15 and later: on 14, AutoHushAppTests needs
# NSApplication made first, which breaks it on 27 (the local 14.4 round
# has that shim).
set -euo pipefail

mode="${1:?make or run}"
tar="${2:?the kit tar file}"

case "$mode" in
make)
    kit="$(mktemp -d)/kit"
    bin="$(swift build --build-tests --show-bin-path)"
    # One bundle per test target of Package.swift, each one checked.
    targets=$(swift package dump-package |
        python3 -I -c 'import json, sys; [print(t["name"]) for t in json.load(sys.stdin)["targets"] if t["type"] == "test"]')
    [[ -n "$targets" ]] || { echo "::error::no test targets read from Package.swift"; exit 1; }
    mkdir -p "$kit/bundles"
    for t in $targets; do
        [[ -d "$bin/$t.xctest" ]] || { echo "::error::the build made no bundle for $t (in $bin)"; exit 1; }
        ditto "$bin/$t.xctest" "$kit/bundles/$t.xctest"
    done
    echo "$targets" > "$kit/bundles.txt"
    pwd > "$kit/built-at.txt"
    developer="$(xcode-select -p)"
    platform="$developer/Platforms/MacOSX.platform/Developer"
    toolchain="$developer/Toolchains/XcodeDefault.xctoolchain"
    mkdir -p "$kit/Developer/Library" "$kit/Developer/usr" "$kit/bin" "$kit/swift"
    ditto "$platform/Library/Frameworks" "$kit/Developer/Library/Frameworks"
    ditto "$platform/Library/PrivateFrameworks" "$kit/Developer/Library/PrivateFrameworks"
    ditto "$platform/usr/lib" "$kit/Developer/usr/lib"
    ditto "$toolchain/usr/libexec/swift/pm/swiftpm-testing-helper" "$kit/bin/swiftpm-testing-helper"
    # Swift's newest back-deployment runtime, for the older macOS.
    runtime=$(find "$toolchain/usr/lib" -maxdepth 1 -name 'swift-[0-9]*' | sort -V | tail -1)
    ditto "$runtime/macosx" "$kit/swift"
    xcodebuild -version | tr '\n' ' ' > "$kit/xcode-version.txt"
    tar -cf "$tar" -C "$(dirname "$kit")" kit
    echo "kit: $(wc -l < "$kit/bundles.txt" | tr -d ' ') bundles, $(cat "$kit/xcode-version.txt"), $(du -sh "$tar" | cut -f1)"
    ;;
run)
    work="$(mktemp -d)"
    tar -xf "$tar" -C "$work"
    kit="$work/kit"
    [[ "$(cat "$kit/built-at.txt")" == "$PWD" ]] ||
        { echo "::error::the bundles were built at $(cat "$kit/built-at.txt"), this checkout is $PWD: their sources wouldn't be found"; exit 1; }
    sw_vers
    echo "built with $(cat "$kit/xcode-version.txt")"
    export DYLD_FRAMEWORK_PATH="$kit/Developer/Library/Frameworks:$kit/Developer/Library/PrivateFrameworks"
    export DYLD_LIBRARY_PATH="$kit/Developer/usr/lib:$kit/swift"
    # macOS's bash 3.2 with set -u: an empty array is read with ${a[@]+…}.
    failed=() ran=0
    while IFS= read -r t; do
        binary="$kit/bundles/$t.xctest/Contents/MacOS/$t"
        echo "::group::$t"
        if "$kit/bin/swiftpm-testing-helper" --test-bundle-path "$binary" "$binary" --testing-library swift-testing; then
            echo "::endgroup::"
        else
            echo "::endgroup::"
            echo "::error::$t failed on $(sw_vers -productVersion)"
            failed+=("$t")
        fi
        ran=$((ran + 1))
    done < "$kit/bundles.txt"
    expected=$(wc -l < "$kit/bundles.txt" | tr -d ' ')
    failures="${failed[*]+${failed[*]}}"
    echo "$ran of $expected bundles ran on macOS $(sw_vers -productVersion); failed: ${failures:-none}"
    [[ ${#failed[@]} -eq 0 && "$ran" == "$expected" ]]
    ;;
*)
    echo "usage: older-macos-tests.sh make|run <kit.tar>" >&2
    exit 2
    ;;
esac
