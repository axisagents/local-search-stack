#!/bin/bash
# Usage: bin/crawl.sh <seed-dir-or-file> [rounds] [crawl-name]
# Copies config/ into Nutch, then runs Nutch's own bin/crawl with Solr indexing.
set -euo pipefail
source "$(dirname "$0")/env.sh"
SEEDS="${1:?seed dir or file}"; ROUNDS="${2:-2}"; NAME="${3:-default}"
SEEDS="$(cd "$(dirname "$SEEDS")" && pwd)/$(basename "$SEEDS")"
cp "$CRAWLER_HOME/config/host-protocol-mapping.txt" \
   "$CRAWLER_HOME/config/regex-urlfilter.txt" "$NUTCH_HOME/conf/"
sed "s|@CHROME_BINARY@|$CRAWLER_HOME/chrome/chrome-headless-shell-mac-arm64/chrome-headless-shell|" \
  "$CRAWLER_HOME/config/nutch-site.xml" > "$NUTCH_HOME/conf/nutch-site.xml"
cd "$NUTCH_HOME"
bin/crawl -i -s "$SEEDS" "$CRAWLER_HOME/crawls/$NAME" "$ROUNDS"
