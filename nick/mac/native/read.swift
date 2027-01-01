import CoreGraphics
import Foundation
import Synchronization
import Vision

typealias PageDone = @Sendable @convention(c) (UnsafeMutableRawPointer?, UnsafePointer<Int32>?, Int, UnsafePointer<UInt8>?, Int, Bool) -> Void

private struct Sheet {
  static let fields = 12
  static let text: Int32 = 0, cell: Int32 = 1, turned: Int32 = 2, tile: Int32 = 3, code: Int32 = 4
  var marks: [Int32] = []
  var letters: [UInt8] = []
  let width: Double
  let height: Double

  mutating func add(kind: Int32, group: Int, text: String, box: CGRect, row: Int = 0, column: Int = 0, rows: Int = 1, columns: Int = 1, within part: CGRect? = nil) {
    let bytes = Array(text.utf8)
    guard !bytes.isEmpty || kind == Sheet.cell else { return }
    let part = part ?? CGRect(x: 0, y: 0, width: width, height: height)
    let x = (part.minX + box.minX * part.width).rounded(.down), y = (part.minY + (1 - box.maxY) * part.height).rounded(.down)
    let right = (part.minX + box.maxX * part.width).rounded(.up), bottom = (part.minY + (1 - box.minY) * part.height).rounded(.up)
    marks += [kind, Int32(group), Int32(x), Int32(y), Int32(right - x), Int32(bottom - y)]
    marks += [Int32(row), Int32(column), Int32(rows), Int32(columns), Int32(letters.count), Int32(letters.count + bytes.count)]
    letters += bytes
  }

  mutating func add(tile: CGRect) {
    marks += [Sheet.tile, 0, Int32(tile.minX), Int32(tile.minY), Int32(tile.width), Int32(tile.height), 0, 0, 1, 1, Int32(letters.count), Int32(letters.count)]
  }

  mutating func add(line: RecognizedTextObservation, group: Int, within part: CGRect? = nil) {
    let text = line.transcript
    let candidate = line.topCandidates(1).first
    let kind = line.topLeft.x > line.bottomRight.x ? Sheet.turned : Sheet.text
    var at = text.startIndex
    while at < text.endIndex {
      guard let from = text[at...].firstIndex(where: { !$0.isWhitespace }) else { return }
      let to = text[from...].firstIndex(where: { $0.isWhitespace }) ?? text.endIndex
      let box = candidate?.boundingBox(for: from..<to)?.boundingBox.cgRect ?? line.boundingBox.cgRect
      add(kind: kind, group: group, text: String(text[from..<to]), box: box, within: part)
      at = to
    }
  }
}

private struct Frame: Sendable {
  let image: CGImage
  let context: UInt
}

private let triesToSettle = 3, soundShare = 98
private let compiledModels = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
  .appending(path: "\(Bundle.main.bundleIdentifier ?? ProcessInfo.processInfo.processName)/com.apple.e5rt.e5bundlecache")

private let worthFinishing = Duration.seconds(1)
private let running = Mutex<[(task: Task<Void, Never>, began: ContinuousClock.Instant)]>([])

@_cdecl("nick_stop_reading")
func stopReading() {
  running.withLock { tasks in
    for each in tasks where each.began.duration(to: .now) < worthFinishing { each.task.cancel() }
    tasks = []
  }
}

private func report(_ sheet: Sheet, _ frame: Frame, _ done: PageDone, isLast: Bool) {
  sheet.marks.withUnsafeBufferPointer { marks in
    sheet.letters.withUnsafeBufferPointer { letters in
      done(UnsafeMutableRawPointer(bitPattern: frame.context), marks.baseAddress, marks.count, letters.baseAddress, letters.count, isLast)
    }
  }
}

private func isDoubtful(_ lines: [RecognizedTextObservation]) -> Bool {
  let doubts = lines.count { ($0.topCandidates(1).first?.confidence ?? 0) < 0.4 }
  return doubts > 0 && doubts * 5 >= lines.count
}

private let widestTile = 2600, tallestTile = 1640, leastShared = 300

private func cuts(_ length: Int, most: Int) -> [Range<Int>] {
  guard length > most else { return [0..<length] }
  let count = (length - leastShared + most - leastShared - 1) / (most - leastShared)
  return (0..<count).map { ($0 * (length - most) / (count - 1))..<($0 * (length - most) / (count - 1) + most) }
}

private struct Seen: Sendable {
  let tile: CGRect
  let lines: [RecognizedTextObservation]
}

private func readTile(_ image: CGImage, _ tile: CGRect) async -> Seen {
  var request = RecognizeTextRequest()
  request.recognitionLevel = .accurate
  request.usesLanguageCorrection = false
  let lines = (try? await request.perform(on: image)) ?? []
  guard isDoubtful(lines) else { return Seen(tile: tile, lines: lines) }
  request.automaticallyDetectsLanguage = true
  let again = (try? await request.perform(on: image)) ?? lines
  return Seen(tile: tile, lines: again)
}

private func readText(_ frame: Frame) async -> Sheet {
  var sheet = Sheet(width: Double(frame.image.width), height: Double(frame.image.height))
  let tiles = cuts(frame.image.height, most: tallestTile).flatMap { y in
    cuts(frame.image.width, most: widestTile).map { x in CGRect(x: x.lowerBound, y: y.lowerBound, width: x.count, height: y.count) }
  }
  let seen = await withTaskGroup(of: Seen?.self) { group in
    for tile in tiles {
      group.addTask {
        guard let image = tiles.count == 1 ? frame.image : frame.image.cropping(to: tile) else { return nil }
        return await readTile(image, tile)
      }
    }
    return await group.reduce(into: [Seen]()) { if let seen = $1 { $0.append(seen) } }
  }.sorted { ($0.tile.minY, $0.tile.minX) < ($1.tile.minY, $1.tile.minX) }
  var group = 0
  for each in seen {
    if tiles.count > 1 { sheet.add(tile: each.tile) }
    for line in each.lines {
      sheet.add(line: line, group: group, within: each.tile)
      group += 1
    }
  }
  return sheet
}

private func addTables(to sheet: inout Sheet, _ frame: Frame) async {
  var request = RecognizeDocumentsRequest()
  request.textRecognitionOptions.useLanguageCorrection = false
  let documents = (try? await request.perform(on: frame.image)) ?? []
  for (number, table) in documents.flatMap({ $0.document.tables }).enumerated() {
    for cell in table.rows.flatMap({ $0 }) {
      sheet.add(kind: Sheet.cell, group: number, text: cell.content.text.transcript, box: cell.content.boundingRegion.boundingBox.cgRect, row: cell.rowRange.lowerBound, column: cell.columnRange.lowerBound, rows: cell.rowRange.count, columns: cell.columnRange.count)
    }
  }
}

private func addCodes(to sheet: inout Sheet, _ found: [BarcodeObservation]) {
  for (number, code) in found.enumerated() {
    guard let text = code.payloadString else { continue }
    sheet.add(kind: Sheet.code, group: number, text: text, box: code.boundingBox.cgRect)
  }
}

private final class Answer: Sendable {
  let sheet = Mutex<Sheet?>(nil)
}

private final class Verdict: Sendable {
  let isSound = Mutex(false)
}

@_cdecl("nick_settle_reader")
func settleReader(_ image: CGImage, _ words: Int) -> Bool {
  let verdict = Verdict(), finished = DispatchSemaphore(value: 0), frame = Frame(image: image, context: 0)
  Task.detached(priority: .userInitiated) {
    for attempt in 1...triesToSettle {
      let seen = await readText(frame).marks.count / Sheet.fields
      if seen * 100 >= words * soundShare {
        verdict.isSound.withLock { $0 = true }
        break
      }
      if seen == 0 || attempt == triesToSettle { break }
      try? FileManager.default.removeItem(at: compiledModels)
    }
    finished.signal()
  }
  finished.wait()
  return verdict.isSound.withLock { $0 }
}

@c @implementation
public func nick_read_part(_ wide: Int64, _ tall: Int64, _ rgba: UnsafePointer<UInt8>!, _ size: Int, _ marks: UnsafeMutablePointer<Int32>!, _ marksRoom: Int, _ letters: UnsafeMutablePointer<UInt8>!, _ lettersRoom: Int) -> UInt64 {
  let width = Int(wide), height = Int(tall)
  guard size >= width * height * 4, let space = CGColorSpace(name: CGColorSpace.sRGB), let data = CGDataProvider(data: Data(bytes: rgba, count: size) as CFData),
    let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: data, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
  else { return 0 }
  let answer = Answer(), finished = DispatchSemaphore(value: 0), frame = Frame(image: image, context: 0)
  Task.detached(priority: .userInitiated) {
    let sheet = await readText(frame)
    answer.sheet.withLock { $0 = sheet }
    finished.signal()
  }
  finished.wait()
  guard let sheet = answer.sheet.withLock({ $0 }), sheet.marks.count <= marksRoom, sheet.letters.count <= lettersRoom else { return 0 }
  for (i, mark) in sheet.marks.enumerated() { marks[i] = mark }
  for (i, letter) in sheet.letters.enumerated() { letters[i] = letter }
  return UInt64(sheet.marks.count)
}

@_cdecl("nick_read_page")
func readPage(_ image: CGImage, _ context: UnsafeMutableRawPointer?, _ done: @escaping PageDone) {
  let frame = Frame(image: image, context: UInt(bitPattern: context))
  let task = Task.detached(priority: .userInitiated) {
    async let codes = DetectBarcodesRequest().perform(on: image)
    var sheet = await readText(frame)
    report(sheet, frame, done, isLast: false)
    await addTables(to: &sheet, frame)
    addCodes(to: &sheet, (try? await codes) ?? [])
    report(sheet, frame, done, isLast: true)
  }
  running.withLock { $0.append((task, .now)) }
}
