import AppKit
import WebKit

if CommandLine.arguments[1] == "tree" {
  let (rows, took) = tree(of: pid_t(CommandLine.arguments[2])!)
  print("\(took)\n\(rows)")
  exit(0)
}
let sites = try! String(contentsOfFile: CommandLine.arguments[1], encoding: .utf8).split(separator: "\n").map(String.init)
let truth = try! String(contentsOfFile: CommandLine.arguments[2], encoding: .utf8)
let out = CommandLine.arguments[3]
let size = NSRect(x: 0, y: 0, width: 1280, height: 800)
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let window = NSWindow(contentRect: NSRect(x: 40, y: 40, width: 1280, height: 800), styleMask: [.borderless], backing: .buffered, defer: false)
window.ignoresMouseEvents = true
window.orderBack(nil)

func tree(of pid: pid_t) -> (String, Double) {
  let keys = ["AXRole", "AXFrame", "AXChildren", "AXSubrole"] as CFArray
  let began = DispatchTime.now().uptimeNanoseconds
  var rows: [String] = [], origin = CGRect.zero
  func read(_ e: AXUIElement, _ depth: Int, _ clip: CGRect) {
    var v: CFArray?
    guard rows.count < 4000, depth < 80, AXUIElementCopyMultipleAttributeValues(e, keys, AXCopyMultipleAttributeOptions(), &v) == .success, let a = v as? [AnyObject] else { return }
    var f = CGRect.zero
    if CFGetTypeID(a[1]) == AXValueGetTypeID() { AXValueGetValue(a[1] as! AXValue, .cgRect, &f) }
    if depth == 0 { origin = f }
    let seen = depth == 0 ? f : f.intersection(clip)
    let isEmpty = seen.isNull || seen.width < 2 || seen.height < 2
    if !isEmpty { rows.append([String(depth), a[0] as? String ?? "?", a[3] as? String ?? "", "\(seen.minX - origin.minX)", "\(seen.minY - origin.minY)", "\(seen.width)", "\(seen.height)", ""].joined(separator: "\t")) }
    if isEmpty && f.width > 2 && f.height > 2 { return }
    for c in (a[2] as? [AXUIElement]) ?? [] { read(c, depth + 1, origin) }
  }
  var windows: AnyObject?
  AXUIElementCopyAttributeValue(AXUIElementCreateApplication(pid), "AXWindows" as CFString, &windows)
  if let w = (windows as? [AXUIElement])?.first { read(w, 0, .zero) }
  return (rows.joined(separator: "\n"), Double(DispatchTime.now().uptimeNanoseconds - began) / 1e6)
}

func ask() -> (String, Double) {
  let child = Process(), pipe = Pipe()
  child.executableURL = Bundle.main.executableURL
  child.arguments = ["tree", String(getpid())]
  child.standardOutput = pipe
  try! child.run()
  let said = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
  child.waitUntilExit()
  let cut = said.split(separator: "\n", maxSplits: 1)
  return cut.count == 2 ? (String(cut[1]), Double(cut[0]) ?? 0) : ("", 0)
}

@MainActor func answer(_ web: WKWebView, _ js: String) async -> String {
  await withCheckedContinuation { done in web.evaluateJavaScript(js) { v, _ in done.resume(returning: v as? String ?? "") } }
}

@MainActor func visit(_ site: String) async {
  let name = site.replacingOccurrences(of: "https://", with: "").replacingOccurrences(of: "www.", with: "").components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator: "-").prefix(60)
  let setup = WKWebViewConfiguration()
  setup.websiteDataStore = .nonPersistent()
  let web = WKWebView(frame: size, configuration: setup)
  window.contentView = web
  web.load(URLRequest(url: URL(string: site)!, timeoutInterval: 20))
  try? await Task.sleep(for: .seconds(7))
  _ = await answer(web, "document.head.append(Object.assign(document.createElement('style'),{textContent:'*,*::before,*::after{animation:none!important;transition:none!important}::-webkit-scrollbar{display:none!important}'}));''")
  try? await Task.sleep(for: .milliseconds(300))
  _ = await Task.detached { ask() }.value
  let before = await answer(web, truth)
  let (nodes, took) = await Task.detached { ask() }.value
  let config = WKSnapshotConfiguration()
  config.snapshotWidth = NSNumber(value: 2560 / Double(window.backingScaleFactor))
  let picture: NSImage? = await withCheckedContinuation { done in web.takeSnapshot(with: config) { i, _ in done.resume(returning: i) } }
  let after = Set((await answer(web, truth)).split(separator: "\n"))
  let kept = before.split(separator: "\n").filter { after.contains($0) }
  guard kept.count > 4, let picture, let cg = picture.cgImage(forProposedRect: nil, context: nil, hints: nil), let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) else { print(name, "skipped", kept.count); return }
  try! png.write(to: URL(fileURLWithPath: "\(out)/\(name).png"))
  try! kept.joined(separator: "\n").write(toFile: "\(out)/\(name).truth", atomically: true, encoding: .utf8)
  try! nodes.write(toFile: "\(out)/\(name).tree", atomically: true, encoding: .utf8)
  print(name, kept.count, "things", nodes.split(separator: "\n").count, "nodes", Int(took), "ms", cg.width, "x", cg.height)
  fflush(stdout)
}

Task { @MainActor in
  for site in sites { await visit(site) }
  exit(0)
}
app.run()
