import CoreGraphics
import Foundation
import Synchronization
import Vision

typealias PageDone = @Sendable @convention(c) (UnsafeMutableRawPointer?, UnsafePointer<Int32>?, Int, UnsafePointer<UInt8>?, Int, Bool) -> Void

private struct Sheet {
  static let fields = 12
  static let text: Int32 = 0, cell: Int32 = 1, turned: Int32 = 2
  var marks: [Int32] = []
  var letters: [UInt8] = []
  let width: Double
  let height: Double

  mutating func add(kind: Int32, group: Int, text: String, box: CGRect, row: Int = 0, column: Int = 0, rows: Int = 1, columns: Int = 1) {
    let bytes = Array(text.utf8)
    guard !bytes.isEmpty || kind == Sheet.cell else { return }
    let x = (box.minX * width).rounded(.down), y = ((1 - box.maxY) * height).rounded(.down)
    let right = (box.maxX * width).rounded(.up), bottom = ((1 - box.minY) * height).rounded(.up)
    marks += [kind, Int32(group), Int32(x), Int32(y), Int32(right - x), Int32(bottom - y)]
    marks += [Int32(row), Int32(column), Int32(rows), Int32(columns), Int32(letters.count), Int32(letters.count + bytes.count)]
    letters += bytes
  }

  mutating func add(line: RecognizedTextObservation, group: Int) {
    let text = line.transcript
    let candidate = line.topCandidates(1).first
    let kind = line.topLeft.x > line.bottomRight.x ? Sheet.turned : Sheet.text
    var at = text.startIndex
    while at < text.endIndex {
      guard let from = text[at...].firstIndex(where: { !$0.isWhitespace }) else { return }
      let to = text[from...].firstIndex(where: { $0.isWhitespace }) ?? text.endIndex
      let box = candidate?.boundingBox(for: from..<to)?.boundingBox.cgRect ?? line.boundingBox.cgRect
      add(kind: kind, group: group, text: String(text[from..<to]), box: box)
      at = to
    }
  }
}

private struct Frame: Sendable {
  let image: CGImage
  let context: UInt
}

private let triesToSettle = 3, soundShare = 92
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

private func readText(_ frame: Frame) async -> Sheet {
  var sheet = Sheet(width: Double(frame.image.width), height: Double(frame.image.height))
  var request = RecognizeTextRequest()
  request.recognitionLevel = .accurate
  request.usesLanguageCorrection = false
  var lines = (try? await request.perform(on: frame.image)) ?? []
  if isDoubtful(lines) {
    request.automaticallyDetectsLanguage = true
    lines = (try? await request.perform(on: frame.image)) ?? lines
  }
  for (group, line) in lines.enumerated() { sheet.add(line: line, group: group) }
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

@_cdecl("nick_read_part")
func readPart(_ width: Int, _ height: Int, _ rgba: UnsafePointer<UInt8>, _ size: Int, _ marks: UnsafeMutablePointer<Int32>, _ marksRoom: Int, _ letters: UnsafeMutablePointer<UInt8>, _ lettersRoom: Int) -> Int {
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
  return sheet.marks.count
}

@_cdecl("nick_read_page")
func readPage(_ image: CGImage, _ context: UnsafeMutableRawPointer?, _ done: @escaping PageDone) {
  let frame = Frame(image: image, context: UInt(bitPattern: context))
  let task = Task.detached(priority: .userInitiated) {
    var sheet = await readText(frame)
    report(sheet, frame, done, isLast: false)
    await addTables(to: &sheet, frame)
    report(sheet, frame, done, isLast: true)
  }
  running.withLock { $0.append((task, .now)) }
}
