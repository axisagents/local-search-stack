#!/bin/bash
# Compiles handler/ into wait-handlers.jar and registers it with Nutch's
# protocol-interactiveselenium plugin. Safe to re-run.
set -euo pipefail
source "$(dirname "$0")/env.sh"
P="$NUTCH_HOME/plugins/protocol-interactiveselenium"
OUT="$CRAWLER_HOME/handler/build"
rm -rf "$OUT"; mkdir -p "$OUT/classes"
CP="$NUTCH_HOME/lib/*:$NUTCH_HOME/plugins/lib-selenium/*:$P/protocol-interactiveselenium.jar"
find "$CRAWLER_HOME/handler/src" -name '*.java' | sed 's/.*/"&"/' > "$OUT/sources.txt"  # quoted: the path may contain a space
"$JAVA_HOME/bin/javac" --release 17 -nowarn -cp "$CP" -d "$OUT/classes" @"$OUT/sources.txt"
"$JAVA_HOME/bin/jar" --create --file "$P/wait-handlers.jar" -C "$OUT/classes" .
# Add the jar to the plugin's runtime libraries once.
if ! grep -q 'wait-handlers.jar' "$P/plugin.xml"; then
  sed -i '' 's|      <library name="protocol-interactiveselenium.jar">|      <library name="wait-handlers.jar"/>\
      <library name="protocol-interactiveselenium.jar">|' "$P/plugin.xml"
fi
echo "Built $P/wait-handlers.jar"
