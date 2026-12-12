# Sourced by the other scripts. Paths are relative to this folder, so the folder
# can live anywhere. Nothing here touches system Java or ~/Library.
CRAWLER_HOME="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export CRAWLER_HOME
export JAVA_HOME="$CRAWLER_HOME/jdk/Contents/Home"
export NUTCH_HOME="$CRAWLER_HOME/nutch"
export SOLR_HOME_DIR="$CRAWLER_HOME/solr"
export SOLR_URL="http://localhost:8983/solr/nutch"
export SOLR_JETTY_HOST="127.0.0.1"
# chromedriver for protocol-selenium; avoids Selenium Manager downloading one.
# JDK_JAVA_OPTIONS (not NUTCH_OPTS) because bin/nutch word-splits NUTCH_OPTS,
# which breaks when this folder's path contains a space.
export JDK_JAVA_OPTIONS="-Dwebdriver.chrome.driver=\"$CRAWLER_HOME/chrome/chromedriver-mac-arm64/chromedriver\""
export NUTCH_LOG_DIR="$CRAWLER_HOME/logs"
mkdir -p "$NUTCH_LOG_DIR" "$CRAWLER_HOME/crawls"
