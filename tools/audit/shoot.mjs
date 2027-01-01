import { spawn } from "node:child_process";
import { mkdtempSync, mkdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

const [list, out, first = "0", step = "1", kinds = ""] = process.argv.slice(2);
const CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome";
const WIDE = 1280, TALL = 800, SCALE = 2, CELLS_A_SCREEN = 24, PATIENCE = 25000;
mkdirSync(out, { recursive: true });
const sites = readFileSync(list, "utf8").trim().split("\n").filter((_, i) => i % +step === +first);
const profile = mkdtempSync(join(tmpdir(), "nick-audit-"));
const chrome = spawn(CHROME, ["--headless=new", "--remote-debugging-port=0", `--user-data-dir=${profile}`, "--hide-scrollbars", "--mute-audio", "--no-first-run", "about:blank"], { stdio: ["ignore", "ignore", "pipe"] });
const address = await new Promise(done => {
  let text = "";
  chrome.stderr.on("data", part => {
    text += part;
    const found = text.match(/ws:\/\/\S+/);
    if (found) done(found[0]);
  });
});
const socket = new WebSocket(address);
await new Promise(done => (socket.onopen = done));
const waiting = new Map();
let last = 0;
socket.onmessage = ({ data }) => {
  const message = JSON.parse(data);
  const held = waiting.get(message.id);
  if (!held) return;
  waiting.delete(message.id);
  message.error ? held.fail(new Error(message.error.message)) : held.done(message.result);
};
const sleep = ms => new Promise(done => setTimeout(done, ms));
const send = (method, params = {}, sessionId) => new Promise((done, fail) => {
  waiting.set(++last, { done, fail });
  socket.send(JSON.stringify({ id: last, method, params, sessionId }));
  setTimeout(() => fail(new Error(`${method} took too long`)), PATIENCE);
});

function truth(CELLS_A_SCREEN) {
  const rows = [];
  const clean = text => text.replace(/\s+/g, " ").trim();
  const sees = (el, x, y) => {
    const top = document.elementFromPoint(x, y);
    return top && (top === el || el.contains(top) || top.contains(el));
  };
  const is_shown = el => {
    if (!el.checkVisibility({ contentVisibilityAuto: true, opacityProperty: true, visibilityProperty: true })) return false;
    for (let at = el; at; at = at.parentElement) {
      const s = getComputedStyle(at);
      if (s.visibility !== "visible" || +s.opacity < 0.6 || s.display === "none") return false;
    }
    return true;
  };
  const inline = new Set(["inline", "inline-block", "contents"]);
  const blocks = [...document.body.querySelectorAll("*")].filter(el => {
    if (["SCRIPT", "STYLE", "NOSCRIPT", "SELECT", "OPTION", "TEXTAREA"].includes(el.tagName) || el.closest("svg") || el.textContent.trim().length < 2) return false;
    if (inline.has(getComputedStyle(el).display) || !is_shown(el)) return false;
    return [...el.querySelectorAll("*")].every(k => inline.has(getComputedStyle(k).display) && !["IMG", "SVG", "svg", "BUTTON", "INPUT", "SUP", "MATH", "math"].includes(k.tagName));
  });
  const put = (kind, words, text) => {
    const mid = words[words.length >> 1].box, x = mid.x + mid.width / 2, y = mid.y + mid.height / 2;
    const left = Math.min(...words.map(w => w.box.x)), right = Math.max(...words.map(w => w.box.right));
    const top = Math.min(...words.map(w => w.box.y)), bottom = Math.max(...words.map(w => w.box.bottom));
    rows.push([kind, x, y, left, top, right - left, bottom - top, text].join("\t"));
  };
  const joined = list => clean(list.reduce((s, w, i) => s + (i && list[i - 1].to === w.from ? "" : " ") + w.text, ""));
  const cells = new Map(), all_cells = [];
  const is_data = table => !!table && !/^(none|presentation)$/.test(table.getAttribute("role") ?? "") && !!table.querySelector(":scope > * > tr > th, :scope > caption");
  for (const el of blocks) {
    const words = [], walk = document.createTreeWalker(el, NodeFilter.SHOW_TEXT);
    let whole = "";
    for (let node; (node = walk.nextNode()); ) {
      for (const m of node.data.matchAll(/\S+/g)) {
        const range = document.createRange();
        range.setStart(node, m.index);
        range.setEnd(node, m.index + m[0].length);
        const [box, ...rest] = range.getClientRects();
        if (!box || box.width < 1) continue;
        words.push({ box, is_torn: rest.length > 0, text: m[0], from: whole.length + m.index, to: whole.length + m.index + m[0].length });
      }
      whole += node.data;
    }
    if (!words.length) continue;
    const inside = w => w.box.y >= 4 && w.box.bottom <= innerHeight - 4 && w.box.x >= 4 && w.box.right <= innerWidth - 4;
    const is_clear = w => inside(w) && [w.box.x + 2, w.box.x + w.box.width / 2, w.box.right - 2].every(x => sees(el, x, w.box.y + w.box.height / 2));
    const is_listing = !!el.closest("pre"), is_all = words.every(is_clear);
    const size = parseFloat(getComputedStyle(el).fontSize);
    if (size < 9 || !is_all && !is_listing) continue;
    const box = el.getBoundingClientRect();
    if (words.some(w => w.box.x < box.x - 2 || w.box.right > box.right + 2)) continue;
    const lines = [];
    for (const w of words) {
      const line = lines[lines.length - 1];
      if (line && Math.abs(line[0].box.y + line[0].box.height / 2 - w.box.y - w.box.height / 2) < size * 0.5) line.push(w);
      else lines.push([w]);
    }
    const is_mono = /mono|courier|menlo|consol/i.test(getComputedStyle(el).fontFamily);
    const tag = is_listing ? "code" : ["TD", "TH"].includes(el.tagName) ? "cell" : is_mono ? "mono" : lines.length > 1 ? "prose" : "single";
    if (tag === "cell") {
      const row = el.closest("tr"), table = el.closest("table");
      if (!is_data(table)) {
        put("loose-cell", words, joined(words));
        continue;
      }
      if (row.cells.length > 1) (cells.get(row) ?? cells.set(row, []).get(row)).push(words);
      all_cells.push(words);
      continue;
    }
    for (const line of lines.slice(0, 40)) {
      if (line.length < 2 || !line.every(is_clear) || line.some(w => w.is_torn) || words[words.indexOf(line[0]) - 1]?.is_torn) continue;
      put(`line-${tag}`, line, joined(line));
      put("word", [line[line.length >> 1]], line[line.length >> 1].text);
    }
    if (is_all) put(`whole-${tag}`, words, joined(words));
    if (tag !== "prose") continue;
    for (const s of new Intl.Segmenter(document.documentElement.lang || "en", { granularity: "sentence" }).segment(whole.replace(/\s/g, " "))) {
      const part = words.filter(w => w.from >= s.index && w.to <= s.index + s.segment.length);
      if (part.length > 1) put("sentence", part, joined(part));
    }
  }
  const every = Math.ceil(all_cells.length / CELLS_A_SCREEN);
  all_cells.forEach((words, i) => i % every || put("cell", words, joined(words)));
  for (const [row, found] of cells) {
    if (found.length === [...row.cells].filter(c => c.textContent.trim()).length && found.length > 1) put("row", found.flat(), found.map(joined).join(" "));
  }
  for (const el of document.images) {
    const b = el.getBoundingClientRect(), x = b.x + b.width / 2, y = b.y + b.height / 2;
    if (b.width < 80 || b.height < 80 || b.x < 0 || b.y < 0 || b.right > innerWidth || b.bottom > innerHeight || !is_shown(el) || document.elementFromPoint(x, y) !== el) continue;
    rows.push(["picture", x, y, b.x, b.y, b.width, b.height, clean(el.alt).slice(0, 60)].join("\t"));
  }
  return rows.join("\n");
}

const ROLES = { StaticText: "AXStaticText", image: "AXImage", img: "AXImage", heading: "AXHeading", list: "AXList", ListBox: "AXList", listbox: "AXList", menu: "AXMenu", table: "AXTable", grid: "AXTable", treegrid: "AXTable", tree: "AXOutline", row: "AXRow", treeitem: "AXRow", cell: "AXCell", gridcell: "AXCell", columnheader: "AXCell", rowheader: "AXCell", link: "AXLink", button: "AXButton", textbox: "AXTextField", searchbox: "AXTextField", combobox: "AXPopUpButton", menuitem: "AXMenuItem", radio: "AXRadioButton", checkbox: "AXCheckBox", tab: "AXRadioButton", RootWebArea: "AXWebArea", none: "", InlineTextBox: "", ListMarker: "AXListMarker", separator: "AXSplitter", Iframe: "AXScrollArea" };

const LOOK_FOR = { table: "table:has(> * > tr > th)", code: "pre" };
const SCREENS = ["0", "1", ...(kinds ? kinds.split(",") : [])];

function show(wanted) {
  const found = [...document.querySelectorAll(wanted)].find(el => { const b = el.getBoundingClientRect(); return b.width > 200 && b.height > 70 && el.checkVisibility(); });
  if (!found) return false;
  found.scrollIntoView({ block: found.getBoundingClientRect().height > innerHeight * 0.8 ? "start" : "center", behavior: "instant" });
  if (found.getBoundingClientRect().y < 120) scrollBy({ top: found.getBoundingClientRect().y - 120, behavior: "instant" });
  return true;
}

async function tree(sessionId) {
  const { nodes } = await send("Accessibility.getFullAXTree", {}, sessionId);
  const { documents } = await send("DOMSnapshot.captureSnapshot", { computedStyles: [] }, sessionId);
  const d = documents[0], box = new Map();
  d.layout.nodeIndex.forEach((n, i) => { const id = d.nodes.backendNodeId[n]; if (!box.has(id)) box.set(id, d.layout.bounds[i]); });
  const by = new Map(nodes.map(n => [n.nodeId, n])), rows = [];
  const walk = (n, depth) => {
    const role = n.role?.value ?? "", kind = n.ignored ? "" : (ROLES[role] ?? "AXGroup"), b = box.get(n.backendDOMNodeId);
    let next = depth;
    if (kind && b) {
      const x = Math.max(b[0] - d.scrollOffsetX, 0), y = Math.max(b[1] - d.scrollOffsetY, 0), r = Math.min(b[0] - d.scrollOffsetX + b[2], WIDE), e = Math.min(b[1] - d.scrollOffsetY + b[3], TALL);
      if (r - x >= 2 && e - y >= 2) { rows.push([depth, kind, role, x, y, r - x, e - y, ""].join("\t")); next++; }
    }
    for (const id of n.childIds ?? []) if (by.has(id)) walk(by.get(id), next);
  };
  walk(nodes[0], 4);
  return rows.join("\n");
}

async function shoot(url) {
  const name = url.replace(/^https:\/\/(www\.)?/, "").replace(/[^\p{L}\p{N}]+/gu, "-").replace(/-$/, "").slice(0, 60);
  const { targetId } = await send("Target.createTarget", { url: "about:blank" });
  const { sessionId } = await send("Target.attachToTarget", { targetId, flatten: true });
  try {
    await send("Emulation.setDeviceMetricsOverride", { width: WIDE, height: TALL, deviceScaleFactor: SCALE, mobile: false }, sessionId);
    const { userAgent } = await send("Browser.getVersion");
    await send("Emulation.setUserAgentOverride", { userAgent: userAgent.replace("Headless", "") }, sessionId);
    await send("Page.enable", {}, sessionId);
    await send("Accessibility.enable", {}, sessionId);
    await send("Page.navigate", { url }, sessionId);
    await sleep(6000);
    const run = async expression => {
      const { result, exceptionDetails } = await send("Runtime.evaluate", { expression, returnByValue: true }, sessionId);
      if (exceptionDetails) throw new Error(exceptionDetails.exception?.description?.split("\n").slice(0, 2).join(" ") ?? exceptionDetails.text);
      return result.value;
    };
    let kept = 0;
    for (const screen of SCREENS) {
      if (screen === "1") await run(`scrollBy({top:${TALL * 1.4},behavior:"instant"})`);
      if (LOOK_FOR[screen] && !await run(`(${show})(${JSON.stringify(LOOK_FOR[screen])})`)) continue;
      await sleep(1200);
      await run(`document.head.append(Object.assign(document.createElement("style"),{textContent:"*,*::before,*::after{animation:none!important;transition:none!important;caret-color:transparent!important}"}))`);
      await sleep(200);
      const before = await run(`(${truth})(${CELLS_A_SCREEN})`);
      const nodes = await tree(sessionId);
      const { data } = await send("Page.captureScreenshot", { format: "png" }, sessionId);
      const after = await run(`(${truth})(${CELLS_A_SCREEN})`);
      const same = new Set(after.split("\n"));
      const rows = before.split("\n").filter(row => row && same.has(row));
      if (rows.length < 5) continue;
      writeFileSync(join(out, `${name}-${screen}.png`), Buffer.from(data, "base64"));
      writeFileSync(join(out, `${name}-${screen}.truth`), rows.join("\n") + "\n");
      writeFileSync(join(out, `${name}-${screen}.tree`), nodes);
      kept++;
    }
    console.log(`${kept ? "ok  " : "NONE"} ${name} ${kept}`);
  } catch (error) {
    console.log(`FAIL ${name} ${error.message}`);
  } finally {
    await send("Target.closeTarget", { targetId }).catch(() => {});
  }
}

for (let i = 0; i < sites.length; i += 4) await Promise.all(sites.slice(i, i + 4).map(shoot));
chrome.kill();
await sleep(500);
rmSync(profile, { recursive: true, force: true, maxRetries: 9, retryDelay: 200 });
process.exit(0);
