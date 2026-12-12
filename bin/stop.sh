#!/bin/bash
source "$(dirname "$0")/env.sh"
"$SOLR_HOME_DIR/bin/solr" stop -p 8983
