package org.apache.nutch.protocol.interactiveselenium.handlers;

import java.lang.invoke.MethodHandles;
import java.net.URL;
import java.util.LinkedHashMap;
import java.util.Map;

import org.apache.hadoop.conf.Configuration;
import org.apache.nutch.util.NutchConfiguration;
import org.openqa.selenium.JavascriptExecutor;
import org.openqa.selenium.WebDriver;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

/**
 * Waits for late content (API calls, timers) before Nutch reads the page.
 *
 * Two modes, picked per URL:
 *  - selector: if waitforcontent.selectors has an entry for the URL, wait until
 *    that CSS selector matches an element with visible text. Use this for sites
 *    you know; it is the reliable mode.
 *  - settle: otherwise wait until the page's text (hashed) and element count
 *    stop changing for waitforcontent.quiet.ms and no loading indicator is showing
 *    (aria-busy, spinner or skeleton classes, or a short "Loading..." body).
 *    Content that arrives after a longer silence than quiet.ms is missed.
 * Both modes stop at waitforcontent.max.ms and return whatever has rendered.
 *
 * Settings come from nutch-site.xml. Handlers get no Configuration from
 * protocol-interactiveselenium (no-arg constructor), so this loads one itself.
 *
 * Contract with protocol-interactiveselenium 1.23: always return the page
 * source and never throw, because the caller concatenates the return value and
 * only cleans up the browser if nothing throws.
 */
public class WaitForContentHandler implements InteractiveSeleniumHandler {

  private static final Logger LOG = LoggerFactory
      .getLogger(MethodHandles.lookup().lookupClass());

  private static final String SNAPSHOT_JS = String.join("\n",
      "var b = document.body;",
      "if (!b) return '1|0|0';",
      "var t = (b.innerText || '').trim();",
      "var busy = document.readyState !== 'complete';",
      "if (!busy) {",
      "  var els = document.querySelectorAll(",
      "    '[aria-busy=\"true\"], [class*=\"spinner\"], [class*=\"skeleton\"]');",
      "  for (var i = 0; i < els.length; i++) {",
      "    if (els[i].offsetParent !== null) { busy = true; break; }",
      "  }",
      "}",
      "if (!busy && t.length < 200 && /loading|please wait/i.test(t)) busy = true;",
      // Hash the text, not just its length: a counter going 1 -> 2 keeps the length.
      "var h = 5381;",
      "for (var j = 0; j < t.length; j++) h = ((h * 33) ^ t.charCodeAt(j)) | 0;",
      "return (busy ? '1' : '0') + '|' + t.length + '|' + h + '|'",
      "  + document.getElementsByTagName('*').length;");

  private static final String SELECTOR_JS = String.join("\n",
      "var els = document.querySelectorAll(arguments[0]);",
      "for (var i = 0; i < els.length; i++) {",
      "  if ((els[i].innerText || '').trim().length > 0) return true;",
      "}",
      "return false;");

  private static volatile Settings settings;

  private static final class Settings {
    long maxMs;
    long quietMs;
    long pollMs;
    // key: "host" (matches host and its subdomains) or "http(s)://..." URL prefix
    Map<String, String> selectors = new LinkedHashMap<>();
  }

  private static Settings settings() {
    if (settings == null) {
      synchronized (WaitForContentHandler.class) {
        if (settings == null) {
          Configuration conf = NutchConfiguration.create();
          Settings s = new Settings();
          s.maxMs = conf.getLong("waitforcontent.max.ms", 10000);
          s.quietMs = conf.getLong("waitforcontent.quiet.ms", 1000);
          s.pollMs = conf.getLong("waitforcontent.poll.ms", 200);
          String raw = conf.get("waitforcontent.selectors", "");
          for (String entry : raw.split(";")) {
            int eq = entry.indexOf('=');
            if (eq <= 0) continue;
            String key = entry.substring(0, eq).trim();
            String sel = entry.substring(eq + 1).trim();
            if (!key.isEmpty() && !sel.isEmpty()) s.selectors.put(key, sel);
          }
          LOG.info("WaitForContentHandler settings: max={}ms quiet={}ms poll={}ms selectors={}",
              s.maxMs, s.quietMs, s.pollMs, s.selectors);
          settings = s;
        }
      }
    }
    return settings;
  }

  @Override
  public boolean shouldProcessURL(String url) {
    return true;
  }

  @Override
  public String processDriver(WebDriver driver) {
    if (driver == null) return "";
    long start = System.currentTimeMillis();
    String url = "?";
    String outcome = "error";
    try {
      Settings s = settings();
      url = driver.getCurrentUrl();
      String selector = selectorFor(s, url);
      JavascriptExecutor js = (JavascriptExecutor) driver;
      long deadline = start + s.maxMs;
      outcome = "timeout";

      if (selector != null) {
        while (System.currentTimeMillis() < deadline) {
          if (Boolean.TRUE.equals(js.executeScript(SELECTOR_JS, selector))) {
            outcome = "selector " + selector;
            break;
          }
          Thread.sleep(s.pollMs);
        }
      } else {
        String last = null;
        long stableSince = System.currentTimeMillis();
        while (System.currentTimeMillis() < deadline) {
          String snap = String.valueOf(js.executeScript(SNAPSHOT_JS));
          long now = System.currentTimeMillis();
          if (!snap.equals(last)) {
            last = snap;
            stableSince = now;
          } else if (snap.startsWith("0|") && now - stableSince >= s.quietMs) {
            outcome = "settled";
            break;
          }
          Thread.sleep(s.pollMs);
        }
      }
    } catch (InterruptedException e) {
      Thread.currentThread().interrupt();
      outcome = "interrupted";
    } catch (Throwable t) {
      LOG.warn("WaitForContentHandler: wait failed for {}: {}", url, t.toString());
    }

    String html = "";
    try {
      html = driver.getPageSource();
    } catch (Throwable t) {
      LOG.warn("WaitForContentHandler: could not read page source for {}: {}", url, t.toString());
    }
    LOG.info("WaitForContentHandler: {} waited {} ms ({})", url,
        System.currentTimeMillis() - start, outcome);
    return html == null ? "" : html;
  }

  private static String selectorFor(Settings s, String url) {
    String host = "";
    try {
      host = new URL(url).getHost().toLowerCase();
    } catch (Exception e) {
      // not a parseable URL; only prefix keys can match
    }
    for (Map.Entry<String, String> e : s.selectors.entrySet()) {
      String key = e.getKey();
      if (key.startsWith("http://") || key.startsWith("https://")) {
        if (url.startsWith(key)) return e.getValue();
      } else {
        String k = key.toLowerCase();
        if (host.equals(k) || host.endsWith("." + k)) return e.getValue();
      }
    }
    return null;
  }
}
