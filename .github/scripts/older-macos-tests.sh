#!/bin/bash
# Runs AutoHush's tests on a macOS older than the one it's built on, where
# Xcode 27 isn't installed (CI's macos-15 and macos-26 runners).
#
#   older-macos-tests.sh make <kit>   on the Xcode 27 runner, after
#       `swift build --build-tests`: packs the test bundles, Xcode's testing
#       frameworks, Swift's runtime and swiftpm-testing-helper into one tar
#       (a tar keeps the frameworks' symlinks, which an artifact's zip drops),
#       encrypted.
#   older-macos-tests.sh run <kit>    on the older runner, in a checkout
#       at the same path: decrypts and unpacks it, and runs every bundle the
#       way `swift test` does, with the copied frameworks found through
#       DYLD_FRAMEWORK_PATH and DYLD_LIBRARY_PATH. Exits 1 when a bundle
#       fails, or when fewer bundles ran than the kit holds.
#
# The kit holds Xcode's files, which aren't ours to hand out, and a public
# repository's artifacts can be downloaded by anyone signed in to GitHub: it's
# encrypted (AES-256, a key derived by PBKDF2) with the repository secret
# OLDER_MACOS_KIT_KEY, given to both steps as the environment variable of
# that name, so only this workflow's jobs can open it.
#
# The bundles read sources through #filePath, so the checkout must be at the
# path they were built at (the same on every GitHub macOS runner); `run`
# checks it. For macOS 15 and later: on 14, AutoHushAppTests needs
# NSApplication made first, which breaks it on 27 (the local 14.4 round
# has that shim).
set -euo pipefail

mode="${1:?make or run}"
file="${2:?the kit file}"
[[ -n "${OLDER_MACOS_KIT_KEY:-}" ]] ||
    { echo "::error::OLDER_MACOS_KIT_KEY is empty: the kit can't be encrypted or opened (the repository secret)"; exit 1; }
# Out of the environment at once: no build or test below inherits it; only
# openssl is given it, by a here-string on descriptor 3 (a pipe, or with an
# old bash a private temporary file removed at once; A-1 of the 1.4.14
# review).
key="$OLDER_MACOS_KIT_KEY"
declare +x key # never exported, even if the environment had a `key` (A-1 of the 1.4.15 review)
unset OLDER_MACOS_KIT_KEY
# fd: reads only the secret's first line: keep it on one line, or the rest is ignored.
cipher=(-aes-256-cbc -pbkdf2 -iter 200000 -pass fd:3)

# watched <name> <command…>: runs it, and when it takes too long says what it
# was doing: at 240 s (the app's tests take up to 131 s here) and before it's
# stopped at 480 s, past the tests' own limit of 360 s, `sample` writes every
# thread's stack beside the crash reports, which a failed run keeps, and the
# main thread's goes to the log. On 2026-12-30 the app's tests stopped on
# macOS 15 for the job's whole 30 minutes, and nothing said where.
report_after="${OLDER_MACOS_REPORT_AFTER:-240}" stop_after="${OLDER_MACOS_STOP_AFTER:-480}"
report() { # report <name> <pid> <seconds>
    local dir="${RUNNER_TEMP:-${TMPDIR:-/tmp}}/crash-reports"
    local out="$dir/$1-after-$3s.txt"
    mkdir -p "$dir"
    echo "$1 still runs after $3 s; its main thread:"
    # As root: the test helper is signed so that only root may look into it.
    sudo -n /usr/bin/sample "$2" 3 -mayDie -file "$out" > /dev/null 2>&1 || { echo "(sample couldn't read it)"; return 0; }
    awk '/^Call graph:/ { on = 1; next } on && /^ *[0-9]+ Thread_/ { if (++n > 1) exit } on' "$out" | cut -c1-240 | head -300 || true
}
watched() {
    local name="$1" pid start reported=0 status=0
    shift
    "$@" &
    pid=$!
    start=$SECONDS
    while kill -0 "$pid" 2> /dev/null; do
        if [[ $reported == 0 && $((SECONDS - start)) -ge $report_after ]]; then
            reported=1
            report "$name" "$pid" "$report_after"
        fi
        if [[ $((SECONDS - start)) -ge $stop_after ]]; then
            report "$name" "$pid" "$stop_after"
            echo "::error::$name stopped after $stop_after s: it froze, or the runner is very slow"
            kill -KILL "$pid" 2> /dev/null || true
            break
        fi
        sleep 1
    done
    wait "$pid" || status=$?
    return "$status"
}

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
    tar -cf - -C "$(dirname "$kit")" kit | /usr/bin/openssl enc -e -salt "${cipher[@]}" -out "$file" 3<<<"$key"
    echo "kit: $(wc -l < "$kit/bundles.txt" | tr -d ' ') bundles, $(cat "$kit/xcode-version.txt"), $(du -sh "$file" | cut -f1), encrypted"
    ;;
run)
    work="$(mktemp -d)"
    /usr/bin/openssl enc -d "${cipher[@]}" -in "$file" 3<<<"$key" | tar -xf - -C "$work"
    unset key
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
        if watched "$t" "$kit/bin/swiftpm-testing-helper" --test-bundle-path "$binary" "$binary" --testing-library swift-testing; then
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
    echo "usage: older-macos-tests.sh make|run <kit>" >&2
    exit 2
    ;;
esac
