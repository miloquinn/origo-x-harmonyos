(function (root) {
  'use strict';

  // Lightweight org.jsoup.Jsoup compatibility wrapper backed by ArkWeb DOMParser.
  // Supports the common Document / Element / Elements methods used by Legado 3.0 scripts.

  const text = (value) => value == null ? '' : String(value);

  function ownTextOf(node) {
    if (!node || !node.childNodes) { return ''; }
    let out = '';
    for (let i = 0; i < node.childNodes.length; i++) {
      const child = node.childNodes[i];
      if (child.nodeType === 3) { out += child.nodeValue || ''; }
    }
    return out.replace(/\s+/g, ' ').trim();
  }

  function queryNodes(node, css) {
    if (!node || typeof node.querySelectorAll !== 'function') { return []; }
    const selector = text(css).trim();
    if (!selector) { return []; }
    try { return Array.from(node.querySelectorAll(selector)); } catch (_) {
      if (root.LegadoCss) {
        const res = root.LegadoCss.evaluate(node, selector, true);
        return Array.isArray(res) ? res.filter((n) => n && typeof n.querySelectorAll === 'function') : [];
      }
      return [];
    }
  }

  function wrapElement(node, baseUrl) {
    if (!node) { return null; }
    const el = {
      _node: node,
      select: (css) => wrapElements(queryNodes(node, css), baseUrl),
      selectFirst: (css) => {
        const found = queryNodes(node, css);
        return found.length ? wrapElement(found[0], baseUrl) : null;
      },
      getElementById: (id) => {
        const doc = node.ownerDocument || node;
        const found = doc.getElementById ? doc.getElementById(text(id)) : null;
        return found ? wrapElement(found, baseUrl) : null;
      },
      getElementsByTag: (tag) => wrapElements(Array.from(node.getElementsByTagName ? node.getElementsByTagName(text(tag)) : []), baseUrl),
      getElementsByClass: (cls) => wrapElements(Array.from(node.getElementsByClassName ? node.getElementsByClassName(text(cls)) : []), baseUrl),
      getElementsByAttribute: (attr) => wrapElements(queryNodes(node, `[${text(attr)}]`), baseUrl),
      text: () => text(node.textContent).replace(/\s+/g, ' ').trim(),
      wholeText: () => text(node.textContent),
      ownText: () => ownTextOf(node),
      html: () => text(node.innerHTML),
      outerHtml: () => text(node.outerHTML || node.innerHTML),
      attr: (name) => {
        const key = text(name);
        if (key.startsWith('abs:')) {
          const raw = node.getAttribute ? text(node.getAttribute(key.slice(4))) : '';
          if (!raw) { return ''; }
          try { return new URL(raw, baseUrl || undefined).toString(); } catch (_) { return raw; }
        }
        return node.getAttribute ? text(node.getAttribute(key)) : '';
      },
      hasAttr: (name) => !!(node.hasAttribute && node.hasAttribute(text(name))),
      id: () => text(node.id),
      tagName: () => text(
        typeof node.tagName === 'string'
          ? node.tagName
          : (node.nodeName || (typeof node.tagName === 'function' ? node.tagName() : ''))
      ).toLowerCase(),
      className: () => text(node.className),
      children: () => wrapElements(Array.from(node.children || []), baseUrl),
      parent: () => node.parentElement ? wrapElement(node.parentElement, baseUrl) : null,
      nextElementSibling: () => node.nextElementSibling ? wrapElement(node.nextElementSibling, baseUrl) : null,
      previousElementSibling: () => node.previousElementSibling ? wrapElement(node.previousElementSibling, baseUrl) : null,
      remove: () => { if (node.parentNode) { node.parentNode.removeChild(node); } return el; },
      toString: () => text(node.outerHTML || node.innerHTML || node.textContent)
    };
    return el;
  }

  function wrapElements(nodes, baseUrl) {
    const items = (nodes || []).map((n) => (n && n._node ? n : wrapElement(n, baseUrl))).filter(Boolean);
    const list = items.slice();
    Object.defineProperties(list, {
      size: { enumerable: false, value: () => list.length },
      isEmpty: { enumerable: false, value: () => list.length === 0 },
      get: { enumerable: false, value: (index) => list[Number(index)] || null },
      eq: { enumerable: false, value: (index) => wrapElements(list[Number(index)] ? [list[Number(index)]] : [], baseUrl) },
      first: { enumerable: false, value: () => list[0] || null },
      last: { enumerable: false, value: () => list[list.length - 1] || null },
      text: { enumerable: false, value: () => list.map((item) => item.text()).filter(Boolean).join(' ') },
      eachText: { enumerable: false, value: () => list.map((item) => item.text()) },
      eachAttr: { enumerable: false, value: (name) => list.map((item) => item.attr(name)) },
      html: { enumerable: false, value: () => list.map((item) => item.html()).join('\n') },
      outerHtml: { enumerable: false, value: () => list.map((item) => item.outerHtml()).join('\n') },
      attr: { enumerable: false, value: (name) => (list[0] ? list[0].attr(name) : '') },
      hasAttr: { enumerable: false, value: (name) => list.some((item) => item.hasAttr(name)) },
      select: { enumerable: false, value: (css) => {
        const merged = [];
        for (const item of list) { merged.push.apply(merged, queryNodes(item._node, css)); }
        return wrapElements(merged, baseUrl);
      } },
      remove: { enumerable: false, value: () => { for (const item of list) { item.remove(); } return list; } },
      toArray: { enumerable: false, value: () => list.slice() }
    });
    return list;
  }

  function parse(html, baseUrl) {
    if (typeof root.DOMParser !== 'function') {
      throw new Error('org.jsoup.Jsoup.parse requires ArkWeb DOMParser.');
    }
    const doc = new root.DOMParser().parseFromString(text(html), 'text/html');
    const wrapped = wrapElement(doc, baseUrl);
    if (wrapped) {
      wrapped.body = () => wrapElement(doc.body || doc.documentElement, baseUrl);
      wrapped.head = () => wrapElement(doc.head, baseUrl);
      wrapped.title = () => text(doc.title);
    }
    return wrapped;
  }

  root.LegadoJsoup = Object.freeze({ parse, parseBodyFragment: parse });
})(globalThis);
