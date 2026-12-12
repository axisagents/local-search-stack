#!/bin/bash
# Downloads and unpacks JDK 17, Nutch 1.23, Solr 9.11 and Chrome for Testing
# into this folder, verifies checksums, deletes the archives, builds the wait
# handler and prepares the "nutch" Solr configset.
# Safe to re-run: skips anything already present.
set -euo pipefail
source "$(dirname "$0")/env.sh"
if [ "$(uname -s)-$(uname -m)" != "Darwin-arm64" ]; then
  echo "This setup only supports macOS on Apple Silicon." >&2; exit 1
fi
cd "$CRAWLER_HOME"; mkdir -p downloads

# fetch <url> <file>: drops a stalled connection after 30s and resumes, up to 8 tries.
fetch() {
  local rc=1 i
  echo "Downloading $(basename "$2")"
  rm -f "$2"
  for i in 1 2 3 4 5 6 7 8; do
    rc=0
    curl -fsSL --connect-timeout 20 --speed-limit 10000 --speed-time 30 -C - -o "$2" "$1" || rc=$?
    [ "$rc" -eq 0 ] && return 0
    [ "$rc" -eq 22 ] && break   # HTTP error such as 404: retrying won't help
    sleep 2
  done
  echo "Download failed (curl exit $rc): $1" >&2
  return "$rc"
}

# downloads.apache.org drops old releases; archive.apache.org keeps them all but is slower.
fetch_apache() {
  local f; f="$(basename "$1")"
  fetch "https://downloads.apache.org/$1" "downloads/$f" \
    || fetch "https://archive.apache.org/dist/$1" "downloads/$f"
}

if [ ! -x "$JAVA_HOME/bin/javac" ]; then
  J=$(curl -fsS --max-time 60 --retry 3 "https://api.adoptium.net/v3/assets/latest/17/hotspot?architecture=aarch64&image_type=jdk&os=mac&vendor=eclipse")
  URL=$(echo "$J" | python3 -c 'import sys,json;print(json.load(sys.stdin)[0]["binary"]["package"]["link"])')
  SHA=$(echo "$J" | python3 -c 'import sys,json;print(json.load(sys.stdin)[0]["binary"]["package"]["checksum"])')
  fetch "$URL" downloads/jdk17.tar.gz
  (cd downloads && echo "$SHA  jdk17.tar.gz" | shasum -a 256 -c)
  mkdir -p jdk && tar xzf downloads/jdk17.tar.gz -C jdk --strip-components=1
fi

if [ ! -d nutch ]; then
  fetch_apache nutch/1.23/apache-nutch-1.23-bin.tar.gz
  fetch_apache nutch/1.23/apache-nutch-1.23-bin.tar.gz.sha512
  (cd downloads && shasum -a 512 -c apache-nutch-1.23-bin.tar.gz.sha512)
  tar xzf downloads/apache-nutch-1.23-bin.tar.gz && mv apache-nutch-1.23 nutch
fi
# Upstream bin/crawl calls $bin/nutch unquoted once (generate step), which
# breaks when the path has a space. Quote it.
sed -i '' 's|^  \$bin/nutch generate |  "$bin/nutch" generate |' nutch/bin/crawl

if [ ! -d solr ]; then
  fetch_apache solr/solr/9.11.0/solr-9.11.0.tgz
  fetch_apache solr/solr/9.11.0/solr-9.11.0.tgz.sha512
  (cd downloads && shasum -a 512 -c solr-9.11.0.tgz.sha512)
  tar xzf downloads/solr-9.11.0.tgz && mv solr-9.11.0 solr
fi

CH="chrome/chrome-headless-shell-mac-arm64/chrome-headless-shell"
CD="chrome/chromedriver-mac-arm64/chromedriver"
if [ ! -x "$CH" ] || [ ! -x "$CD" ]; then
  CFT=$(curl -fsS --max-time 60 --retry 3 https://googlechromelabs.github.io/chrome-for-testing/last-known-good-versions-with-downloads.json)
  mkdir -p chrome
  for u in $(echo "$CFT" | python3 -c 'import sys,json;s=json.load(sys.stdin)["channels"]["Stable"];[print(x["url"]) for k in ("chrome-headless-shell","chromedriver") for x in s["downloads"][k] if x["platform"]=="mac-arm64"]'); do
    fetch "$u" "downloads/$(basename "$u")"
    (cd chrome && unzip -qo "../downloads/$(basename "$u")")
  done
  xattr -dr com.apple.quarantine chrome 2>/dev/null || true
fi
chmod +x bin/*.sh
# Archives are only needed until they're unpacked and verified.
rm -rf downloads
"$CRAWLER_HOME/bin/build-handler.sh"

# Solr configset built from Nutch's reference schema.
CS="$SOLR_HOME_DIR/server/solr/configsets/nutch"
if [ ! -d "$CS" ]; then
  cp -r "$SOLR_HOME_DIR/server/solr/configsets/_default" "$CS"
  rm -f "$CS/conf/managed-schema.xml" "$CS/conf/managed-schema"
  cp "$NUTCH_HOME/plugins/indexer-solr/schema.xml" "$CS/conf/schema.xml"
fi
echo "Setup done. Next: bin/start.sh"
