globalThis.parts_of = thing => {
  if (thing.matches("pre,[data-thing='code block']")) return [];
  const ALONE = "button,input,select,textarea,[role=button],[data-thing=button]";
  const PICTURE = "img,svg,video,canvas,.face,.ic,.dot,.box,[data-thing=photo]";
  const clean = text => text.replace(/\s+/g, " ").trim();
  const style = el => getComputedStyle(el);
  const is_shown = el => el.checkVisibility({ opacityProperty: true, visibilityProperty: true });
  const around = boxes => {
    const x = Math.min(...boxes.map(b => b.left)), y = Math.min(...boxes.map(b => b.top));
    return { x, y, width: Math.max(...boxes.map(b => b.right)) - x, height: Math.max(...boxes.map(b => b.bottom)) - y };
  };
  const out = [], put = (kind, box, text) => { if (box.width > 5 && box.height > 5) out.push({ kind: `part ${kind}`, box, text }) };
  const look = el => { const s = style(el); return [s.color, s.fontWeight, s.fontSize, s.fontFamily].join() };
  const segments = [[]];
  const push = (node, boxes) => {
    const parent = node.parentElement, held = segments.at(-1);
    held.push({ text: node.data, look: look(parent), boxes });
  };
  const cut = () => { if (segments.at(-1).length) segments.push([]) };
  const walk = el => {
    if (!is_shown(el)) return;
    if (el !== thing && el.matches(ALONE)) { cut(); put("button", el.getBoundingClientRect(), clean(el.innerText ?? "")); return; }
    if (el !== thing && el.matches(PICTURE)) { cut(); put("picture", el.getBoundingClientRect(), clean(el.textContent)); return; }
    const is_block = !["inline", "contents"].includes(style(el).display) || style(el).float !== "none";
    if (el.tagName === "BR" || is_block) cut();
    for (const kid of el.childNodes) {
      if (kid.nodeType === 1) walk(kid);
      if (kid.nodeType !== 3 || !clean(kid.data)) continue;
      const range = document.createRange();
      range.selectNodeContents(kid);
      const boxes = [...range.getClientRects()].filter(b => b.width > 1 && b.height > 1);
      if (boxes.length) push(kid, boxes);
    }
    if (is_block) cut();
  };
  walk(thing);
  for (const segment of segments) {
    if (!segment.length) continue;
    const words = clean(segment.map(s => s.text).join(" ")).split(" ").length;
    const all = segment.flatMap(s => s.boxes), rows = new Set(all.map(b => Math.round((b.top + b.bottom) / 12)));
    const groups = [];
    for (const s of segment) {
      const last = groups.at(-1);
      if (last && (words > 8 && rows.size > 1 || last.look === s.look)) { last.text += " " + s.text; last.boxes.push(...s.boxes) }
      else groups.push({ ...s, boxes: [...s.boxes] });
    }
    for (const g of groups) put("text", around(g.boxes), clean(g.text));
  }
  return out.length > 1 ? out : [];
};
