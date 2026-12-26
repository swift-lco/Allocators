import Allocators
import Lexing

/// A token as a place in the source; the text is read from there when needed.
struct SpanToken {
    enum Kind: UInt8 {
        case word, number, string, comment, newline, punctuation, end
    }

    var kind: Kind
    var start: UInt32
    var end: UInt32
}

/// A small lexer over UTF-8 bytes for the shapes in `sampleSource`. It does less than
/// `Lexer` (no keywords, decimals, positions or lossless output), so the distance to
/// `Lexer` is an upper bound on what a byte-based version could gain.
struct ByteLexer {
    let bytes: UnsafeBufferPointer<UInt8>
    var index = 0

    init(_ bytes: UnsafeBufferPointer<UInt8>) {
        self.bytes = bytes
    }

    @inline(__always)
    mutating func next() -> SpanToken {
        while index < bytes.count, bytes[index] == 0x20 || bytes[index] == 0x09 {
            index += 1
        }

        let start = index
        guard index < bytes.count else {
            return token(.end, start)
        }

        let byte = bytes[index]
        index += 1

        switch byte {
        case 0x0A:
            return token(.newline, start)

        case 0x22:
            while index < bytes.count, bytes[index] != 0x22 {
                index += bytes[index] == 0x5C ? 2 : 1
            }
            index = min(index + 1, bytes.count)
            return token(.string, start)

        case 0x2F where index < bytes.count && bytes[index] == 0x2F:
            while index < bytes.count, bytes[index] != 0x0A {
                index += 1
            }
            return token(.comment, start)

        case 0x30...0x39:
            while index < bytes.count, (0x30...0x39).contains(bytes[index]) || bytes[index] == 0x2E {
                index += 1
            }
            return token(.number, start)

        case 0x41...0x5A, 0x61...0x7A, 0x5F, 0x80...:
            while index < bytes.count, isWord(bytes[index]) {
                index += 1
            }
            return token(.word, start)

        default:
            return token(.punctuation, start)
        }
    }

    @inline(__always)
    private func isWord(_ byte: UInt8) -> Bool {
        switch byte {
        case 0x30...0x39, 0x41...0x5A, 0x61...0x7A, 0x5F, 0x80...: true
        default: false
        }
    }

    @inline(__always)
    private func token(_ kind: SpanToken.Kind, _ start: Int) -> SpanToken {
        SpanToken(kind: kind, start: UInt32(start), end: UInt32(index))
    }
}

let sampleSource = String(
    repeating: """
        // één regel commentaar over de boeking
        entry invoice_2026 {
            account = "bank account";
            debit = 1200.50;
            credit = 0;
            tags = [first, second_tag, third];
        }

        """,
    count: 1_000
)

@inline(never)
func lexWithLexer(_ source: String) -> Int {
    var lexer = Lexer(source: source, sets: .init(keywords: ["entry", "debit", "credit"]))
    return lexer.collectAllTokens().count
}

/// Only the setup: the scalar array, three offset tables and the line table.
@inline(never)
func setUpLexer(_ source: String) -> Int {
    Lexer(source: source, sets: .init(keywords: ["entry", "debit", "credit"])).scalars.count
}

@inline(never)
func lexIntoArray(_ source: [UInt8], reserve: Bool) -> Int {
    source.withUnsafeBufferPointer { bytes in
        var lexer = ByteLexer(bytes)
        var tokens: [SpanToken] = []
        if reserve {
            tokens.reserveCapacity(bytes.count / 4)
        }
        while true {
            let token = lexer.next()
            tokens.append(token)
            if token.kind == .end {
                return tokens.count
            }
        }
    }
}

/// Spans plus a `String` for each token that carries text, as `Token` has.
@inline(never)
func lexIntoStrings(_ source: [UInt8]) -> Int {
    source.withUnsafeBufferPointer { bytes in
        var lexer = ByteLexer(bytes)
        var tokens: [(token: SpanToken, text: String?)] = []
        while true {
            let token = lexer.next()
            switch token.kind {
            case .word, .number, .string, .comment:
                let text = UnsafeBufferPointer(rebasing: bytes[Int(token.start)..<Int(token.end)])
                tokens.append((token, String(decoding: text, as: UTF8.self)))
            case .newline, .punctuation, .end:
                tokens.append((token, nil))
            }
            if token.kind == .end {
                return tokens.count
            }
        }
    }
}

/// One allocation sized for the worst case, a token per byte plus the end.
@inline(never)
func lexIntoBuffer<A: Allocator & ~Escapable>(
    _ source: [UInt8],
    allocator: A
) -> Int {
    source.withUnsafeBufferPointer { bytes in
        var lexer = ByteLexer(bytes)
        let tokens = allocator.allocate(SpanToken.self, capacity: bytes.count + 1)
        var count = 0
        while true {
            let token = lexer.next()
            (tokens + count).initialize(to: token)
            count += 1
            if token.kind == .end {
                // reads every token back, so the stores cannot be dropped
                var ends = 0
                for index in 0..<count where tokens[index].kind == .end {
                    ends += 1
                }
                allocator.clear(tokens, count: count)
                return count + ends
            }
        }
    }
}

func measureLexers() {
    let bytes = Array(sampleSource.utf8)

    report(
        "Lexing \(bytes.count / 1024) KB (median, fastest, against the first row)",
        [
            Measurement("Lexer") {
                lexWithLexer(sampleSource)
            },
            Measurement("Lexer, setup only") {
                setUpLexer(sampleSource)
            },
            Measurement("bytes, spans and a String per token") {
                lexIntoStrings(bytes)
            },
            Measurement("bytes, [SpanToken]") {
                lexIntoArray(bytes, reserve: false)
            },
            Measurement("bytes, [SpanToken] with reserveCapacity") {
                lexIntoArray(bytes, reserve: true)
            },
            Measurement("bytes, spans in GenericAllocator") {
                lexIntoBuffer(bytes, allocator: GenericAllocator())
            },
            Measurement("bytes, spans in BumpAllocator") {
                let arena = BumpAllocator(
                    initialBytes: (bytes.count + 1) * MemoryLayout<SpanToken>.stride
                )
                return lexIntoBuffer(bytes, allocator: arena.allocator)
            },
        ]
    )
    print("  tokens: Lexer \(lexWithLexer(sampleSource)), bytes \(lexIntoArray(bytes, reserve: true))")
}
