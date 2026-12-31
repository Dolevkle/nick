(() => {
  const clean = text => text.replace(/\s+/g, " ").trim();
  const style = el => getComputedStyle(el);
  const inline = new Set(["inline", "contents"]);
  const box = el => el.getBoundingClientRect();
  const is_shown = el => {
    for (let at = el; at; at = at.parentElement) {
      const s = style(at);
      if (s.visibility !== "visible" || +s.opacity < 0.6 || s.display === "none") return false;
    }
    return true;
  };
  const sees = (el, x, y) => {
    const top = document.elementFromPoint(x, y);
    return top && (el.contains(top) || top.contains(el));
  };
  const colour = el => {
    const s = style(el), edge = ["Top", "Left", "Bottom", "Right"].every(k => parseFloat(s[`border${k}Width`]) > 0 && !/, 0\)$|transparent/.test(s[`border${k}Color`]));
    return edge || s.boxShadow !== "none" || !/rgba\(.*, 0\)|transparent/.test(s.backgroundColor);
  };
  const ground = el => {
    for (let at = el; at; at = at.parentElement) if (!/rgba\(.*, 0\)|transparent/.test(style(at).backgroundColor)) return style(at).backgroundColor;
    return "rgb(255, 255, 255)";
  };
  const has_edge = el => {
    if (!colour(el)) return false;
    const s = style(el), edge = parseFloat(s.borderTopWidth) > 0 && parseFloat(s.borderLeftWidth) > 0 || s.boxShadow !== "none";
    return edge || !el.parentElement || ground(el) !== ground(el.parentElement);
  };
  const parts = el => {
    const out = [], walk = document.createTreeWalker(el, NodeFilter.SHOW_ELEMENT | NodeFilter.SHOW_TEXT);
    for (let n = walk.currentNode; n; n = walk.nextNode()) {
      if (n.nodeType === 3) {
        if (!n.data.trim() || !is_shown(n.parentElement)) continue;
        const r = document.createRange();
        r.selectNodeContents(n);
        for (const b of r.getClientRects()) if (b.width > 1 && b.height > 1) out.push(b);
      } else if (["IMG", "svg", "VIDEO", "CANVAS", "INPUT", "BUTTON"].includes(n.tagName) && is_shown(n) && (n !== el || has_edge(n))) {
        const b = box(n);
        if (b.width > 3 && b.height > 3) out.push(b);
      }
    }
    return out;
  };
  const around = boxes => {
    const x = Math.min(...boxes.map(b => b.x)), y = Math.min(...boxes.map(b => b.y));
    return { x, y, width: Math.max(...boxes.map(b => b.right)) - x, height: Math.max(...boxes.map(b => b.bottom)) - y };
  };
  const leaves = [...document.body.querySelectorAll("*")].filter(el => {
    if (["SCRIPT", "STYLE", "NOSCRIPT", "OPTION"].includes(el.tagName) || el.closest("svg") || clean(el.textContent).length < 2) return false;
    if (inline.has(style(el).display) || !is_shown(el)) return false;
    return [...el.querySelectorAll("*")].every(k => k.closest("svg") || inline.has(style(k).display) || k.tagName === "IMG" || !clean(k.textContent));
  });
  const texts_in = el => leaves.filter(l => el.contains(l)).length;
  const twins = el => {
    const p = el.parentElement;
    if (!p) return 0;
    const name = el.className?.toString().split(/\s+/)[0] ?? "";
    return [...p.children].filter(k => k.tagName === el.tagName && (k.className?.toString().split(/\s+/)[0] ?? "") === name && is_shown(k)).length;
  };
  const MARKED = "li,article,[role=listitem],[role=article],[role=row],[role=option],[role=gridcell]";
  const is_bar = el => box(el).width > innerWidth * 0.6 && el.querySelectorAll("a,button").length > 2;
  const is_item = el => !is_bar(el) && (el.matches(MARKED) || twins(el) >= 3 && box(el).height > 24 && (texts_in(el) > 1 || el.querySelector("img,svg")) || has_edge(el));
  const holds_items = el => {
    const seen = new Map();
    for (const k of el.querySelectorAll("*")) if (is_shown(k) && k.parentElement && (k.matches(MARKED) || twins(k) >= 3 && texts_in(k) > 1)) seen.set(k.parentElement, (seen.get(k.parentElement) ?? 0) + 1);
    return [...seen.values()].some(n => n > 1);
  };
  const CONTROL = "button,input,select,textarea,[role=button],[role=tab],[role=menuitem],[role=checkbox],[role=textbox],[role=switch]";
  const whole = innerWidth * innerHeight;
  const fits = b => b.height <= 320 && b.width * b.height <= whole * 0.45;
  const control_at = el => {
    const c = el.closest(CONTROL) ?? (el.closest("a") && has_edge(el.closest("a")) ? el.closest("a") : null);
    return c && box(c).height < 80 && texts_in(c) < 3 ? c : null;
  };
  const choose = el => {
    const control = control_at(el);
    if (control && has_edge(control)) return ["button", control];
    if (["IMG", "VIDEO", "CANVAS"].includes(el.tagName) && box(el).width >= 80 && box(el).height >= 80) return ["picture", el];
    const pre = el.closest("pre");
    if (pre) return ["code block", pre];
    const cell = el.closest("td,th");
    const table = cell?.closest("table");
    if (cell && (table.querySelector("th") || table.rows.length > 2 && cell.parentElement.cells.length > 1) && !cell.querySelector("table") && texts_in(cell) < 5 && fits(box(cell))) return ["table cell", cell];
    let best = control ?? el, kind = /^H[1-6]$/.test(el.tagName) ? "heading" : control ? "button" : "paragraph";
    for (let at = best.parentElement === null ? best : best; at && at !== document.body; at = at.parentElement) {
      const b = box(at);
      if (!fits(b) || holds_items(at) || texts_in(at) > 10) break;
      if (is_item(at) && b.width > 8) { best = at; kind = at === el || texts_in(at) < 2 ? kind : "item"; }
    }
    return [kind, best];
  };
  const rows = [], counts = new Map();
  const put = (el, x, y) => {
    if (x < 4 || y < 4 || x > innerWidth - 4 || y > innerHeight - 4 || !sees(el, x, y)) return;
    const [kind, thing] = choose(el);
    const n = counts.get(thing) ?? 0;
    if (n > 1) return;
    const full = box(thing), inner = thing.tagName === "IMG" || thing.tagName === "VIDEO" || thing.tagName === "CANVAS" ? [full] : parts(thing);
    if (!inner.length) return;
    const tight = around(inner);
    if ([full, tight].some(b => b.x < 0 || b.y < 0 || b.x + b.width > innerWidth || b.y + b.height > innerHeight)) return;
    if (tight.width < 6 || tight.height < 6 || full.width < tight.width - 6 || full.height < tight.height - 6) return;
    if ([[0.1, 0.1], [0.9, 0.1], [0.1, 0.9], [0.9, 0.9], [0.5, 0.5]].filter(([a, b]) => sees(thing, tight.x + tight.width * a, tight.y + tight.height * b)).length < 4) return;
    counts.set(thing, n + 1);
    rows.push([kind, x, y, tight.x, tight.y, tight.width, tight.height, full.x, full.y, full.width, full.height, clean(thing.innerText ?? thing.alt ?? "").slice(0, 80)].join("\t"));
  };
  for (const el of leaves) {
    const boxes = parts(el);
    if (!boxes.length || parseFloat(style(el).fontSize) < 9) continue;
    const b = boxes[boxes.length >> 1];
    put(el, b.x + Math.min(b.width / 2, 40), b.y + b.height / 2);
  }
  for (const el of document.querySelectorAll("img,video,canvas")) {
    const b = box(el);
    if (el.parentElement.querySelectorAll("img").length > 3 && !clean(el.parentElement.innerText ?? "")) continue;
    if (is_shown(el) && b.width >= 80 && b.height >= 80) put(el, b.x + b.width / 2, b.y + b.height / 2);
  }
  for (const thing of counts.keys()) for (const { kind, box: b, text } of parts_of(thing)) {
    const x = b.x + b.width / 2, y = b.y + b.height / 2;
    if (b.x < 0 || b.y < 0 || b.x + b.width > innerWidth || b.y + b.height > innerHeight || !sees(thing, x, y)) continue;
    const place = [b.x, b.y, b.width, b.height];
    rows.push([kind, x, y, ...place, ...place, text.slice(0, 80)].join("\t"));
  }
  return rows.join("\n");
})()
