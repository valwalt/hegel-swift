import Hegel
import Testing

/// Prints how it computes its value rather than the value.
private struct Halving: Generator {
    func draw(in testCase: borrowing TestCase, printingTo printer: inout Printer) throws -> Int {
        let digit = try testCase.drawSilently(.integers(in: 0...9))
        printer.text("\(digit) / 2")
        return digit / 2
    }
}

struct Celsius {
    var degrees: Int
}

/// Prints each drawn digit marked, so a printed component is told apart from
/// the value's own representation.
private var markedDigits: some Generator<Int> {
    Generators.Integers.integers(in: 0...9).printed { digit, printer in
        printer.text("<\(digit)>")
    }
}

private func marked(_ digit: Int) -> String {
    "<\(digit)>"
}

/// Draws with a document of its own, returning the value and what it printed.
private func printedDraw<Value>(
    _ generator: some Generator<Value>,
    in testCase: borrowing TestCase,
) throws -> (Value, String) {
    var document = Document(maxWidth: 10_000)
    let value = try testCase.draw(generator, printingTo: &document.printer)
    return (value, document.finish())
}

/// Splits a printed `open…close` sequence into its items.
private func items(of printed: String, open: String, close: String) -> [String]? {
    guard printed.hasPrefix(open), printed.hasSuffix(close) else { return nil }
    let inner = printed.dropFirst(open.count).dropLast(close.count)
    return inner.split(separator: ", ").map(String.init)
}

@Suite
struct PrintingTests {
    @Test(.hegel(generationSettings()))
    func `leaves print their values`() throws {
        try property { tc in
            let (integer, printedInteger) = try printedDraw(.integers(in: -50...50), in: tc)
            #expect(printedInteger == "\(integer)")
            let (string, printedString) = try printedDraw(.strings(size: ...5), in: tc)
            #expect(printedString == String(reflecting: string))
            let (bytes, printedBytes) = try printedDraw(.bytes(size: ...3), in: tc)
            #expect(printedBytes == "\(bytes)")
        }
    }

    @Test(.hegel(generationSettings(testCases: 100)))
    func `floats spell non-finite values as expressions`() throws {
        var printedNonFinite = false
        try property { tc in
            let generator: some Generator<Float> = .floats(
                Float.self,
                allowingNaN: true,
                allowingInfinity: true,
            )
            let (value, printed) = try printedDraw(generator, in: tc)
            if value.isNaN {
                #expect(printed == "Float.nan")
            } else if value.isInfinite {
                #expect(printed == (value < 0 ? "-Float.infinity" : "Float.infinity"))
            } else {
                #expect(printed == "\(value)")
            }
            printedNonFinite = printedNonFinite || !value.isFinite
        }
        #expect(printedNonFinite)
    }

    @Test(.hegel(generationSettings()))
    func `computed values print their debug representation`() throws {
        try property { tc in
            let (celsius, printed) = try printedDraw(
                markedDigits.map { Celsius(degrees: $0) },
                in: tc,
            )
            #expect(printed == String(reflecting: celsius))
            let (sampled, printedSample) = try printedDraw(.sampled(from: ["a", "b"]), in: tc)
            #expect(printedSample == String(reflecting: sampled))
        }
    }

    @Test(.hegel(generationSettings()))
    func `arrays print each element through its generator`() throws {
        try property { tc in
            let (digits, printed) = try printedDraw(.arrays(of: markedDigits, size: ...4), in: tc)
            #expect(printed == "[\(digits.map(marked).joined(separator: ", "))]")
        }
    }

    @Test(.hegel(generationSettings()))
    func `sets print each element once`() throws {
        try property { tc in
            // Few distinct digits make duplicates, which print nothing.
            let elements = markedDigits.map { $0 % 3 }
            let (digits, printed) = try printedDraw(.sets(of: elements, size: ...3), in: tc)
            let printedItems = try #require(items(of: printed, open: "Set([", close: "])"))
            #expect(printedItems.count == digits.count)
            #expect(Set(printedItems) == Set(digits.map { String(reflecting: $0) }))
        }
    }

    @Test(.hegel(generationSettings()))
    func `dictionaries print each entry once`() throws {
        try property { tc in
            let keys = markedDigits.map { $0 % 3 }
            let (dictionary, printed) = try printedDraw(
                .dictionaries(keys: keys, values: markedDigits, size: ...3),
                in: tc,
            )
            guard !dictionary.isEmpty else {
                #expect(printed == "[:]")
                return
            }
            let printedItems = try #require(items(of: printed, open: "[", close: "]"))
            let expectedItems = dictionary.map { key, value in "\(key): \(marked(value))" }
            #expect(printedItems.count == dictionary.count)
            #expect(Set(printedItems) == Set(expectedItems))
        }
    }

    @Test(.hegel(generationSettings()))
    func `fixed products print each element through its generator`() throws {
        try property { tc in
            let (pair, printedPair) = try printedDraw(.tuple(markedDigits, .booleans), in: tc)
            #expect(printedPair == "(\(marked(pair.0)), \(pair.1))")
            let inlineArrays: some Generator<[3 of Int]> = .inlineArrays(of: markedDigits)
            let (array, printedArray) = try printedDraw(inlineArrays, in: tc)
            #expect(
                printedArray == "[\(marked(array[0])), \(marked(array[1])), \(marked(array[2]))]"
            )
        }
    }

    @Test(.hegel(generationSettings()))
    func `optionals print nil or the wrapped value`() throws {
        try property { tc in
            let (value, printed) = try printedDraw(markedDigits.optional(), in: tc)
            #expect(printed == value.map { "Optional(\(marked($0)))" } ?? "nil")
        }
    }

    @Test(.hegel(generationSettings()))
    func `filters print only the accepted attempt`() throws {
        try property { tc in
            let (digit, printed) = try printedDraw(
                markedDigits.filter { $0.isMultiple(of: 2) },
                in: tc,
            )
            #expect(printed == marked(digit))
        }
    }

    @Test(.hegel(generationSettings()))
    func `chosen generators print through themselves`() throws {
        var printedWord = false
        try property { tc in
            let (flatMapped, printedFlatMap) = try printedDraw(
                Generators.Booleans.booleans.flatMap { _ in markedDigits },
                in: tc,
            )
            #expect(printedFlatMap == marked(flatMapped))
            let words = Generators.Booleans.booleans.printed { _, printer in
                printer.text("word")
            }
            let (oneOf, printedOneOf) = try printedDraw(
                .oneOf(markedDigits.map { $0 == 0 }, words),
                in: tc,
            )
            #expect(printedOneOf == "word" || printedOneOf == String(reflecting: oneOf))
            printedWord = printedWord || printedOneOf == "word"
        }
        #expect(printedWord)
    }

    @Test(.hegel(generationSettings()))
    func `printing escape hatches`() throws {
        try property { tc in
            let (quotient, printedQuotient) = try printedDraw(Halving(), in: tc)
            #expect(["\(2 * quotient) / 2", "\(2 * quotient + 1) / 2"].contains(printedQuotient))
            let (half, printedHalf) = try printedDraw(Halving().printedByReflection(), in: tc)
            #expect(printedHalf == "\(half)")
            let (kept, printedKept) = try printedDraw(markedDigits.eraseToAnyGenerator(), in: tc)
            #expect(printedKept == marked(kept))
            let (celsius, printedCall) = try printedDraw(
                markedDigits.map { Celsius(degrees: $0) }.printed(asCall: "Celsius"),
                in: tc,
            )
            #expect(printedCall == "Celsius(\(marked(celsius.degrees)))")
        }
    }

    @Test(.hegel(generationSettings(testCases: 50)))
    func `recursive values print only the attempt they keep`() throws {
        // Each value is spelled as it prints, so a leftover from an abandoned
        // attempt shows up as a difference.
        let leaves = Generators.Integers.integers(in: 0...9).map(String.init).printed {
            value,
            printer in
            printer.text(value)
        }
        func pairs(of subtree: AnyGenerator<String>) -> some Generator<String> {
            let pairs: some Generator<(String, String)> = .tuple(subtree, subtree)
            return pairs.map { "pair((\($0), \($1)))" }.printed(asCall: "pair")
        }
        let trees: some Generator<String> = .recursive(maxLeaves: 3, branch: pairs) {
            leaves
        }
        try property { tc in
            let (tree, printed) = try printedDraw(trees, in: tc)
            #expect(printed == tree)
        }
    }
}
