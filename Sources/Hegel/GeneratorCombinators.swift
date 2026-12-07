import CHegel

// MARK: - Simple recipes

extension Generators {
    public struct Constant<Value>: Generator {
        var value: Value
        public var label: GeneratorLabel

        public func draw(in testCase: borrowing TestCase) -> Value { value }
    }

    public struct Sampled<Value>: Generator {
        var values: [Value]
        public var label: GeneratorLabel

        public func draw(in testCase: borrowing TestCase) throws -> Value {
            values[try testCase.integer(in: 0...(values.count - 1))]
        }
    }

    public struct OneOf<Value>: Generator {
        var generators: [any Generator<Value>]
        public var label: GeneratorLabel

        public func draw(in testCase: borrowing TestCase) throws -> Value {
            let index = try testCase.integer(in: 0...(generators.count - 1))
            return try testCase.drawSilently(generators[index])
        }
    }
}

// MARK: - Composition

extension Generators {
    public struct Mapped<Base: Generator, Value>: Generator {
        var base: Base
        var transform: (Base.Value) throws -> Value
        public var label: GeneratorLabel

        public func draw(in testCase: borrowing TestCase) throws -> Value {
            try transform(testCase.drawSilently(base))
        }
    }

    public struct FlatMapped<Base: Generator, Next: Generator>: Generator {
        var base: Base
        var transform: (Base.Value) throws -> Next
        public var label: GeneratorLabel

        public func draw(in testCase: borrowing TestCase) throws -> Next.Value {
            let next = try transform(testCase.drawSilently(base))
            return try testCase.drawSilently(next)
        }
    }

    public struct Filtered<Base: Generator>: Generator {
        var base: Base
        var predicate: (Base.Value) throws -> Bool
        public var label: GeneratorLabel

        public func draw(in testCase: borrowing TestCase) throws -> Base.Value {
            for _ in 0..<HEGEL_FILTER_ATTEMPTS {
                let accepted = try testCase.attempt(label: filterAttemptLabel) {
                    let value = try testCase.drawSilently(base)
                    return try predicate(value) ? value : nil
                }
                if let accepted {
                    return accepted
                }
            }
            throw TestControl.invalid
        }
    }

    public struct Optionals<Base: Generator>: Generator {
        var base: Base
        var probability: Double
        public var label: GeneratorLabel

        public func draw(in testCase: borrowing TestCase) throws -> Base.Value? {
            guard try testCase.boolean(probability: probability) else { return nil }
            return try testCase.drawSilently(base)
        }
    }
}

private let filterAttemptLabel = GeneratorLabel("hegel-swift.filter.attempt")

extension Generator {
    /// Transforms generated values without changing their choices.
    public func map<NewValue>(
        _ transform: @escaping (Value) throws -> NewValue
    ) -> Generators.Mapped<Self, NewValue> {
        .init(
            base: self,
            transform: transform,
            label: GeneratorLabel("hegel-swift.map", components: [label]),
        )
    }

    /// Chooses a subsequent generator from the generated value.
    public func flatMap<Next: Generator>(
        _ transform: @escaping (Value) throws -> Next
    ) -> Generators.FlatMapped<Self, Next> {
        .init(
            base: self,
            transform: transform,
            label: GeneratorLabel("hegel-swift.flatMap", components: [label]),
        )
    }

    /// Keeps only values accepted by the predicate.
    /// Each draw tries the original generator up to three times before rejecting the test case.
    public func filter(
        _ predicate: @escaping (Value) throws -> Bool
    ) -> Generators.Filtered<Self> {
        .init(
            base: self,
            predicate: predicate,
            label: GeneratorLabel("hegel-swift.filter", components: [label]),
        )
    }

    /// Generates either no value or a value from this generator.
    public func optional(
        probabilityOfSome probability: Double = 0.5
    ) -> Generators.Optionals<Self> {
        precondition((0...1).contains(probability))
        return .init(
            base: self,
            probability: probability,
            label: GeneratorLabel("hegel-swift.optional", components: [label]),
        )
    }
}
