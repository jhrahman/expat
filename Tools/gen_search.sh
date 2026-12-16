#!/bin/zsh
# Writes build/gen/SearchIndex.swift from the sources. Called by build.sh, test.sh and headless.sh.
set -e
cd "$(dirname "$0")/.."
mkdir -p build/gen
# Compiled once, and again only when the generator changes.
if [[ ! -x build/gen/make_search_index || Tools/make_search_index.swift -nt build/gen/make_search_index ]]; then
  swiftc -O -o build/gen/make_search_index Tools/make_search_index.swift
fi
build/gen/make_search_index Sources/Expat build/gen/SearchIndex.swift
