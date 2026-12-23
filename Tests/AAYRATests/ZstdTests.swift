import Foundation
import Testing

@testable import AAYRA

/// The decoder against output of the reference `zstd` encoder (fixtures below), plus hand-built frames.
struct ZstdTests {
    private static let words = ["alpha", "bravo", "charlie", "delta", "echo", "foxtrot", "golf"]

    /// The input of `small.1` and `small.19`: 300 distinct JSON lines.
    private static let small = Data(
        (0..<300).map { #"{"n":\#($0),"w":"\#(words[$0 % 7])","t":\#($0 * $0 % 9973)}"# + "\n" }.joined().utf8)
    /// The input of `multi.22`: 254 KB of repeating lines, so it spans two blocks.
    private static let multi = Data((0..<12000).map { #"{"n":\#($0 % 97),"w":"\#(words[$0 % 7])"}"# + "\n" }.joined().utf8)

    private static func fixture(_ base64: String) -> Data { Data(base64Encoded: base64, options: .ignoreUnknownCharacters)! }

    /// `zstd -1`.
    private static let small1 = fixture(
        """
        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
        hlDXSgmbT59o/hHKT12URnBAr2utf+O2IA==
        """)
    /// `zstd -19`.
    private static let small19 = fixture(
        """
        KLUv/WT3Ir0pAEpqlAwakCvLAWs1wrcB4Lpu6P+ViZQypSSTSX/XD07WALgAuwCL6INWvkpxKpbnM/6Yt+dTtyiWKc1cw4uoxuzTKl8qaueW
        /ibrV7T1EnlL/DiyR1zio0r1IlSlzGVymyH2V3UFSWNIL85FmOFFWQ0hVZDzjTeD7qVapUk/Y0dfIx4dXW1Hddm8uJuc761FMSljfE0iKmSl
        Kg0VZz4/zfvjFi0slVw7RjS4S5VCRRzzJr1a90k7chGLUZ06YmCB4cDNBgYGDQ8YDPgIBhRoNSwUICAtkGCBgQKCARxDAwUGAgYgQiQcGg4B
        DgoIFiwoHBIODg4BIuGg4AAhtWNGanlFTJ7QNnGuzbBNVsk1qvybxsjempgbNa2EpTSyFFXr8BWlSpVsokheQyNC04UmWYRqKt+MyNyhEG0m
        w3oI/S9uPfHehxLlk75Nibq8Z+FWJenvOGyDRGttLqF9IzOhykdTPGFI9xrKNiZHFW7DMUZRq1h9FJ9uYvIYHXNIqXG5xKQMIhfDiC2oqvGi
        itZ8rJcZ5QtRq3qSvsQRaRUxihprqp2humdeMjc5vmNKRXShck7a/f+GG3eGuUk5QiVkSZHVopHCFKwH1Sgf2tRm1s8/EbnXKHcztYwOc8V3
        o2BjRSMVHBGKcXGiNR8UGR0sZw1OJsEVo8KjWARJryoTiyqKaGqq9HqMXLOZVoiMlFtn8f5qtEcxyEVmTRQOD828p4fUNFJSirEIOSgkljga
        lUHkWOPPaGLdzDj2eYxnLJ2YDMmL42Jt6qIY71SnIdGlNfPY56/h+OF6L/zlVDzvKe/1HbeIy7QwWWI6jpLeNREAIsxeVcEoKrM0RaF5rRwX
        /bf8uFRQzZqirj5p1MhIUXxCZDKHuOBp7UwcKjFESDZFCq9GRaagkKAamQ4NrT7jyz8d2ePTHdpURmackMumKCQmbNZlQTpNN3fr7+qTqfqJ
        lPxBxAuRdn4mLuWUzzl548dU9z002zRvXfF/oeWTmT/D8rH6f9TNNqX5OzR382pLK2nVif1Iq2UmenNKauYkDfnIhHyJiy0raqVsRcollFdl
        YgkJ+ZjF2khsglyoEgAiY3jDfgfidZEk8RwSSDBQ2IQAIZiIC/w1UItL12oiLxE6Mdef3c6957IFJ3QA843//27Mu829v9DwM6P7VtyPq2GB
        zmsVxsZRs3Tw460XL9HeszIjPfcKW5J7PdThBwF0I9eG3837/n8Oepni8Ojv5+Z8PbcLnAnRRuVGHjwxrkba71Xmx71rCOzeErvfcRJZVnpp
        extQuRtGYN3THljtYD1HHe5x/0R54/6/O7P9xV5fsLtriOTekvf/M1KurRsGW6zAnkuLjxocN3kx/vv1GfnH/3825v2563n+Xjfwu1tx4tg/
        6r9+SwKicg8iRyv+cv73/xH7x/997uR781f5n/9P3C/+/7sx38fveo+B2d0n8dwz8G93EdceEiLYHpDHhO5EERSDYSsF2GUQYO8EbWw7CkU4
        x5lS+RUvHAs6k7Id5twDAR2eJvCnbothAfpKH7S13BNn4uIrX3wScCxNdfmhXkrVCYGJzkXpJ52THHc8q7P1TYMwnKhiSpeLhFf5Ecz9Rdeo
        lAnRRf7YfXaNgzFW2gij+kBScYLZKQFikx4Gw+gCQio/zwuVut28aoXlX7QLdUWcy1oepoOtSxMA9Jt8m59EINZ8zgvL77Vn8kLwP65wPM7i
        AWCFK3UvALdIN7/deNP73DXnTLENYglTs9FLqS5zD08jNfQwxTNlg+XNH00KG+BtBX/jtiA=
        """)
    /// `zstd --ultra -22`.
    private static let multi22 = fixture(
        """
        KLUv/aTs4AMAJCAAOkakCBmQu3RrNdGxB559/+3uMCtlkjKlZNLv+sEJmAB7AHsA9LHYruk5XPSp1G3ZNVr0odAsyTFY9JnM67gtVvRNSbla
        rFVU0YeETCXSKKjoc7nf83u86DMyng5nE1P0ERFLhTIJKfpYbNf0HC76VOq27Bot+lBoluQYLPpM5nXcFiu6AYaGA/PQ4PDQoMGALBBQcMID
        g0KBKiBgcEhYIMCGBQkOAwbgAULCggKGBAQBCAwQAoQAhAQIDgJuy67Rog+FZkmOwaLPZF7HbbGiV7larFVU0YeETCXSKKjoc7nf83u86DMy
        ng5nE1P0ERFLhTIJKfpYbNf0HC76VOq27Bot+lBoluQYLPpM5nXcFiv6lJSrxVpFFX1IyFQijYKKPpf7Pb/Hiz4j4+lwNjFFHxGxVCiTkApj
        sOgzmddxW6zoVa4WaxVV9CEhU4k0Cir6XO73/B4v+oyMp8PZxBR9RMRSoUxCij4W2zU9h4s+lbotu0aLPhSaJTkGiz6TeR23xYo+JeVqsVZR
        RR8SMpVIo6Ciz+V+z+/xos/IeDqcTUzRR0QsFcokpOhjsV3Tc7joU2lTrhZrFVX0ISFTiTQKKvpc7vf8Hi/6jIynw9nEFH1ExFKhTEKKPhbb
        NT2Hiz6Vui27Ros+FJolOQaLPpN5HbfFij4l5WqxVlFFHxIylUijoKLP5X7P7/Giz8h4OpxNTNFHRCwVyiSk6GOxXdNzuOhTqduya7ToQ6FZ
        kgGCr6iSMOklw34G0lZJQV3WEkggCCAQBAoChAAh05Ky9///Dc7HMrjFjPlnPIB8v954TgTAixLh0hccjELuWWavfEBXdlH+dIjh2xZx+onr
        SBETcjlZXBWXYuyh9emeOZszbuVnJiYGHxS69KPkIWG/be6RfyhOKsD4/lU+viZ5xKsVU4M8OKqFD8SELgeLW3FQzJY+YGSnkEMKtPACU4Ep
        ozqgpwGGRPR4QYXeXEPbUWaMmN2ZT/afEG0JBrfr4wSqzdXU3cZcXFyLv+JT/F1eezhHlcuJW/CDxW50lwW7ZLo/TIoC8WvBZmyDLkJMd9Sz
        Lx4ok38RXhBA4exVhmMCLmeLX/FQ3JY+ZmTHkAUpaMALTAEpQ3UGpxtviUPl0kO662lKa9LZoNAT+1wTXrYfnNLD/42V4LfYuY25XPwtfsVN
        sTeZ/jTHysBJbuSHMUvTrUtyVgvtA4au3G/BfNqceIvG/itvDH/UjO+vQqCIbUQ6DogJu5wW/4qPYrdwkJmdIQt50AiPgdGIJ6230UcG/oOJ
        eCJeNzuNOSLesgxfrQMRarq3r97j+7QA0Jjg5bT4K14Ux8SXFBwiYeLGmph6TBqnPiCfTYlM79N1Njn1mRqnawd4twJVAAAAAQDp4Kr5uQYC
        jGJzeg==
        """)

    /// A single-segment frame holding `payload` in one raw (stored) block.
    static func rawFrame(_ payload: Data, last: Bool = true) -> Data {
        var frame = Data([0x28, 0xB5, 0x2F, 0xFD, 0xA0])  // magic, then a 4-byte content size
        withUnsafeBytes(of: UInt32(payload.count).littleEndian) { frame.append(contentsOf: $0) }
        let header = UInt32(payload.count) << 3 | (last ? 1 : 0)
        frame.append(contentsOf: [UInt8(header & 0xFF), UInt8(header >> 8 & 0xFF), UInt8(header >> 16 & 0xFF)])
        return frame + payload
    }

    @Test func decodesReferenceEncoderOutputAtSeveralLevels() throws {
        #expect(try Zstd.decompress(Self.small1) == Self.small)
        #expect(try Zstd.decompress(Self.small19) == Self.small)
        #expect(try Zstd.decompress(Self.multi22) == Self.multi)
    }

    @Test func concatenatedAndSkippableFramesAreDecodedInOrder() throws {
        let skippable = Data([0x50, 0x2A, 0x4D, 0x18, 3, 0, 0, 0, 9, 9, 9])
        let rle = Data([0x28, 0xB5, 0x2F, 0xFD, 0x20, 5, 0x2B, 0, 0, 0x5A])  // one RLE block of five "Z"
        let stream = Self.small19 + skippable + rle + Self.rawFrame(Data("tail".utf8))
        #expect(try Zstd.decompress(stream) == Self.small + Data("ZZZZZtail".utf8))
    }

    /// A log still being appended to ends mid-frame; everything before the cut is kept, never a partial block.
    @Test func aStreamThatStopsEarlyYieldsItsCompleteBlocks() throws {
        let first = Self.rawFrame(Data("one\n".utf8), last: false)
        let second = Data([0x21, 0, 0]) + Data("two\n".utf8)  // a final raw block of four bytes
        #expect(try Zstd.decompress(first + second) == Data("one\ntwo\n".utf8))
        #expect(try Zstd.decompress(first + second.prefix(5)) == Data("one\n".utf8))
        for cut in stride(from: Self.small19.count - 1, to: Self.small19.count - 30, by: -1) {
            let partial = try Zstd.decompress(Self.small19.prefix(cut))
            #expect(Self.small.starts(with: partial))
        }
    }

    @Test func malformedInputThrowsInsteadOfTrapping() {
        #expect(throws: Zstd.Failure.corrupt) { try Zstd.decompress(Data("not zstd".utf8)) }
        var flipped = Self.small19
        for index in stride(from: 12, to: flipped.count - 8, by: 37) { flipped[index] ^= 0x5A }
        _ = try? Zstd.decompress(flipped)  // Any result or error is fine; reaching this line means no trap.
        let withDictionary = Data([0x28, 0xB5, 0x2F, 0xFD, 0x21, 7, 0x01, 0, 0])
        #expect(throws: Zstd.Failure.unsupported) { try Zstd.decompress(withDictionary) }
        #expect(throws: Zstd.Failure.tooLarge) { try Zstd.decompress(Self.multi22, limit: 1_000) }
    }
}
