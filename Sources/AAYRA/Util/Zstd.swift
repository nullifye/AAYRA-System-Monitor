import Foundation

/// A small, dependency-free Zstandard decoder (RFC 8878), for agents that keep their session logs as `.zstd`.
/// macOS ships no zstd decoder: the system libarchive only shells out to a `zstd` binary that isn't installed.
///
/// Decodes standard frames without a dictionary and skips skippable frames. Checksums are not verified.
/// Every index is checked, so malformed input throws instead of trapping. A stream that simply stops, as a
/// log being appended to can, yields everything up to the last complete block.
enum Zstd {
    enum Failure: Error, Equatable {
        case corrupt, unsupported, tooLarge
    }

    /// The decompressed bytes of every frame in `data`, at most `limit` of them.
    static func decompress(_ data: Data, limit: Int = 128 << 20) throws -> Data {
        var decoder = Decoder(source: [UInt8](data), limit: limit)
        try decoder.run()
        return Data(decoder.output)
    }

    /// Thrown inside the decoder when the input ends early; `run` turns it into a clean stop.
    fileprivate struct Truncated: Error {}

    fileprivate static func highBit(_ value: Int) -> Int { Int.bitWidth - 1 - value.leadingZeroBitCount }
}

// MARK: - Tables

extension Zstd {
    /// A finite-state-entropy decoding table: for each state, its symbol and how to reach the next state.
    fileprivate struct FSETable {
        let log: Int
        var symbol: [Int]
        var bits: [Int]
        var base: [Int]

        init(rle symbol: Int) {
            log = 0
            self.symbol = [symbol]
            bits = [0]
            base = [0]
        }

        /// Builds the table from normalised counts, where -1 marks a "less than one" probability.
        init(counts: [Int], log: Int) throws {
            let size = 1 << log
            var symbols = [Int](repeating: 0, count: size)
            var next = [Int](repeating: 0, count: counts.count)
            var high = size
            for (symbol, count) in counts.enumerated() where count == -1 {
                high -= 1
                guard high >= 0 else { throw Failure.corrupt }
                symbols[high] = symbol
                next[symbol] = 1
            }
            let step = (size >> 1) + (size >> 3) + 3
            var position = 0
            for (symbol, count) in counts.enumerated() where count > 0 {
                next[symbol] = count
                for _ in 0..<count {
                    symbols[position] = symbol
                    repeat { position = (position + step) & (size - 1) } while position >= high
                }
            }
            guard position == 0 else { throw Failure.corrupt }
            self.log = log
            symbol = symbols
            bits = [Int](repeating: 0, count: size)
            base = [Int](repeating: 0, count: size)
            for state in 0..<size {
                let descriptor = next[symbols[state]]
                next[symbols[state]] += 1
                let count = log - Zstd.highBit(descriptor)
                bits[state] = count
                base[state] = (descriptor << count) - size
            }
        }

        func update(_ state: Int, _ stream: inout BackwardBits) -> Int { base[state] + stream.read(bits[state]) }
    }

    fileprivate struct HuffmanTable {
        let maxBits: Int
        let symbol: [UInt8]
        let bits: [Int]
    }

    /// One of the three sequence codes, with its limits and default distribution.
    fileprivate struct SequenceCode {
        let maxLog: Int
        let maxSymbol: Int
        let predefined: FSETable

        static let literalLength = Self(
            maxLog: 9, maxSymbol: 35,
            predefined: try! FSETable(
                counts: [
                    4, 3, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 1, 1, 1, 2, 2, 2, 2, 2, 2, 2, 2, 2, 3, 2, 1, 1, 1, 1, 1,
                    -1, -1, -1, -1,
                ], log: 6))
        static let matchLength = Self(
            maxLog: 9, maxSymbol: 52,
            predefined: try! FSETable(
                counts: [
                    1, 4, 3, 2, 2, 2, 2, 2, 2, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1,
                    1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, -1, -1, -1, -1, -1, -1, -1,
                ], log: 6))
        static let offset = Self(
            maxLog: 8, maxSymbol: 31,
            predefined: try! FSETable(
                counts: [1, 1, 1, 1, 1, 1, 2, 2, 2, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, -1, -1, -1, -1, -1],
                log: 5))
    }

    fileprivate static let literalLengthBase: [Int] =
        Array(0..<16) + [
            16, 18, 20, 22, 24, 28, 32, 40, 48, 64, 128, 256, 512, 1_024, 2_048, 4_096, 8_192, 16_384, 32_768, 65_536,
        ]
    fileprivate static let literalLengthBits: [Int] =
        [Int](repeating: 0, count: 16) + [1, 1, 1, 1, 2, 2, 3, 3, 4, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16]
    fileprivate static let matchLengthBase: [Int] =
        Array(3..<35) + [
            35, 37, 39, 41, 43, 47, 51, 59, 67, 83, 99, 131, 259, 515, 1_027, 2_051, 4_099, 8_195, 16_387, 32_771, 65_539,
        ]
    fileprivate static let matchLengthBits: [Int] =
        [Int](repeating: 0, count: 32) + [1, 1, 1, 1, 2, 2, 3, 3, 4, 4, 5, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16]
}

// MARK: - Bit streams

extension Zstd {
    /// Reads a little-endian bitstream backwards from its end marker, as entropy-coded streams are read.
    /// Reading past the start yields zero bits and leaves `position` negative, which some decoders test for.
    fileprivate struct BackwardBits {
        private let source: [UInt8]
        private let start: Int
        private(set) var position: Int

        init(_ source: [UInt8], _ range: Range<Int>) throws {
            guard !range.isEmpty, range.upperBound <= source.count, source[range.upperBound - 1] != 0 else {
                throw Failure.corrupt
            }
            self.source = source
            start = range.lowerBound
            position = (range.count - 1) * 8 + Zstd.highBit(Int(source[range.upperBound - 1]))
        }

        func peek(_ count: Int) -> Int { bits(at: position - count, count) }

        mutating func consume(_ count: Int) { position -= count }

        mutating func read(_ count: Int) -> Int {
            guard count > 0 else { return 0 }
            let value = peek(count)
            position -= count
            return value
        }

        /// `count` (at most 32) bits starting at bit `offset`; bits before the stream's start read as zero.
        private func bits(at offset: Int, _ count: Int) -> Int {
            guard count > 0 else { return 0 }
            if offset < 0 {
                let available = count + offset
                return available > 0 ? bits(at: 0, available) << -offset : 0
            }
            let first = offset >> 3
            let last = (offset + count - 1) >> 3
            var value: UInt64 = 0
            var index = last
            while index >= first {
                value = value << 8 | UInt64(source[start + index])
                index -= 1
            }
            return Int((value >> UInt64(offset & 7)) & ((1 << UInt64(count)) - 1))
        }
    }

    /// Reads a little-endian bitstream forwards, as FSE table descriptions are stored.
    fileprivate struct ForwardBits {
        private let source: [UInt8]
        private let range: Range<Int>
        private(set) var position = 0

        init(_ source: [UInt8], _ range: Range<Int>) {
            self.source = source
            self.range = range
        }

        /// Bits past the end read as zero; `consume` rejects actually using them.
        func peek(_ count: Int) -> Int {
            var value = 0
            for bit in 0..<count {
                let index = range.lowerBound + (position + bit) >> 3
                guard index < range.upperBound else { break }
                value |= Int((source[index] >> UInt8((position + bit) & 7)) & 1) << bit
            }
            return value
        }

        mutating func consume(_ count: Int) throws {
            position += count
            guard position <= range.count * 8 else { throw Failure.corrupt }
        }

        mutating func read(_ count: Int) throws -> Int {
            let value = peek(count)
            try consume(count)
            return value
        }

        var bytesUsed: Int { (position + 7) / 8 }
    }
}

// MARK: - Decoder

extension Zstd {
    fileprivate struct Frame {
        let start: Int
        var huffman: HuffmanTable?
        var literalLength: FSETable?
        var offset: FSETable?
        var matchLength: FSETable?
        var repeats = [1, 4, 8]
    }

    fileprivate struct Decoder {
        let source: [UInt8]
        let limit: Int
        var output: [UInt8] = []

        init(source: [UInt8], limit: Int) {
            self.source = source
            self.limit = limit
        }

        mutating func run() throws {
            var position = 0
            while position < source.count {
                do {
                    try frame(&position)
                } catch is Truncated {
                    return
                }
            }
        }

        private func byte(_ index: Int) throws -> Int {
            guard index < source.count else { throw Truncated() }
            return Int(source[index])
        }

        private func little(_ index: Int, _ count: Int) throws -> Int {
            guard index + count <= source.count else { throw Truncated() }
            var value = 0
            for offset in 0..<count { value |= Int(source[index + offset]) << (8 * offset) }
            return value
        }

        private func reserve(_ count: Int) throws {
            guard count >= 0, output.count + count <= limit else { throw Failure.tooLarge }
        }

        private mutating func frame(_ position: inout Int) throws {
            let magic = try little(position, 4)
            if magic & 0xFFFF_FFF0 == 0x184D_2A50 {
                let size = try little(position + 4, 4)
                guard position + 8 + size <= source.count else { throw Truncated() }
                position += 8 + size
                return
            }
            guard magic == 0xFD2F_B528 else { throw Failure.corrupt }
            let descriptor = try byte(position + 4)
            position += 5
            guard descriptor & 0x08 == 0 else { throw Failure.corrupt }
            let singleSegment = descriptor & 0x20 != 0
            if !singleSegment { position += 1 }  // Window size: matches are bounded by the frame's own output instead.
            let dictionarySize = [0, 1, 2, 4][descriptor & 3]
            guard try little(position, dictionarySize) == 0 else { throw Failure.unsupported }
            position += dictionarySize
            position += [singleSegment ? 1 : 0, 2, 4, 8][descriptor >> 6]
            guard position <= source.count else { throw Truncated() }

            var state = Frame(start: output.count)
            while true {
                let header = try little(position, 3)
                position += 3
                let size = header >> 3
                switch (header >> 1) & 3 {
                case 0:
                    guard position + size <= source.count else { throw Truncated() }
                    try reserve(size)
                    output.append(contentsOf: source[position..<position + size])
                    position += size
                case 1:
                    let value = try byte(position)
                    try reserve(size)
                    output.append(contentsOf: repeatElement(UInt8(value), count: size))
                    position += 1
                case 2:
                    guard size <= 1 << 17 else { throw Failure.corrupt }
                    guard position + size <= source.count else { throw Truncated() }
                    try compressedBlock(position..<position + size, &state)
                    position += size
                default:
                    throw Failure.corrupt
                }
                if header & 1 != 0 { break }
            }
            if descriptor & 0x04 != 0 {
                guard position + 4 <= source.count else { throw Truncated() }
                position += 4
            }
        }

        // MARK: Blocks

        private mutating func compressedBlock(_ block: Range<Int>, _ frame: inout Frame) throws {
            var position = block.lowerBound
            let end = block.upperBound
            let literals = try literalsSection(&position, end: end, &frame)

            guard position < end else { throw Failure.corrupt }
            var count = Int(source[position])
            position += 1
            if count >= 255 {
                guard position + 2 <= end else { throw Failure.corrupt }
                count = Int(source[position]) + Int(source[position + 1]) << 8 + 0x7F00
                position += 2
            } else if count >= 128 {
                guard position < end else { throw Failure.corrupt }
                count = (count - 128) << 8 + Int(source[position])
                position += 1
            }
            guard count > 0 else {
                try reserve(literals.count)
                output.append(contentsOf: literals)
                return
            }
            guard position < end else { throw Failure.corrupt }
            let modes = Int(source[position])
            position += 1
            guard modes & 3 == 0 else { throw Failure.corrupt }
            frame.literalLength = try table(modes >> 6, .literalLength, frame.literalLength, &position, end: end)
            frame.offset = try table((modes >> 4) & 3, .offset, frame.offset, &position, end: end)
            frame.matchLength = try table((modes >> 2) & 3, .matchLength, frame.matchLength, &position, end: end)
            guard let literalTable = frame.literalLength, let offsetTable = frame.offset,
                let matchTable = frame.matchLength
            else { throw Failure.corrupt }
            try sequences(
                count, literals: literals, tables: (literalTable, offsetTable, matchTable), position..<end, &frame)
        }

        private func literalsSection(_ position: inout Int, end: Int, _ frame: inout Frame) throws -> [UInt8] {
            guard position < end else { throw Failure.corrupt }
            let first = Int(source[position])
            let format = (first >> 2) & 3
            func header(_ count: Int) throws -> Int {
                guard position + count <= end else { throw Failure.corrupt }
                var value = 0
                for index in 0..<count { value |= Int(source[position + index]) << (8 * index) }
                position += count
                return value
            }
            switch first & 3 {
            case 0, 1:
                let size: Int
                switch format {
                case 1: size = try header(2) >> 4
                case 3: size = try header(3) >> 4
                default: size = try header(1) >> 3
                }
                if first & 3 == 0 {
                    guard position + size <= end else { throw Failure.corrupt }
                    defer { position += size }
                    return Array(source[position..<position + size])
                }
                guard position < end else { throw Failure.corrupt }
                defer { position += 1 }
                return [UInt8](repeating: source[position], count: size)
            default:
                let (length, width) = [(3, 10), (3, 10), (4, 14), (5, 18)][format]
                let value = try header(length)
                let mask = (1 << width) - 1
                let regenerated = (value >> 4) & mask
                let compressed = (value >> (4 + width)) & mask
                guard position + compressed <= end else { throw Failure.corrupt }
                var cursor = position
                let streamEnd = position + compressed
                if first & 3 == 2 { frame.huffman = try huffmanTable(&cursor, end: streamEnd) }
                guard let table = frame.huffman else { throw Failure.corrupt }
                position = streamEnd
                return try huffmanLiterals(table, cursor..<streamEnd, count: regenerated, streams: format == 0 ? 1 : 4)
            }
        }

        private func table(
            _ mode: Int, _ code: SequenceCode, _ previous: FSETable?, _ position: inout Int, end: Int
        ) throws -> FSETable {
            switch mode {
            case 0: return code.predefined
            case 1:
                guard position < end, Int(source[position]) <= code.maxSymbol else { throw Failure.corrupt }
                defer { position += 1 }
                return FSETable(rle: Int(source[position]))
            case 2: return try fseTable(&position, end: end, maxLog: code.maxLog, maxSymbol: code.maxSymbol)
            default:
                guard let previous else { throw Failure.corrupt }
                return previous
            }
        }

        // MARK: Entropy tables

        private func fseTable(_ position: inout Int, end: Int, maxLog: Int, maxSymbol: Int) throws -> FSETable {
            var stream = ForwardBits(source, position..<end)
            let log = try stream.read(4) + 5
            guard log <= maxLog else { throw Failure.corrupt }
            var remaining = 1 << log
            var counts: [Int] = []
            while remaining > 0 {
                guard counts.count <= maxSymbol else { throw Failure.corrupt }
                let width = Zstd.highBit(remaining + 1) + 1
                var value = stream.peek(width)
                let lowerMask = (1 << (width - 1)) - 1
                let threshold = (1 << width) - 1 - (remaining + 1)
                if value & lowerMask < threshold {
                    try stream.consume(width - 1)
                    value &= lowerMask
                } else {
                    try stream.consume(width)
                    if value > lowerMask { value -= threshold }
                }
                let probability = value - 1
                remaining -= abs(probability)
                counts.append(probability)
                guard probability == 0 else { continue }
                var zeros = try stream.read(2)
                while true {
                    for _ in 0..<zeros {
                        guard counts.count <= maxSymbol else { throw Failure.corrupt }
                        counts.append(0)
                    }
                    guard zeros == 3 else { break }
                    zeros = try stream.read(2)
                }
            }
            guard remaining == 0 else { throw Failure.corrupt }
            position += stream.bytesUsed
            return try FSETable(counts: counts, log: log)
        }

        private func huffmanTable(_ position: inout Int, end: Int) throws -> HuffmanTable {
            guard position < end else { throw Failure.corrupt }
            let header = Int(source[position])
            position += 1
            var weights: [Int] = []
            if header >= 128 {
                let count = header - 127
                guard position + (count + 1) / 2 <= end else { throw Failure.corrupt }
                for index in 0..<count {
                    let value = source[position + index / 2]
                    weights.append(index % 2 == 0 ? Int(value >> 4) : Int(value & 15))
                }
                position += (count + 1) / 2
            } else {
                guard position + header <= end else { throw Failure.corrupt }
                let weightsEnd = position + header
                var cursor = position
                let table = try fseTable(&cursor, end: weightsEnd, maxLog: 6, maxSymbol: 255)
                var stream = try BackwardBits(source, cursor..<weightsEnd)
                var first = stream.read(table.log)
                var second = stream.read(table.log)
                while true {
                    guard weights.count < 254 else { throw Failure.corrupt }
                    weights.append(table.symbol[first])
                    first = table.update(first, &stream)
                    if stream.position < 0 {
                        weights.append(table.symbol[second])
                        break
                    }
                    weights.append(table.symbol[second])
                    second = table.update(second, &stream)
                    if stream.position < 0 {
                        weights.append(table.symbol[first])
                        break
                    }
                }
                position = weightsEnd
            }
            var total = 0
            for weight in weights {
                guard weight <= 11 else { throw Failure.corrupt }
                if weight > 0 { total += 1 << (weight - 1) }
            }
            guard total > 0 else { throw Failure.corrupt }
            let maxBits = Zstd.highBit(total) + 1
            let leftover = (1 << maxBits) - total
            guard maxBits <= 11, leftover > 0, leftover & (leftover - 1) == 0 else { throw Failure.corrupt }
            weights.append(Zstd.highBit(leftover) + 1)
            guard weights.count <= 256 else { throw Failure.corrupt }

            // Longer codes (weight 1) take the lowest table slots; each symbol fills 2^(weight-1) slots.
            var rankStart = [Int](repeating: 0, count: maxBits + 2)
            var slot = 0
            for weight in 1...maxBits {
                rankStart[weight] = slot
                slot += weights.filter { $0 == weight }.count << (weight - 1)
            }
            guard slot == 1 << maxBits else { throw Failure.corrupt }
            var symbols = [UInt8](repeating: 0, count: slot)
            var bits = [Int](repeating: 0, count: slot)
            for (symbol, weight) in weights.enumerated() where weight > 0 {
                let length = 1 << (weight - 1)
                let first = rankStart[weight]
                for index in first..<first + length {
                    symbols[index] = UInt8(symbol)
                    bits[index] = maxBits + 1 - weight
                }
                rankStart[weight] += length
            }
            return HuffmanTable(maxBits: maxBits, symbol: symbols, bits: bits)
        }

        private func huffmanLiterals(
            _ table: HuffmanTable, _ range: Range<Int>, count: Int, streams: Int
        ) throws -> [UInt8] {
            var literals: [UInt8] = []
            literals.reserveCapacity(count)
            func decode(_ stream: Range<Int>, _ symbols: Int) throws {
                var bits = try BackwardBits(source, stream)
                for _ in 0..<symbols {
                    let index = bits.peek(table.maxBits)
                    literals.append(table.symbol[index])
                    bits.consume(table.bits[index])
                }
                guard bits.position == 0 else { throw Failure.corrupt }
            }
            guard streams == 4 else {
                try decode(range, count)
                return literals
            }
            guard range.count >= 6 else { throw Failure.corrupt }
            let base = range.lowerBound
            let sizes = (0..<3).map { Int(source[base + 2 * $0]) | Int(source[base + 2 * $0 + 1]) << 8 }
            let last = range.count - 6 - sizes.reduce(0, +)
            let each = (count + 3) / 4
            guard last > 0, count >= 3 * each else { throw Failure.corrupt }
            var start = base + 6
            for (index, size) in (sizes + [last]).enumerated() {
                try decode(start..<start + size, index < 3 ? each : count - 3 * each)
                start += size
            }
            return literals
        }

        // MARK: Sequences

        private mutating func sequences(
            _ count: Int, literals: [UInt8], tables: (FSETable, FSETable, FSETable), _ range: Range<Int>,
            _ frame: inout Frame
        ) throws {
            let (literalTable, offsetTable, matchTable) = tables
            var stream = try BackwardBits(source, range)
            var literalState = stream.read(literalTable.log)
            var offsetState = stream.read(offsetTable.log)
            var matchState = stream.read(matchTable.log)
            var used = 0
            for index in 0..<count {
                let offsetCode = offsetTable.symbol[offsetState]
                let matchCode = matchTable.symbol[matchState]
                let literalCode = literalTable.symbol[literalState]
                guard offsetCode <= 31, matchCode <= 52, literalCode <= 35 else { throw Failure.corrupt }
                let offsetValue = (1 << offsetCode) + stream.read(offsetCode)
                let matchLength = Zstd.matchLengthBase[matchCode] + stream.read(Zstd.matchLengthBits[matchCode])
                let literalLength = Zstd.literalLengthBase[literalCode] + stream.read(Zstd.literalLengthBits[literalCode])
                if index < count - 1 {
                    literalState = literalTable.update(literalState, &stream)
                    matchState = matchTable.update(matchState, &stream)
                    offsetState = offsetTable.update(offsetState, &stream)
                }

                let offset: Int
                if offsetValue > 3 {
                    offset = offsetValue - 3
                    frame.repeats = [offset, frame.repeats[0], frame.repeats[1]]
                } else {
                    let slot = offsetValue - 1 + (literalLength == 0 ? 1 : 0)
                    if slot == 0 {
                        offset = frame.repeats[0]
                    } else {
                        offset = slot < 3 ? frame.repeats[slot] : frame.repeats[0] - 1
                        if slot > 1 { frame.repeats[2] = frame.repeats[1] }
                        frame.repeats[1] = frame.repeats[0]
                        frame.repeats[0] = offset
                    }
                }

                guard used + literalLength <= literals.count else { throw Failure.corrupt }
                try reserve(literalLength + matchLength)
                output.append(contentsOf: literals[used..<used + literalLength])
                used += literalLength
                guard offset > 0, offset <= output.count - frame.start else { throw Failure.corrupt }
                var from = output.count - offset
                for _ in 0..<matchLength {
                    output.append(output[from])
                    from += 1
                }
            }
            guard stream.position == 0 else { throw Failure.corrupt }
            try reserve(literals.count - used)
            output.append(contentsOf: literals[used...])
        }
    }
}
