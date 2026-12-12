#!/bin/bash
# Starts Solr on 127.0.0.1:8983 and creates the "nutch" core on first run.
set -euo pipefail
source "$(dirname "$0")/env.sh"
if ! curl -sf "http://localhost:8983/solr/admin/info/system" >/dev/null; then
  "$SOLR_HOME_DIR/bin/solr" start --host 127.0.0.1 -p 8983 2>&1 | grep -v jattach || true
fi
CORE="$SOLR_HOME_DIR/server/solr/nutch"
if [ ! -f "$CORE/core.properties" ]; then
  # The solr create CLI doesn't copy the configset from a path containing a space, so do it by hand.
  [ -d "$CORE/conf" ] || { mkdir -p "$CORE"; cp -r "$SOLR_HOME_DIR/server/solr/configsets/nutch/conf" "$CORE/conf"; }
  curl -sf "http://localhost:8983/solr/admin/cores?action=CREATE&name=nutch&instanceDir=nutch" >/dev/null
fi
# An existing core loads in the background after a cold start; wait for it to answer.
for _ in $(seq 1 60); do
  curl -sf "http://localhost:8983/solr/nutch/admin/ping" >/dev/null && { echo "Solr running: http://localhost:8983/solr/#/nutch"; exit 0; }
  sleep 1
done
echo "Solr core 'nutch' did not come up within 60s; see $SOLR_HOME_DIR/server/logs/solr.log" >&2
exit 1
