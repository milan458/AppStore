import Foundation

/// JavaScript and HTML for the v1.1 reader. Kept in one place so they can be checked outside Xcode
/// (the scripts are plain ES5 and were tested with jsdom while writing them).
enum ReaderScripts {
    /// Runs in the hidden capture web view. Returns a JSON string:
    /// `{title, byline, siteName, html, text, excerpt}`. `html` contains only text-level tags, links and images.
    /// Heuristic: score the parents of paragraph-like elements by text length and commas, discount link-heavy
    /// blocks and boilerplate class names, pick the best block and its article-like siblings.
    static let extract = #"""
(function () {
  try {
    var doc = document;
    function meta(n) {
      var m = doc.querySelector('meta[property="' + n + '"]') || doc.querySelector('meta[name="' + n + '"]');
      return m ? (m.getAttribute('content') || '').trim() : '';
    }
    function txt(el) { return (el && el.textContent ? el.textContent : '').replace(/\s+/g, ' ').trim(); }
    var title = meta('og:title') || meta('twitter:title') || (doc.title || '').trim();
    var byline = meta('author') || meta('article:author');
    if (!byline) {
      var b = doc.querySelector('[rel="author"], [itemprop="author"], .byline, .author-name, .author');
      if (b) byline = txt(b);
    }
    if (byline.length > 100) byline = '';
    var siteName = meta('og:site_name');
    var excerpt = meta('og:description') || meta('description');
    if (!doc.body) return JSON.stringify({ title: title, byline: byline, siteName: siteName, html: '', text: '', excerpt: excerpt });

    var root = doc.body.cloneNode(true);
    var junk = 'script,style,noscript,iframe,object,embed,svg,canvas,form,button,input,select,textarea,nav,footer,aside,' +
      '[role="navigation"],[role="banner"],[role="contentinfo"],[role="complementary"],[role="dialog"],[aria-hidden="true"],[hidden]';
    var nodes = root.querySelectorAll(junk);
    for (var i = 0; i < nodes.length; i++) { if (nodes[i].parentNode) nodes[i].parentNode.removeChild(nodes[i]); }
    var badName = /(comment|disqus|footer|sidebar|related|recommend|promo|sponsor|advert|\bads?\b|share|social|newsletter|subscribe|cookie|consent|popup|modal|breadcrumb|pagination|menu|masthead|signup|paywall)/i;
    var goodName = /(article|content|entry|post|story|body|main|text|prose|blog|reader)/i;
    var all = root.querySelectorAll('div,section,header,ul,ol,table,span,aside');
    for (var j = 0; j < all.length; j++) {
      var el = all[j];
      var name = (el.className && typeof el.className === 'string' ? el.className : '') + ' ' + (el.id || '');
      if (badName.test(name) && !goodName.test(name) && el.tagName !== 'BODY') {
        if (el.parentNode) el.parentNode.removeChild(el);
      }
    }

    function linkDensity(el) {
      var total = txt(el).length;
      if (!total) return 0;
      var links = el.querySelectorAll('a'), l = 0;
      for (var k = 0; k < links.length; k++) l += txt(links[k]).length;
      return l / total;
    }

    var scores = new Map();
    function addScore(el, s) {
      if (!el || el === root.parentNode) return;
      if (!scores.has(el)) {
        var base = 0;
        var n = (el.className && typeof el.className === 'string' ? el.className : '') + ' ' + (el.id || '');
        if (goodName.test(n)) base += 25;
        if (badName.test(n)) base -= 25;
        if (el.tagName === 'ARTICLE' || el.tagName === 'MAIN') base += 30;
        scores.set(el, base);
      }
      scores.set(el, scores.get(el) + s);
    }
    var paras = root.querySelectorAll('p,pre,blockquote,td,li,h2,h3');
    for (var p = 0; p < paras.length; p++) {
      var t = txt(paras[p]);
      if (t.length < 25) continue;
      var s = 1 + (t.split(',').length - 1) + Math.min(Math.floor(t.length / 100), 3);
      addScore(paras[p].parentElement, s);
      if (paras[p].parentElement) addScore(paras[p].parentElement.parentElement, s / 2);
    }
    var best = null, bestScore = 0;
    scores.forEach(function (v, el) {
      var adj = v * (1 - linkDensity(el));
      if (adj > bestScore) { best = el; bestScore = adj; }
    });
    if (!best) best = root.querySelector('article') || root.querySelector('main') || root;

    // Include siblings that look like part of the same article.
    var parts = [best];
    if (best.parentElement && best !== root) {
      var sibs = best.parentElement.children;
      parts = [];
      for (var q = 0; q < sibs.length; q++) {
        var sib = sibs[q];
        if (sib === best) { parts.push(sib); continue; }
        var sv = scores.has(sib) ? scores.get(sib) * (1 - linkDensity(sib)) : 0;
        var st = txt(sib);
        if (sv >= bestScore * 0.2 || (sib.tagName === 'P' && st.length > 80 && linkDensity(sib) < 0.25)) parts.push(sib);
      }
    }

    var base = doc.baseURI;
    function abs(u) {
      try {
        var x = new URL(u, base);
        return (x.protocol === 'http:' || x.protocol === 'https:' || x.protocol === 'mailto:') ? x.href : '';
      } catch (e) { return ''; }
    }
    function esc(s) { return s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;'); }
    var keep = { P: 'p', H1: 'h2', H2: 'h2', H3: 'h3', H4: 'h4', H5: 'h5', H6: 'h6', UL: 'ul', OL: 'ol', LI: 'li',
      BLOCKQUOTE: 'blockquote', PRE: 'pre', CODE: 'code', EM: 'em', I: 'em', STRONG: 'strong', B: 'strong',
      FIGURE: 'figure', FIGCAPTION: 'figcaption', SUP: 'sup', SUB: 'sub', TABLE: 'table', THEAD: 'thead',
      TBODY: 'tbody', TR: 'tr', TD: 'td', TH: 'th', DL: 'dl', DT: 'dt', DD: 'dd', MARK: 'mark', S: 's', DEL: 'del',
      U: 'u', SMALL: 'small', KBD: 'kbd', CITE: 'cite', Q: 'q' };
    var blocks = { P: 1, H1: 1, H2: 1, H3: 1, H4: 1, H5: 1, H6: 1, LI: 1, BLOCKQUOTE: 1, PRE: 1, FIGCAPTION: 1,
      TR: 1, DT: 1, DD: 1, DIV: 1, SECTION: 1, ARTICLE: 1, HEADER: 1, MAIN: 1, TABLE: 1, UL: 1, OL: 1, FIGURE: 1 };
    var textOut = [];
    var sawHeading = false;
    var current = '';
    function flush() { var c = current.replace(/[ \t]+/g, ' ').trim(); if (c) textOut.push(c); current = ''; }

    function render(node, inPre) {
      if (node.nodeType === 3) {
        var v = node.nodeValue || '';
        current += inPre ? v : v.replace(/\s+/g, ' ');
        return esc(inPre ? v : v.replace(/\s+/g, ' '));
      }
      if (node.nodeType !== 1) return '';
      var tag = node.tagName;
      if (tag === 'BR') { current += '\n'; return '<br>'; }
      if (tag === 'HR') { flush(); return '<hr>'; }
      if (tag === 'IMG' || tag === 'PICTURE') {
        var img = tag === 'IMG' ? node : node.querySelector('img');
        if (!img) return '';
        var src = img.getAttribute('data-src') || img.getAttribute('data-original') || img.getAttribute('data-lazy-src') || img.getAttribute('src') || '';
        if (!src || src.indexOf('data:') === 0) return '';
        var srcAbs = abs(src);
        if (!srcAbs) return '';
        var w = parseInt(img.getAttribute('width') || '0', 10);
        if (w && w < 40) return '';
        return '<img src="' + esc(srcAbs) + '" alt="' + esc(img.getAttribute('alt') || '') + '">';
      }
      if ((tag === 'H1' || tag === 'H2') && !sawHeading) {
        sawHeading = true;
        var ht = txt(node);
        if (ht && (ht === title || title.indexOf(ht) === 0 || ht === (doc.title || '').trim())) return '';
      }
      var isBlock = !!blocks[tag];
      if (isBlock) flush();
      var pre = inPre || tag === 'PRE';
      if ((tag === 'DIV' || tag === 'SECTION' || tag === 'UL' || tag === 'OL' || tag === 'TABLE') && txt(node).length < 200 && linkDensity(node) > 0.5) {
        return '';
      }
      var inner = '';
      for (var c = node.firstChild; c; c = c.nextSibling) inner += render(c, pre);
      if (isBlock) flush();
      if (tag === 'A') {
        var href = node.getAttribute('href') || '';
        if (!href || href.charAt(0) === '#') return inner;
        var absolute = abs(href);
        if (!absolute) return inner;
        return '<a href="' + esc(absolute) + '">' + inner + '</a>';
      }
      var out = keep[tag];
      if (!out) return inner;
      if (!inner.replace(/<br>/g, '').trim() && out !== 'td' && out !== 'th') return '';
      return '<' + out + '>' + inner + '</' + out + '>';
    }

    var html = '';
    for (var r = 0; r < parts.length; r++) html += render(parts[r], false);
    flush();
    var text = textOut.join('\n\n');
    if (!excerpt) excerpt = text.slice(0, 200);
    return JSON.stringify({ title: title, byline: byline, siteName: siteName, html: html, text: text, excerpt: excerpt });
  } catch (e) {
    return JSON.stringify({ title: document.title || '', byline: '', siteName: '', html: '', text: '', excerpt: '', error: String(e) });
  }
})();
"""#

    /// Injected into the reader page: highlights (anchored by text + surrounding context), selection reporting
    /// and live style changes. Exposes `window.dogear`.
    static let reader = #"""
window.dogear = (function () {
  var root = document.getElementById('dg-article');
  function post(msg) {
    try { window.webkit.messageHandlers.dogear.postMessage(msg); } catch (e) {}
  }
  function nodes() {
    var w = document.createTreeWalker(root, NodeFilter.SHOW_TEXT, null);
    var list = [], n, pos = 0;
    while ((n = w.nextNode())) {
      var len = n.nodeValue.length;
      list.push({ node: n, start: pos, end: pos + len });
      pos += len;
    }
    return list;
  }
  function full(list) {
    var parts = [];
    for (var i = 0; i < list.length; i++) parts.push(list[i].node.nodeValue);
    return parts.join('');
  }
  function offsetOf(list, container, offset) {
    var i, x;
    if (container.nodeType === 3) {
      for (i = 0; i < list.length; i++) if (list[i].node === container) return list[i].start + offset;
      return -1;
    }
    var child = container.childNodes[offset];
    if (!child) {
      var last = -1;
      for (i = 0; i < list.length; i++) if (container.contains(list[i].node)) last = list[i].end;
      return last;
    }
    for (i = 0; i < list.length; i++) {
      x = list[i];
      if (child === x.node || child.contains(x.node) || (child.compareDocumentPosition(x.node) & 4)) return x.start;
    }
    return -1;
  }
  function commonSuffix(a, b) {
    var n = 0;
    while (n < a.length && n < b.length && a.charAt(a.length - 1 - n) === b.charAt(b.length - 1 - n)) n++;
    return n;
  }
  function commonPrefix(a, b) {
    var n = 0;
    while (n < a.length && n < b.length && a.charAt(n) === b.charAt(n)) n++;
    return n;
  }
  // Text without white space, and where each character was.
  function squash(t) {
    var s = '', at = [];
    for (var i = 0; i < t.length; i++) { var c = t.charAt(i); if (!/\s/.test(c)) { s += c; at.push(i); } }
    return { s: s, at: at };
  }
  // {start, end} of a highlight. Highlights made in a browser or imported can be spaced differently from this text.
  function locateRange(text, h) {
    var i = locate(text, h);
    if (i >= 0) return { start: i, end: i + h.text.length };
    var hay = squash(text), needle = squash(h.text || '').s;
    var j = locate(hay.s, { text: needle, prefix: squash(h.prefix || '').s, suffix: squash(h.suffix || '').s });
    return j < 0 ? null : { start: hay.at[j], end: hay.at[j + needle.length - 1] + 1 };
  }
  function locate(text, h) {
    if (!h.text) return -1;
    var best = -1, bestScore = -1, i = text.indexOf(h.text);
    while (i !== -1) {
      var before = text.slice(Math.max(0, i - (h.prefix || '').length), i);
      var after = text.slice(i + h.text.length, i + h.text.length + (h.suffix || '').length);
      var score = commonSuffix(before, h.prefix || '') + commonPrefix(after, h.suffix || '');
      if (score > bestScore) { best = i; bestScore = score; }
      i = text.indexOf(h.text, i + 1);
    }
    return best;
  }
  function wrap(start, end, id, color) {
    var list = nodes();
    var targets = [];
    for (var i = 0; i < list.length; i++) {
      var x = list[i];
      if (x.end <= start || x.start >= end) continue;
      targets.push({ node: x.node, s: Math.max(start, x.start) - x.start, e: Math.min(end, x.end) - x.start });
    }
    var first = null;
    for (var j = 0; j < targets.length; j++) {
      var t = targets[j];
      var mid = t.node;
      if (t.s > 0) mid = mid.splitText(t.s);
      if (t.e - t.s < mid.nodeValue.length) mid.splitText(t.e - t.s);
      if (!mid.nodeValue.trim()) continue;
      var mark = document.createElement('mark');
      mark.className = 'dg-hl';
      mark.setAttribute('data-hid', id);
      mark.style.backgroundColor = color;
      mid.parentNode.insertBefore(mark, mid);
      mark.appendChild(mid);
      if (!first) first = mark;
    }
    return first;
  }
  function add(h) {
    var text = full(nodes());
    var at = locateRange(text, h);
    if (!at) return false;
    wrap(at.start, at.end, h.id, h.color);
    return true;
  }
  function remove(id) {
    var marks = root.querySelectorAll('mark[data-hid="' + id + '"]');
    for (var i = 0; i < marks.length; i++) {
      var m = marks[i], p = m.parentNode;
      while (m.firstChild) p.insertBefore(m.firstChild, m);
      p.removeChild(m);
      p.normalize();
    }
  }
  function apply(list) {
    var missing = [];
    for (var i = 0; i < list.length; i++) if (!add(list[i])) missing.push(list[i].id);
    return missing;
  }
  function recolor(id, color) {
    var marks = root.querySelectorAll('mark[data-hid="' + id + '"]');
    for (var i = 0; i < marks.length; i++) marks[i].style.backgroundColor = color;
  }
  function scrollToHighlight(id) {
    var m = root.querySelector('mark[data-hid="' + id + '"]');
    if (m) {
      m.scrollIntoView({ behavior: 'smooth', block: 'center' });
      m.classList.add('dg-flash');
      setTimeout(function () { m.classList.remove('dg-flash'); }, 900);
    }
  }
  function currentSelection() {
    var sel = window.getSelection();
    if (!sel || sel.rangeCount === 0 || sel.isCollapsed) return null;
    var r = sel.getRangeAt(0);
    if (!root.contains(r.commonAncestorContainer)) return null;
    var list = nodes();
    var text = full(list);
    var start = offsetOf(list, r.startContainer, r.startOffset);
    var end = offsetOf(list, r.endContainer, r.endOffset);
    if (start < 0 || end <= start) return null;
    while (start < end && /\s/.test(text.charAt(start))) start++;
    while (end > start && /\s/.test(text.charAt(end - 1))) end--;
    if (end <= start) return null;
    return { text: text.slice(start, end), prefix: text.slice(Math.max(0, start - 40), start), suffix: text.slice(end, end + 40) };
  }
  function report() {
    var s = currentSelection();
    post({ type: 'selection', text: s ? s.text : '', prefix: s ? s.prefix : '', suffix: s ? s.suffix : '' });
  }
  document.addEventListener('mouseup', function () { setTimeout(report, 10); });
  document.addEventListener('keyup', function (e) { if (e.shiftKey || e.key === 'Shift') report(); });
  document.addEventListener('selectionchange', function () {
    var sel = window.getSelection();
    if (!sel || sel.isCollapsed) post({ type: 'selection', text: '', prefix: '', suffix: '' });
  });
  root.addEventListener('click', function (e) {
    var m = e.target.closest ? e.target.closest('mark.dg-hl') : null;
    if (m) post({ type: 'click', id: m.getAttribute('data-hid') });
  });
  function setStyle(fontSize, width, font, theme) {
    var d = document.documentElement;
    d.style.setProperty('--dg-size', fontSize + 'px');
    d.style.setProperty('--dg-width', width + 'px');
    d.setAttribute('data-font', font);
    d.setAttribute('data-theme', theme);
  }
  function clearSelection() { var s = window.getSelection(); if (s) s.removeAllRanges(); }
  return { apply: apply, add: add, remove: remove, recolor: recolor, scrollTo: scrollToHighlight, setStyle: setStyle,
    selection: currentSelection, clearSelection: clearSelection };
})();
"""#

    static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    /// The reader page for an article.
    static func page(_ a: ArticleContent, fallbackTitle: String, host: String, fontSize: Double, width: Double,
                     font: String, theme: String) -> String {
        let title = a.title.isEmpty ? fallbackTitle : a.title
        var metaParts: [String] = []
        if !a.siteName.isEmpty { metaParts.append(a.siteName) } else { metaParts.append(host) }
        if !a.byline.isEmpty { metaParts.append(a.byline) }
        metaParts.append("\(a.readingMinutes) min read")
        let meta = metaParts.map { escape($0) }.joined(separator: " · ")
        return """
        <!doctype html>
        <html data-theme="\(theme)" data-font="\(font)" style="--dg-size: \(Int(fontSize))px; --dg-width: \(Int(width))px;">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <style>\(css)</style>
        </head>
        <body>
        <main id="dg-main">
        <header id="dg-header">
        <div class="dg-meta">\(meta)</div>
        <h1>\(escape(title))</h1>
        </header>
        <article id="dg-article">\(a.html)</article>
        </main>
        </body>
        </html>
        """
    }

    static let css = #"""
    :root { color-scheme: light dark; --bg: #ffffff; --fg: #1d1d1f; --muted: #6e6e73; --link: #0a64d8; --rule: rgba(0,0,0,0.1); --code: rgba(0,0,0,0.05); }
    html[data-theme="sepia"] { color-scheme: light; --bg: #f7f0e2; --fg: #43341f; --muted: #8a7558; --link: #8a4b0f; --rule: rgba(67,52,31,0.15); --code: rgba(67,52,31,0.07); }
    html[data-theme="dark"] { color-scheme: dark; --bg: #1c1c1e; --fg: #e5e5e7; --muted: #98989d; --link: #64a8ff; --rule: rgba(255,255,255,0.12); --code: rgba(255,255,255,0.07); }
    @media (prefers-color-scheme: dark) {
      html[data-theme="auto"] { --bg: #1c1c1e; --fg: #e5e5e7; --muted: #98989d; --link: #64a8ff; --rule: rgba(255,255,255,0.12); --code: rgba(255,255,255,0.07); }
    }
    html { background: var(--bg); }
    body { margin: 0; background: var(--bg); color: var(--fg); -webkit-font-smoothing: antialiased; }
    html[data-font="serif"] body { font-family: "New York", "Iowan Old Style", Charter, Georgia, serif; }
    html[data-font="sans"] body { font-family: -apple-system, "SF Pro Text", "Helvetica Neue", sans-serif; }
    html[data-font="mono"] body { font-family: "SF Mono", Menlo, monospace; }
    #dg-main { max-width: var(--dg-width); margin: 0 auto; padding: 48px 32px 120px; font-size: var(--dg-size); line-height: 1.62; }
    #dg-header h1 { font-size: 1.85em; line-height: 1.2; margin: 0.2em 0 0.9em; letter-spacing: -0.01em; }
    .dg-meta { color: var(--muted); font-family: -apple-system, sans-serif; font-size: 0.72em; text-transform: uppercase; letter-spacing: 0.06em; }
    #dg-article p { margin: 0 0 1.05em; }
    #dg-article h2, #dg-article h3, #dg-article h4 { line-height: 1.3; margin: 1.6em 0 0.6em; }
    #dg-article h2 { font-size: 1.35em; } #dg-article h3 { font-size: 1.15em; } #dg-article h4 { font-size: 1em; }
    #dg-article a { color: var(--link); text-decoration: none; border-bottom: 1px solid color-mix(in srgb, var(--link) 35%, transparent); }
    #dg-article img { max-width: 100%; height: auto; display: block; margin: 1.4em auto; border-radius: 6px; }
    #dg-article figure { margin: 1.6em 0; } #dg-article figcaption { color: var(--muted); font-size: 0.8em; text-align: center; }
    #dg-article blockquote { margin: 1.2em 0; padding: 0 0 0 1em; border-left: 3px solid var(--rule); color: var(--muted); }
    #dg-article pre { background: var(--code); padding: 12px 14px; border-radius: 8px; overflow-x: auto; font-size: 0.8em; line-height: 1.45; }
    #dg-article code { font-family: "SF Mono", Menlo, monospace; font-size: 0.88em; background: var(--code); padding: 0.1em 0.3em; border-radius: 4px; }
    #dg-article pre code { background: none; padding: 0; }
    #dg-article hr { border: 0; border-top: 1px solid var(--rule); margin: 2em 0; }
    #dg-article table { border-collapse: collapse; font-size: 0.85em; margin: 1.2em 0; }
    #dg-article td, #dg-article th { border: 1px solid var(--rule); padding: 4px 8px; }
    #dg-article li { margin: 0.3em 0; }
    mark.dg-hl { color: inherit; border-radius: 3px; padding: 0.05em 0; cursor: pointer; transition: box-shadow 0.3s; }
    mark.dg-flash { box-shadow: 0 0 0 3px rgba(255, 159, 10, 0.7); }
    ::selection { background: rgba(10, 132, 255, 0.28); }
    """#
}
