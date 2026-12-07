import Hegel
import Synchronization
import Testing

@Suite
struct CollectionGeneratorTests {
    @Test(.hegel(generationSettings(testCases: 50)))
    func `variable-sized generators honor lower bounds`() throws {
        let keys: some Generator<Int> = .sampled(from: 0..<20)

        try property { tc in
            let bytes = try tc.draw(.bytes(size: 11...))
            let string = try tc.draw(.strings(size: 11...))
            let array = try tc.draw(.arrays(of: .booleans, size: 11...))
            let set = try tc.draw(.sets(of: keys, size: 11...))
            let dictionary = try tc.draw(
                .dictionaries(
                    keys: keys,
                    values: .booleans,
                    size: 11...,
                )
            )

            #expect(bytes.count >= 11)
            #expect(string.unicodeScalars.count >= 11)
            #expect(array.count >= 11)
            #expect(set.count >= 11)
            #expect(dictionary.count >= 11)
        }
    }

    @Test(.hegel(generationSettings(testCases: 50)))
    func `byte and string generators honor upper bounds`() throws {
        try property { tc in
            let bytes = try tc.draw(.bytes(size: ..<13))
            let string = try tc.draw(.strings(size: ...8))

            #expect(bytes.count < 13)
            #expect(string.unicodeScalars.count <= 8)
        }
    }

    @Test(.hegel(searchSettings()))
    func `byte and string generators default to the engine size budget`() throws {
        try property { tc in
            let bytes = try tc.draw(.bytes)
            let string = try tc.draw(.strings)
            let longBytes = try tc.draw(.bytes(size: 150...))
            let longString = try tc.draw(.strings(size: 150...))
            // Targeting pushes the sizes toward the edge of the budget.
            let total =
                bytes.count + string.unicodeScalars.count
                + longBytes.count + longString.unicodeScalars.count
            try tc.target(Double(total), label: "size")

            #expect(bytes.count <= 100)
            #expect(string.unicodeScalars.count <= 100)
            #expect(longBytes.count <= 250)
            #expect(longString.unicodeScalars.count <= 250)
        }
    }

    @Test(.hegel(generationSettings()))
    func `character generators produce one Unicode scalar`() throws {
        try property { tc in
            let character = try tc.draw(.characters)
            #expect(character.unicodeScalars.count == 1)
        }
    }

    @Test(.hegel(generationSettings()))
    func `fixed product generators preserve their element domains`() throws {
        let byte: some Generator<UInt8> = .integers(in: 200...255)
        let tuple: some Generator<(UInt8, String)> = .tuple(byte, .strings(size: ...8))
        let inlineArray: some Generator<[4 of UInt8]> = .inlineArrays(of: byte)

        try property { tc in
            let (integer, string) = try tc.draw(tuple)
            let fixed = try tc.draw(inlineArray)

            #expect((200...255).contains(integer))
            #expect(string.unicodeScalars.count <= 8)
            #expect(fixed.indices.allSatisfy { (200...255).contains(fixed[$0]) })
        }
    }

    @Test(.hegel(generationSettings()))
    func `unordered collections use each finite-domain value at most once`() throws {
        let keys: some Generator<Int> = .sampled(from: [1, 1, 2, 3])

        try property { tc in
            let set = try tc.draw(.sets(of: keys, size: 3..<9))
            let dictionary = try tc.draw(
                .dictionaries(
                    keys: keys,
                    values: .booleans,
                    size: 3..<9,
                )
            )
            let generatedSet = try tc.draw(
                .sets(of: .integers(in: 1...3), size: 3)
            )

            #expect(set == [1, 2, 3])
            #expect(Set(dictionary.keys) == [1, 2, 3])
            #expect(generatedSet == [1, 2, 3])
        }
    }

    @Test(.hegel(generationSettings()))
    func `uniqued arrays use each key at most once`() throws {
        try property { tc in
            let unique = try tc.draw(.arrays(of: .integers(in: 1...3), size: 3).uniqued())
            let uniqueByKey = try tc.draw(
                .arrays(of: .tuple(.integers(in: 1...2), .booleans), size: 2).uniqued { $0.0 }
            )

            #expect(unique.sorted() == [1, 2, 3])
            #expect(uniqueByKey.map(\.0).sorted() == [1, 2])
        }
    }

    @Test(.hegel(generationSettings()))
    func `permutations reorder every value`() throws {
        var orders: Set<[Int]> = []

        try property { tc in
            let permutation = try tc.draw(.permutations(of: [1, 2, 2, 3]))
            #expect(permutation.sorted() == [1, 2, 2, 3])
            orders.insert(permutation)
        }

        #expect(orders.count > 1)
    }

    @Test(.hegel(generationSettings()))
    func `unordered collections honor generator probabilities`() throws {
        try property { tc in
            let set = try tc.draw(.sets(of: .booleans(probability: 1), size: 1))
            let dictionary = try tc.draw(
                .dictionaries(
                    keys: .constant(42).optional(probabilityOfSome: 0),
                    values: .booleans,
                    size: 1,
                )
            )

            #expect(set == [true])
            #expect(Set(dictionary.keys) == [nil])
        }
    }

    @Test(.hegel(generationSettings()))
    func `unordered collections evaluate composed filters when drawing`() throws {
        var evaluations = 0
        let keys: some Generator<Int?> = .oneOf(
            .constant(42)
                .filter { _ in
                    evaluations += 1
                    return true
                }
                .map { $0 + 1 }
                .optional(probabilityOfSome: 1)
        )

        try property { tc in
            evaluations = 0
            let set = try tc.draw(.sets(of: keys, size: 1))
            let dictionary = try tc.draw(.dictionaries(keys: keys, values: .booleans, size: 1))

            #expect(evaluations == 2)
            #expect(set == [43])
            #expect(Set(dictionary.keys) == [43])
        }
    }

    @Test(.hegel(generationSettings()))
    func `does not draw values for rejected dictionary keys`() throws {
        let valueDraws = Mutex(0)
        let values: some Generator<Int> = .integers.map { value in
            valueDraws.withLock { $0 += 1 }
            return value
        }

        try property { tc in
            valueDraws.withLock { $0 = 0 }
            let dictionary = try tc.draw(
                .dictionaries(
                    keys: .integers(in: 0...0),
                    values: values,
                    size: 1...3,
                )
            )

            #expect(valueDraws.withLock { $0 } == dictionary.count)
        }
    }

    @Suite(.serialized)
    struct ShrinkingTests {
        private struct Failure: Error {
            var values: [Int]
        }

        private static let capturedFailure = Mutex<Failure?>(nil)

        @Test(
            .compactMapIssues { issue in
                guard let failure = issue.error as? Failure else {
                    return issue
                }
                ShrinkingTests.capturedFailure.withLock { $0 = failure }
                return nil
            },
            .hegel(searchSettings()),
        )
        func `shrinks collection structure and elements`() throws {
            Self.capturedFailure.withLock { $0 = nil }

            try property { tc in
                let values = try tc.draw(
                    .arrays(of: .integers(in: 0...100), size: 0...10)
                )
                guard values.count < 2 else {
                    throw Failure(values: values)
                }
            }

            let failure = try #require(Self.capturedFailure.withLock { $0 })
            #expect(failure.values == [0, 0])
        }

        @Test(
            .compactMapIssues { issue in
                guard let failure = issue.error as? Failure else {
                    return issue
                }
                ShrinkingTests.capturedFailure.withLock { $0 = failure }
                return nil
            },
            .hegel(searchSettings()),
        )
        func `shrinks permutations toward the supplied order`() throws {
            Self.capturedFailure.withLock { $0 = nil }

            try property { tc in
                throw Failure(values: try tc.draw(.permutations(of: [3, 1, 2])))
            }

            let failure = try #require(Self.capturedFailure.withLock { $0 })
            #expect(failure.values == [3, 1, 2])
        }
    }
}
