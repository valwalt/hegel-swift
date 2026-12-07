import CHegel
import Hegel
import Synchronization
import Testing

private struct FilterFailure: Error {}

private struct OffsetGenerator: Generator {
    var offset: Int

    func draw(in testCase: borrowing TestCase, printingTo printer: inout Printer) throws -> Int {
        let value = try testCase.draw(.integers(in: 1...5)) + offset
        printer.text(reflecting: value)
        return value
    }
}

private struct SampleFailure: Error {
    var value: Int
}

private indirect enum Tree {
    case leaf(Int)
    case branch(Tree, Tree)

    var leaves: [Int] {
        switch self {
        case .leaf(let value):
            [value]
        case .branch(let left, let right):
            left.leaves + right.leaves
        }
    }

    var depth: Int {
        switch self {
        case .leaf:
            0
        case .branch(let left, let right):
            1 + max(left.depth, right.depth)
        }
    }
}

private enum Direction: CaseIterable {
    case north
    case east
    case south
    case west
}

@Suite
struct GeneratorCombinatorTests {
    @Test(.hegel(generationSettings()))
    func `builds generators from draw closures`() throws {
        let generator = Gen<(Int, Bool)> { tc in
            let integer = try tc.draw(.integers(in: 10...20))
            let boolean = try tc.draw(.booleans)
            return (integer, boolean)
        }

        try property { tc in
            let (integer, _) = try tc.draw(generator)
            #expect((10...20).contains(integer))
        }
    }

    @Test(.hegel(generationSettings()))
    func `custom conformers compose with built-in generators`() throws {
        let generator = OffsetGenerator(offset: 100).map { $0 * 2 }
        try property { tc in
            let values = try tc.draw(.arrays(of: generator, size: 3))
            #expect(values.count == 3)
            #expect(values.allSatisfy { (202...210).contains($0) && $0.isMultiple(of: 2) })
        }
    }

    @Test(.hegel(generationSettings()))
    func `type erasure forwards identity and source draws`() throws {
        var draws = 0
        let source: some Generator<Int> = .constant(42).map { value in
            draws += 1
            return value
        }
        let erased = source.eraseToAnyGenerator()
        #expect(erased.label == source.label)
        try property { tc in
            draws = 0
            let value = try tc.draw(erased)
            #expect(value == 42)
            #expect(draws == 1)
        }
    }

    @Test(.hegel(generationSettings()))
    func `maps filtered enumerable values`() throws {
        let generator: some Generator<Int> = .sampled(from: 0...10)
            .filter { $0.isMultiple(of: 2) }
            .map { $0 * 2 }

        try property { tc in
            let value = try tc.draw(generator)
            #expect(value.isMultiple(of: 4))
            #expect((0...20).contains(value))
        }
    }

    @Test(.hegel(generationSettings()))
    func `flatMap can depend on an earlier draw`() throws {
        let generator: some Generator<(Int, Int)> = .integers(in: 20...22)
            .flatMap { value in
                .constant((value, value + 1))
            }

        try property { tc in
            let (first, second) = try tc.draw(generator)
            #expect(second == first + 1)
        }
    }

    @Test(.hegel(generationSettings(testCases: 10)))
    func `oneOf ignores absent generators`() throws {
        let generator: some Generator<Int> = .oneOf(
            .sampledIfPresent(from: [Int]()),
            .sampledIfPresent(from: [42]),
            .constant(42),
            nil,
        )

        try property { tc in
            let value = try tc.draw(generator)
            #expect(value == 42)
        }
    }

    @Test
    func `recognizes empty samples in every ordering mode`() {
        let ordered: Generators.Sampled<Int>? = .sampledIfPresent(from: [Int]())
        let sorted: Generators.Sampled<Int>? = .sampledIfPresent(
            from: AnyCollection<Int>([]),
            sortedBy: <,
        )

        #expect(ordered == nil)
        #expect(sorted == nil)
    }

    @Test(.hegel(generationSettings(testCases: 10)))
    func `optional honors deterministic probabilities`() throws {
        let generator: some Generator<Int> = .constant(42)

        try property { tc in
            let none = try tc.draw(generator.optional(probabilityOfSome: 0))
            let some = try tc.draw(generator.optional(probabilityOfSome: 1))
            #expect(none == nil)
            #expect(some == 42)
        }
    }

    @Test(.hegel(generationSettings(testCases: 1)))
    func `filter retries the original generator`() throws {
        let sources: [AnyGenerator<Int>] = [
            Generators.Constant.constant(0).eraseToAnyGenerator(),
            Gen { _ in 0 }.eraseToAnyGenerator(),
        ]
        for source in sources {
            var draws = 0
            var attempts = 0
            let generator =
                source
                .map { value in
                    draws += 1
                    return value
                }
                .filter { _ in
                    attempts += 1
                    return attempts == 3
                }

            try property { tc in
                let value = try tc.draw(generator)
                #expect(value == 0)
            }

            #expect(draws == 3)
        }
    }

    @Test(.hegel(generationSettings(testCases: 3)))
    func `filter propagates predicate errors without leaving an open span`() throws {
        let generator = Gen { _ in 0 }
            .filter { _ throws(FilterFailure) -> Bool in
                throw FilterFailure()
            }

        try property { tc in
            #expect(throws: FilterFailure.self) {
                try tc.draw(generator)
            }
            let followup = try tc.draw(.integers(in: 0...0))
            #expect(followup == 0)
        }
    }

    @Test(.hegel(generationSettings(testCases: 10)))
    func `generates every CaseIterable case exactly once`() throws {
        let allCases = Set(Direction.allCases)
        let generator: some Generator<Set<Direction>> = .sets(
            of: .cases(of: Direction.self),
            size: allCases.count,
        )

        try property { tc in
            let cases = try tc.draw(generator)
            #expect(cases == allCases)
        }
    }

    @Test(.hegel(generationSettings()))
    func `supports recursive generator definitions`() throws {
        let recursive: some Generator<Tree> = .recursive(
            maxDepth: 8,
            maxLeaves: 16,
        ) { tree in
            .tuple(tree, tree).map { Tree.branch($0, $1) }
        } leaf: {
            .integers(in: 10...20).map(Tree.leaf)
        }

        try property { tc in
            let tree = try tc.draw(recursive)
            #expect(tree.leaves.allSatisfy { (10...20).contains($0) })
            #expect(tree.leaves.count <= 16)
            #expect(tree.depth <= 8)
        }
    }

    @Suite
    struct OrderedSamplingTests {
        private static let minimum = Mutex<Int?>(nil)

        @Test(
            .compactMapIssues { issue in
                guard let failure = issue.error as? SampleFailure else {
                    return issue
                }
                OrderedSamplingTests.minimum.withLock { $0 = failure.value }
                return nil
            },
            .hegel(searchSettings()),
        )
        func `shrinks in collection order`() throws {
            Self.minimum.withLock { $0 = nil }

            try property { tc in
                let value = try tc.draw(.sampled(from: [30, 20, 10]))
                throw SampleFailure(value: value)
            }

            #expect(Self.minimum.withLock { $0 } == 30)
        }
    }

    @Suite
    struct ExplicitlySortedSamplingTests {
        private static let minimum = Mutex<Int?>(nil)

        @Test(
            .compactMapIssues { issue in
                guard let failure = issue.error as? SampleFailure else {
                    return issue
                }
                ExplicitlySortedSamplingTests.minimum.withLock {
                    $0 = failure.value
                }
                return nil
            },
            .hegel(searchSettings()),
        )
        func `shrinks in the supplied order`() throws {
            Self.minimum.withLock { $0 = nil }
            let values = AnyCollection([30, 20, 10])

            try property { tc in
                let value = try tc.draw(.sampled(from: values, sortedBy: <))
                throw SampleFailure(value: value)
            }

            #expect(Self.minimum.withLock { $0 } == 10)
        }
    }
}

// MARK: - Generator identity

@Suite
struct GeneratorLabelTests {
    @Test(.hegel(generationSettings()))
    func `labels forward names and combinations to the engine`() throws {
        try property { tc in
            // Names may contain NUL, which the engine reads by length.
            let name = try tc.draw(.strings)
            var expected: UInt64 = 0
            let result = name.withCString { data in
                unsafe hegel_label_from_name(
                    nil,
                    hegel_string_t(data: data, len: name.utf8.count),
                    &expected,
                )
            }
            try #require(result == HEGEL_OK)
            #expect(GeneratorLabel(name).rawValue == expected)

            let values = try tc.draw(.arrays(of: .integers(UInt64.self)))
            let combined = values.withUnsafeBufferPointer { values in
                unsafe hegel_label_combine(nil, values.baseAddress, values.count, &expected)
            }
            try #require(combined == HEGEL_OK)
            let labels = values.map { value in
                var label = GeneratorLabel("")
                label.rawValue = value
                return label
            }
            #expect(GeneratorLabel(combining: labels).rawValue == expected)
        }
    }
}
