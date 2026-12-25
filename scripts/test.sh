#!/usr/bin/env bash
# Runs the logic tests.
cd "$(dirname "$0")/.." && swift test "$@"
