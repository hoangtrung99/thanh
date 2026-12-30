#!/bin/zsh
# Builds and tests the core with short output. Arguments go to "swift test", e.g. --filter PolicyTests
cd ${0:A:h}; export NO_COLOR=1
logs=$(mktemp -d); swift build --build-tests > $logs/build 2>&1 || { grep -E 'error:' $logs/build | cut -c1-300 | sort -u | head -40; exit 1 }
if (( $# )); then swift test --skip-build "$@" > $logs/some 2>&1; code=$?
else
    # The long replay keeps the main thread busy, on which all the others wait: in a process of its own.
    swift test --skip-build --filter ReplayTests > $logs/replay 2>&1 & replay=$!
    swift test --skip-build --skip ReplayTests > $logs/rest 2>&1; code=$?
    wait $replay || code=1
fi
if (( code )); then grep -hE '✘|Issue recorded|Fatal' $logs/* | cut -c1-300 | sort -u | head -${LINES_MAX:-40}; fi
grep -hE 'Test run with' $logs/*
exit $code
