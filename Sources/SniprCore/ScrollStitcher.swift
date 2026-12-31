import CoreGraphics

/// Stitches frames of a region captured while the user scrolls into one tall image.
///
/// Each frame is matched against the previous one, in either direction, and only rows not yet captured are
/// added. A match counts the rows that line up, so rows that don't (a bar, something changing) don't spoil
/// it. A frame's rows are added once the next frame confirms they scroll with the content, so a bar coming
/// into view (a header sliding back in, a section title that sticks, a banner) is never taken for content;
/// until then they show in the caps. Bars fixed at the top and bottom, of any height, are found by not
/// moving with the content, so translucent ones count too; each appears once. Rows are compared whole:
/// something fixed over part of the width (a side panel, a floating button) is captured with each row it's
/// on. A frame that overlaps nothing is `lost` until one overlaps what's captured.
///
/// Pure: no UI, no capture.
public struct ScrollStitcher {
    public enum Direction: Sendable { case up, down }

    public enum Result: Equatable, Sendable {
        /// The page grew by `rows` pixel rows (at the top or the bottom).
        case extended(rows: Int)
        /// Scrolled within the part already captured: nothing new.
        case moved
        /// Nothing to add: the same content, or no match worth trusting.
        case unchanged
        /// Scrolled too fast: no overlap with what's captured. `scrollBack` is the way back, when known.
        case lost(scrollBack: Direction?)
        /// The maximum height was reached; further frames are ignored.
        case full
    }

    /// Maximum result height in pixels (~128 MB at 1600 px wide).
    public static let maxHeight = 20_000

    public let width: Int
    public let frameHeight: Int
    public private(set) var isFull = false

    /// The last frame placed, and the page row at its top. Page rows are the first frame's rows.
    private var referenceFrame: CGImage
    private var reference: Signature
    private var position = 0
    private var lastDy: Int?
    /// Set by a frame that overlapped nothing: then frames are matched against everything captured.
    private var isLost = false

    /// Rows of the fixed bars. They only grow; see `updateBars`.
    private var header = 0, footer = 0
    private var lastEstimate: (header: Int, footer: Int)?

    /// The captured page rows `minY ..< maxY`, set once a frame confirms the first one's content.
    private var isStarted = false
    private var minY = 0, maxY = 0
    private var strips: [CGImage] = []
    /// Fingerprint of the captured rows, for finding the way back when lost.
    private var page = Rows()
    /// The frames at each end, with the page row at their top. Their rows above and below the captured part
    /// (the bars, and rows not confirmed yet) are the caps.
    private var topSource: (frame: CGImage, at: Int)?, bottomSource: (frame: CGImage, at: Int)?

    public init(first frame: CGImage) {
        width = frame.width
        frameHeight = frame.height
        referenceFrame = frame
        reference = Signature(frame)
        isFull = frameHeight >= Self.maxHeight
    }

    /// Height of the stitched result in pixels.
    public var height: Int { min(uncappedHeight, Self.maxHeight) }

    private var uncappedHeight: Int {
        guard isStarted else { return frameHeight }
        return topCapRows.count + (maxY - minY) + bottomCapRows.count
    }

    /// Where new rows come from: between the bars, clear of their soft edges.
    private var clean: Range<Int> {
        let margin = max(4, frameHeight / 100)
        return (header > 0 ? header + margin : 0)..<(footer > 0 ? frameHeight - footer - margin : frameHeight)
    }

    public mutating func add(_ frame: CGImage) -> Result {
        guard !isFull else { return .full }
        guard frame.width == width, frame.height == frameHeight else { return .unchanged }
        let sig = Signature(frame)
        if isLost, isStarted { return relocate(frame, sig) }

        // Until the bars are known, the whole frame. Rows that didn't change, like an opaque bar or blank
        // space, say nothing about a scroll and are left out; a single row that did is enough to look.
        let range = isStarted ? clean : 0..<frameHeight
        let detailed = range.filter { sig.rows.hasDetail($0) }
        let changed = detailed.filter { sig.rows.difference($0, reference.rows, $0) > Rows.matchingRow }
        if changed.isEmpty { return .unchanged }
        switch Self.match(sig.rows, changed, against: reference.rows, range, predicted: lastDy) {
        case .ambiguous:
            return .unchanged
        case .none:
            // Only a part changed, in place (an animation, a hover): not a scroll.
            if changed.count * 2 < detailed.count { return .unchanged }
            isLost = true
            return .lost(scrollBack: scrollBack)
        case .offset(let dy):
            isLost = false
            updateBars(sig, dy: dy, matched: range)
            return advance(to: frame, sig, dy: dy)
        }
    }

    /// When lost: matches the frame against everything captured.
    private mutating func relocate(_ frame: CGImage, _ sig: Signature) -> Result {
        let range = clean
        let rows = range.filter { sig.rows.hasDetail($0) }
        guard
            case .offset(let p) = Self.match(
                sig.rows, rows, against: page, minY..<maxY, base: minY, predicted: nil, step: 4)
        else { return .lost(scrollBack: scrollBack) }
        isLost = false
        lastDy = nil
        let before = height
        moveOn(to: frame, sig, at: p)
        return result(since: before)
    }

    /// Back the way the content last moved: up after scrolling down, down after scrolling up.
    private var scrollBack: Direction? { lastDy.map { $0 > 0 ? .up : .down } }

    /// Adds the last frame's rows that aren't captured yet and can be added (see `addable`), in order from
    /// the captured part's edge, then moves on to `frame`, `dy` rows on.
    private mutating func advance(to frame: CGImage, _ sig: Signature, dy: Int) -> Result {
        let before = height
        let range = clean
        if isStarted, dy > 0 ? maxY - position < range.lowerBound : minY - position > range.upperBound {
            // The rows next to the captured part went by (under a bar, or out of the frame) before they could be
            // added: back to them.
            isLost = true
            return .lost(scrollBack: dy > 0 ? .up : .down)
        }
        // Rows that can't be told are taken once they're clear of the edge where rows come in, where a bar
        // or a banner may be appearing; before the first rows, of both edges.
        let quarter = range.count / 4
        let settled =
            !isStarted
            ? range.lowerBound + quarter..<range.upperBound - quarter
            : dy > 0 ? range.lowerBound..<range.upperBound - quarter : range.lowerBound + quarter..<range.upperBound
        let addable = Self.addable(reference.rows, against: sig.rows, dy: dy, in: range, settled: settled)
        if isStarted { extend(addable, in: range) } else { start(addable, in: range) }
        lastDy = dy
        moveOn(to: frame, sig, at: position + dy)
        return result(since: before)
    }

    /// Which of `last`'s rows in `range` can be added, `next` being `dy` rows on: rows that moved with the
    /// content while something else took their place, always; rows that can't be told (blank, changing in the
    /// content, or under something fixed) when they're in `settled`.
    private static func addable(
        _ last: Rows, against next: Rows, dy: Int, in range: Range<Int>, settled: Range<Int>
    ) -> [Bool] {
        (0..<last.count).map { r in
            guard range.contains(r) else { return false }
            let now = r - dy
            let moved =
                (0..<last.count).contains(now) && next.difference(now, last, r) <= Rows.matchingRow
                && last.difference(r, next, r) > Rows.matchingRow
            return moved || settled.contains(r)
        }
    }

    /// Starts the page from the longest run of the last frame's addable rows; the rest of it are the caps.
    private mutating func start(_ addable: [Bool], in range: Range<Int>) {
        var rows = 0..<0, runStart: Int?
        for r in range.lowerBound...range.upperBound {
            if r < range.upperBound, addable[r] {
                runStart = runStart ?? r
            } else if let first = runStart {
                if r - first > rows.count { rows = first..<r }
                runStart = nil
            }
        }
        guard !rows.isEmpty else { return }
        isStarted = true
        minY = position + rows.lowerBound
        maxY = position + rows.upperBound
        strips = Self.copyRows(of: referenceFrame, from: rows.lowerBound, count: rows.count).map { [$0] } ?? []
        page = Rows(reference.rows, from: rows.lowerBound, count: rows.count)
        topSource = (referenceFrame, position)
        bottomSource = (referenceFrame, position)
    }

    /// Adds the last frame's addable rows next to the captured part, below and above, up to the first that
    /// isn't.
    private mutating func extend(_ addable: [Bool], in range: Range<Int>) {
        let below = maxY - position
        if range.contains(below) {
            var end = below
            while end < range.upperBound, addable[end] { end += 1 }
            let count = end - below
            if count > 0, let strip = Self.copyRows(of: referenceFrame, from: below, count: count) {
                strips.append(strip)
                page.append(reference.rows, from: below, count: count)
                maxY += count
            }
        }
        let above = minY - position
        if above > range.lowerBound, above <= range.upperBound {
            var start = above
            while start > range.lowerBound, addable[start - 1] { start -= 1 }
            let count = above - start
            if count > 0, let strip = Self.copyRows(of: referenceFrame, from: above - count, count: count) {
                strips.insert(strip, at: 0)
                page.prepend(reference.rows, from: above - count, count: count)
                minY -= count
            }
        }
    }

    /// Makes `frame`, at page row `p`, the last frame, and the source of a cap when it's at least as far down
    /// (or up) the page as that cap's source: it shows all the cap did.
    private mutating func moveOn(to frame: CGImage, _ sig: Signature, at p: Int) {
        position = p
        reference = sig
        referenceFrame = frame
        guard isStarted else { return }
        if let bottomSource, p >= bottomSource.at { self.bottomSource = (frame, p) }
        if let topSource, p <= topSource.at { self.topSource = (frame, p) }
    }

    private mutating func result(since before: Int) -> Result {
        if height >= Self.maxHeight {
            isFull = true
            return .full
        }
        return height > before ? .extended(rows: height - before) : .moved
    }

    /// The top source's rows above the captured part.
    private var topCapRows: Range<Int> {
        guard let topSource else { return 0..<0 }
        return 0..<min(max(minY - topSource.at, 0), frameHeight)
    }

    /// The bottom source's rows below the captured part.
    private var bottomCapRows: Range<Int> {
        guard let bottomSource else { return 0..<0 }
        return min(max(maxY - bottomSource.at, 0), frameHeight)..<frameHeight
    }

    /// Parts of the result, top to bottom.
    public var parts: [CGImage] {
        guard isStarted else {
            if frameHeight <= height { return [referenceFrame] }
            return [referenceFrame.cropping(to: CGRect(x: 0, y: 0, width: width, height: height))].compactMap { $0 }
        }
        // The last frame can extend a cap beyond the limit. Drop only its excess scrolling rows,
        // keeping the fixed bar and the rows contiguous with the page.
        let excess = uncappedHeight - height
        let growingUp = position == topSource?.at
        func cap(_ source: (frame: CGImage, at: Int)?, rows: Range<Int>, top: Bool) -> [CGImage] {
            guard let source, !rows.isEmpty else { return [] }
            var ranges = [rows]
            if excess > 0, top == growingUp {
                let bar = min(top ? header : footer, rows.count - excess)
                let cut = top ? rows.lowerBound + bar : rows.upperBound - bar - excess
                ranges = [rows.lowerBound..<cut, cut + excess..<rows.upperBound]
            }
            return ranges.filter { !$0.isEmpty }.compactMap {
                source.frame.cropping(to: CGRect(x: 0, y: $0.lowerBound, width: width, height: $0.count))
            }
        }
        return cap(topSource, rows: topCapRows, top: true) + strips + cap(bottomSource, rows: bottomCapRows, top: false)
    }

    public func makeImage() -> CGImage? { Self.compose(parts, width: width) }

    // MARK: - Fixed bars

    /// Grows the bars to what two frame pairs in a row agree on. They never shrink: a missed bar would repeat
    /// in the result.
    private mutating func updateBars(_ cur: Signature, dy: Int, matched: Range<Int>) {
        let estimate = Self.bars(cur.rows, reference.rows, dy: dy, content: matched)
        let agreed =
            lastEstimate.map { (header: min($0.header, estimate.header), footer: min($0.footer, estimate.footer)) }
            ?? estimate
        lastEstimate = estimate
        header = max(header, agreed.header)
        footer = max(footer, agreed.footer)
    }

    /// The bars two frames `dy` apart show: the rows at each edge that don't move with `content`, up to the
    /// first row that moved and changed, which is scrolling content.
    private static func bars(_ cur: Rows, _ ref: Rows, dy: Int, content: Range<Int>) -> (header: Int, footer: Int) {
        let height = cur.count, near = Rows.matchingRow

        /// 1 for a row that didn't move, 0 when it can't tell, nil for scrolling content.
        func vote(_ r: Int, towardTop: Bool) -> Int? {
            let shift = towardTop == (dy > 0) ? dy : -dy  // toward the middle
            let other = r + (towardTop ? abs(dy) : -abs(dy))
            guard content.contains(other) else { return 0 }
            let moved =
                shift == dy
                ? cur.difference(r, ref, other) <= near  // cur row r was ref row r + dy
                : ref.difference(r, cur, other) <= near  // ref row r is now cur row r - dy
            if !moved { return 1 }
            return cur.difference(r, ref, r) > near ? nil : 0
        }

        /// The edge rows up to the last that didn't move, before scrolling content.
        func bar(_ rows: some Sequence<Int>, towardTop: Bool) -> Int {
            var size = 0
            for (n, r) in rows.enumerated() {
                guard let v = vote(r, towardTop: towardTop) else { break }
                if v > 0 { size = n + 1 }
            }
            return size
        }

        let header = bar(0..<height, towardTop: true)
        return (header, bar((header..<height).reversed(), towardTop: false))
    }

    // MARK: - Matching

    private enum Match {
        case offset(Int)
        case ambiguous
        case none
    }

    /// The offset at which most of `cur`'s rows `rows` show what `ref`'s rows (row i being `base + i`, within
    /// `refRows`) showed. Rows count one by one: those that don't line up, like a bar or something changing,
    /// don't spoil it. `step` thins the coarse pass.
    private static func match(
        _ cur: Rows, _ rows: [Int], against ref: Rows, _ refRows: Range<Int>, base: Int = 0,
        predicted: Int?, step: Int = 1
    ) -> Match {
        guard let first = rows.first, let last = rows.last else { return .none }
        let minInliers = max(16, rows.count / 8)
        let lowest = refRows.lowerBound - last, highest = refRows.upperBound - 1 - first
        guard lowest <= highest else { return .none }

        // Coarse: rows whose sums match, at least as many as truly do; keep the most promising offsets.
        var coarse: [(offset: Int, count: Int)] = []
        let near = Int32(Rows.matchingRow)
        cur.sums.withUnsafeBufferPointer { c in
            ref.sums.withUnsafeBufferPointer { s in
                for o in lowest...highest {
                    var count = 0
                    for i in stride(from: 0, to: rows.count, by: step) {
                        let r = rows[i], t = r + o
                        if refRows.contains(t), abs(c[r] - s[t - base]) <= near { count += 1 }
                    }
                    if count * step >= minInliers { coarse.append((o, count)) }
                }
            }
        }

        // Fine: every sample, counting the rows that line up; at least a quarter of those that overlap must.
        let scored = coarse.sorted { $0.count > $1.count }.prefix(16).compactMap {
            c -> (offset: Int, inliers: Int)? in
            var inliers = 0, overlap = 0
            for r in rows where refRows.contains(r + c.offset) {
                overlap += 1
                if cur.difference(r, ref, r + c.offset - base) <= Rows.matchingRow { inliers += 1 }
            }
            return inliers >= minInliers && inliers * 4 >= overlap ? (c.offset, inliers) : nil
        }.sorted { $0.inliers > $1.inliers }
        guard let best = scored.first else { return .none }

        // Ambiguous (repetitive content): the scrolling momentum decides, or no match.
        let rivals = scored.dropFirst().filter {
            abs($0.offset - best.offset) > 4 && $0.inliers * 5 >= best.inliers * 4
        }
        guard !rivals.isEmpty else { return .offset(best.offset) }
        guard let predicted else { return .ambiguous }
        let pick = ([best] + rivals).min { abs($0.offset - predicted) < abs($1.offset - predicted) }!
        return abs(pick.offset - predicted) <= max(8, abs(predicted) / 2) ? .offset(pick.offset) : .ambiguous
    }

    // MARK: - Images

    private static func copyRows(of image: CGImage, from top: Int, count: Int) -> CGImage? {
        guard count > 0, top >= 0, top + count <= image.height,
            let crop = image.cropping(to: CGRect(x: 0, y: top, width: image.width, height: count)),
            let space = image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB),
            let ctx = CGContext(
                data: nil, width: image.width, height: count, bitsPerComponent: 8, bytesPerRow: 0,
                space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                    | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        // Copy (rather than keep the crop) so the full frame can be released.
        ctx.draw(crop, in: CGRect(x: 0, y: 0, width: image.width, height: count))
        return ctx.makeImage()
    }

    /// Draws preview parts top to bottom without retaining the frame matching state.
    package static func compose(_ parts: [CGImage], width: Int) -> CGImage? {
        let total = parts.reduce(0) { $0 + $1.height }
        guard total > 0, let space = parts.first?.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB),
            let ctx = CGContext(
                data: nil, width: width, height: total, bitsPerComponent: 8, bytesPerRow: 0,
                space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                    | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        var y = total
        for part in parts {
            y -= part.height
            ctx.draw(part, in: CGRect(x: 0, y: y, width: width, height: part.height))
        }
        return ctx.makeImage()
    }
}

/// A frame's fingerprint: its rows, each averaged down to a few luminance samples.
private struct Signature {
    let rows: Rows

    /// The right edge is skipped because macOS overlay scroll bars appear there while scrolling.
    init(_ image: CGImage) {
        let w = image.width, h = image.height, k = Rows.columns
        let scrollBar = min(w / 8, max(24, w / 30))
        var data = [UInt8](repeating: 0, count: k * h)
        if let crop = image.cropping(to: CGRect(x: 0, y: 0, width: max(1, w - scrollBar), height: h)) {
            data.withUnsafeMutableBytes { buf in
                if let ctx = CGContext(
                    data: buf.baseAddress, width: k, height: h, bitsPerComponent: 8, bytesPerRow: k,
                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
                {
                    ctx.interpolationQuality = .medium
                    ctx.draw(crop, in: CGRect(x: 0, y: 0, width: k, height: h))
                }
            }
        }
        rows = Rows(samples: data)
    }
}

/// Rows of luminance samples, top first, with each row's sum for quick coarse comparisons.
private struct Rows {
    static let columns = 64
    /// Largest summed difference between two rows that still counts as the same row.
    static let matchingRow = columns

    private(set) var samples: [UInt8] = []
    private(set) var sums: [Int32] = []

    var count: Int { sums.count }

    init() {}

    init(samples: [UInt8]) {
        self.samples = samples
        sums = Self.sums(of: samples[...])
    }

    init(_ other: Rows, from row: Int, count: Int) {
        let k = Self.columns
        samples = Array(other.samples[row * k..<(row + count) * k])
        sums = Array(other.sums[row..<row + count])
    }

    mutating func append(_ other: Rows, from row: Int, count: Int) {
        let k = Self.columns
        samples += other.samples[row * k..<(row + count) * k]
        sums += other.sums[row..<row + count]
    }

    mutating func prepend(_ other: Rows, from row: Int, count: Int) {
        let k = Self.columns
        samples.insert(contentsOf: other.samples[row * k..<(row + count) * k], at: 0)
        sums.insert(contentsOf: other.sums[row..<row + count], at: 0)
    }

    private static func sums(of samples: ArraySlice<UInt8>) -> [Int32] {
        let k = columns, start = samples.startIndex
        return (0..<samples.count / k).map { r in
            samples[start + r * k..<start + (r + 1) * k].reduce(Int32(0)) { $0 + Int32($1) }
        }
    }

    /// True when row `r` isn't one flat shade, so it can tell positions apart.
    func hasDetail(_ r: Int) -> Bool {
        let row = samples[r * Self.columns..<(r + 1) * Self.columns]
        return row.max()! - row.min()! > 8
    }

    /// Summed difference between row `r` and `other`'s row `o`.
    func difference(_ r: Int, _ other: Rows, _ o: Int) -> Int {
        let k = Self.columns
        var sum = 0
        for i in 0..<k { sum += abs(Int(samples[r * k + i]) - Int(other.samples[o * k + i])) }
        return sum
    }

}
