# local-search-stack

Crawl websites and search what you find, entirely on your own Mac. Nutch crawls
the pages, Tika pulls the text out of them (PDFs included), and Solr stores and
searches the results. Pages that need JavaScript render in headless Chrome.
There are no API keys and no per-page cost.

**macOS on Apple Silicon only.** You need `curl`, `unzip` and `python3`, plus
about 1.3 GB of disk. Nothing is installed outside this folder.

| Piece | Version | Where |
|---|---|---|
| Java (Temurin JDK) | 17 | `jdk/` |
| Apache Nutch, with Tika 3.3.1 inside | 1.23 | `nutch/` |
| Apache Solr, core `nutch` | 9.11.0 | `solr/` |
| Chrome headless shell + chromedriver | current stable | `chrome/` |

This is not a web search engine. It only searches pages you've told it to
crawl, so you bring the starting URLs.

Using this from an AI agent? [AGENTS.md](AGENTS.md) has when to use it, tested
search queries and fixes for missing pages.

## Quick start

```bash
git clone https://github.com/axisagents/local-search-stack.git
cd local-search-stack
bin/setup.sh                      # downloads and unpacks everything, a few minutes
bin/start.sh                      # starts Solr on 127.0.0.1:8983

mkdir -p seeds
echo "https://nutch.apache.org/" > seeds/urls.txt
bin/crawl.sh seeds 2 my-crawl     # crawl 2 rounds deep, index into Solr

curl 'http://localhost:8983/solr/nutch/select?q=content:plugin&fl=url,title'
bin/stop.sh
```

The crawl command is `bin/crawl.sh <seed-dir> [rounds] [name]`. Seeds are text
files with one URL per line. Round 1 fetches the seeds, and each later round
follows the links found so far. Crawls stay on the seed sites unless you set
`db.ignore.external.links` to `false`. Crawl data goes to `crawls/<name>/`,
logs to `logs/`. Nutch obeys robots.txt.

All crawls share one Solr core, so a search covers everything you've indexed.
You can also browse it at http://localhost:8983/solr/#/nutch. Solr has no
password here and listens on 127.0.0.1 only. Keep it that way. If another Solr
already uses port 8983, stop it first.

## Which pages get a browser

`config/host-protocol-mapping.txt` decides. Hosts listed there with
`org.apache.nutch.protocol.interactiveselenium.Http` render in headless Chrome,
then wait for late content (below). Everything else
uses plain HTTP, which is much faster. Add only the JS-heavy hosts. `127.0.0.1` is
there only for the smoke test.

Edit settings in `config/`, not in `nutch/conf/`. `bin/crawl.sh` copies them over on every run.

## Waiting for late content

`handler/src/.../WaitForContentHandler.java` runs on every rendered page, after
the load event and before Nutch reads the HTML. It has two modes:

- **Selector mode**, for sites you know. Add `host=css-selector` or
  `https://url-prefix=css-selector` to `waitforcontent.selectors` in
  `config/nutch-site.xml`, with entries separated by `;`. The wait ends when the
  selector matches an element with visible text. This is the reliable mode.
  URL-prefix keys are matched against the browser's URL after redirects.
- **Settle mode**, for everything else. The wait ends when the page's text and
  element count have been unchanged for `waitforcontent.quiet.ms` (1000) and no
  spinner, skeleton, `aria-busy` or short "Loading..." text is showing. Content
  that arrives after a longer quiet gap is missed: use a selector for that site.

Both modes stop at `waitforcontent.max.ms` (10000) and index whatever has
rendered. Each URL's wait and its outcome are logged to `logs/hadoop.log` as
`WaitForContentHandler: <url> waited N ms (...)`.

The cost: every rendered HTML page waits at least about 1 second. Only HTML
responses go through Chrome. A real robots.txt and PDFs are fetched directly,
with no wait. A missing robots.txt does go through Chrome when the site serves
its 404 as an HTML page, which costs about 1 second per host per round.

## Smoke test

```bash
python3 -m http.server 8765 --bind 127.0.0.1 --directory test-site &
bin/crawl.sh test-site/seeds3 1 wait
curl 'http://localhost:8983/solr/nutch/select?q=*:*&fl=url,content&rows=50'
```

Results from a fresh clone on 13 Dec 2026, one round, 72s for 9 URLs:

| Page | Fetched by | Wait | Indexed |
|---|---|---|---|
| `static.html` | HTTP | none | marker found |
| `doc.pdf` | HTTP, parsed by Tika | none | marker found |
| `js.html` (localhost) | HTTP | none | "Loading...", no browser by design |
| `js.html` | Chrome | 1.1s, settled | marker found |
| `delayed.html` ("Loading..." for 1.5s) | Chrome | 2.6s, settled | marker found |
| `delayed-silent.html` (empty for 0.5s) | Chrome | 1.7s, settled | marker found |
| `selector.html` (quiet 3s, selector `#late`) | Chrome | 3.2s, selector | marker found |
| `selector-nomap.html` (same, no selector) | Chrome | 1.1s, settled | **missed**: the expected settle-mode limit |
| `ticker.html` (changes every 300ms) | Chrome | 10.2s, cap | page indexed at the cap |

`bin/crawl.sh test-site/seeds4 1 robots` checks robots.txt on a rendered host:
`blocked.html` is denied on both hosts and stays out of Solr, and `doc.pdf` on
the rendered host is indexed through Tika with no browser wait.

## Quirks

Nutch and Solr both trip over folder paths that contain a space. These
workarounds are already in place:

- `bin/setup.sh` quotes one unquoted call in Nutch's `bin/crawl` (generate step).
- The chromedriver path goes through `JDK_JAVA_OPTIONS`, because `bin/nutch` word-splits `NUTCH_OPTS`.
- `index-more` is disabled. It can't load `date-styles.txt` from such a path.
- The Solr core is created through the Core Admin API, because `bin/solr create` doesn't copy the configset.
- `bin/build-handler.sh` quotes the source paths it hands to `javac`.

One quirk has nothing to do with spaces: `parser.skip.truncated` is `false`.
Otherwise Nutch skips any rendered page whose DOM comes out smaller than the raw HTML.

After editing `handler/src`, run `bin/build-handler.sh`.

## Remove

Run `bin/stop.sh`, then delete this folder. Hadoop's local mode leaves empty
temp folders in `/tmp/hadoop` and `/tmp/hadoop-$USER`, which macOS clears on its own.

## License

MIT. See [LICENSE](LICENSE). The exception is `config/regex-urlfilter.txt`, which
comes from Apache Nutch and stays under the Apache License 2.0.

Java, Nutch, Solr and Chrome are not in this repo. `bin/setup.sh` downloads them
from their publishers, and each keeps its own license.
