import CHegel

// MARK: - Simple recipes

extension Generators {
    public struct Constant<Value>: Generator {
        var value: Value
        public var label: GeneratorLabel

        public func draw(
            in testCase: borrowing TestCase,
            printingTo printer: inout Printer,
        ) -> Value {
            printer.text(reflecting: value)
            return value
        }
    }

    public struct Sampled<Value>: Generator {
        var values: [Value]
        public var label: GeneratorLabel

        public func draw(
            in testCase: borrowing TestCase,
            printingTo printer: inout Printer,
        ) throws -> Value {
            let value = values[try testCase.integer(in: 0...(values.count - 1))]
            printer.text(reflecting: value)
            return value
        }
    }

    public struct OneOf<Value>: Generator {
        // Erasure keeps how each generator prints.
        var generators: [AnyGenerator<Value>]
        public var label: GeneratorLabel

        public func draw(
            in testCase: borrowing TestCase,
            printingTo printer: inout Printer,
        ) throws -> Value {
            let index = try testCase.integer(in: 0...(generators.count - 1))
            return try testCase.draw(generators[index], printingTo: &printer)
        }
    }
}

// MARK: - Composition

extension Generators {
    public struct Mapped<Base: Generator, Value>: Generator {
        var base: Base
        var transform: (Base.Value) throws -> Value
        public var label: GeneratorLabel

        public func draw(
            in testCase: borrowing TestCase,
            printingTo printer: inout Printer,
        ) throws -> Value {
            let value = try transform(testCase.drawSilently(base))
            printer.text(reflecting: value)
            return value
        }
    }

    public struct FlatMapped<Base: Generator, Next: Generator>: Generator {
        var base: Base
        var transform: (Base.Value) throws -> Next
        public var label: GeneratorLabel

        /// Draws a value, printing the generator chosen from the first value.
        public func draw(
            in testCase: borrowing TestCase,
            printingTo printer: inout Printer,
        ) throws -> Next.Value {
            let next = try transform(testCase.drawSilently(base))
            return try testCase.draw(next, printingTo: &printer)
        }
    }

    public struct Filtered<Base: Generator>: Generator {
        var base: Base
        var predicate: (Base.Value) throws -> Bool
        public var label: GeneratorLabel

        /// Draws an accepted value, printing only the accepted attempt.
        public func draw(
            in testCase: borrowing TestCase,
            printingTo printer: inout Printer,
        ) throws -> Base.Value {
            for _ in 0..<HEGEL_FILTER_ATTEMPTS {
                let accepted = try printer.speculating { printer in
                    try testCase.attempt(label: filterAttemptLabel) {
                        let value = try testCase.draw(base, printingTo: &printer)
                        return try predicate(value) ? value : nil
                    }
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

        /// Draws an optional value, printed as `nil` or `Optional(value)`.
        public func draw(
            in testCase: borrowing TestCase,
            printingTo printer: inout Printer,
        ) throws -> Base.Value? {
            guard try testCase.boolean(probability: probability) else {
                printer.text("nil")
                return nil
            }
            return try printer.group(open: "Optional(", close: ")") { printer in
                try testCase.draw(base, printingTo: &printer)
            }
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

// MARK: - Printing

extension Generators {
    public struct PrintedWith<Base: Generator>: Generator {
        var base: Base
        var print: (Base.Value, inout Printer) -> Void

        public var label: GeneratorLabel { base.label }

        public func draw(
            in testCase: borrowing TestCase,
            printingTo printer: inout Printer,
        ) throws -> Base.Value {
            // Forwards without drawing anything itself, so it adds no span.
            let value = try base.draw(in: testCase)
            if printer.shouldPrint {
                print(value, &printer)
            }
            return value
        }
    }

    public struct PrintedByReflection<Base: Generator>: Generator {
        var base: Base

        public var label: GeneratorLabel { base.label }

        public func draw(
            in testCase: borrowing TestCase,
            printingTo printer: inout Printer,
        ) throws -> Base.Value {
            let value = try base.draw(in: testCase)
            printer.text(reflecting: value)
            return value
        }
    }

    public struct PrintedAsCall<Base: Generator, Value>: Generator {
        var base: Base
        var transform: (Base.Value) throws -> Value
        var open: String
        public var label: GeneratorLabel

        public func draw(
            in testCase: borrowing TestCase,
            printingTo printer: inout Printer,
        ) throws -> Value {
            let input = try printer.group(open: open, close: ")") { printer in
                try testCase.draw(base, printingTo: &printer)
            }
            return try transform(input)
        }
    }
}

extension Generator {
    /// Prints each drawn value with `print`, rather than as the generator would.
    ///
    /// Use it to mask a secret, to print a type whose debug representation is
    /// unhelpful, or to print how a value was built rather than the value.
    ///
    ///     let token = try testCase.draw(.strings.printed { _, printer in
    ///         printer.text("<token>")
    ///     })
    public func printed(
        with print: @escaping (Value, inout Printer) -> Void
    ) -> Generators.PrintedWith<Self> {
        .init(base: self, print: print)
    }

    /// Prints each drawn value's debug representation, `String(reflecting:)`,
    /// rather than as the generator would.
    public func printedByReflection() -> Generators.PrintedByReflection<Self> {
        .init(base: self)
    }
}

extension Generators.Mapped {
    /// Prints the drawn input wrapped in a call of `function`, rather than the
    /// mapped value: `function(input)`.
    ///
    /// The mapped value's debug representation may not say how it came about.
    /// Its constructor's name cannot be recovered from the transform, so name
    /// it here:
    ///
    ///     let celsius = try testCase.draw(.floats.map(Celsius.init).printed(asCall: "Celsius"))
    ///
    /// A failing test case then reports `let draw1 = Celsius(21.5)`.
    public func printed(asCall function: String) -> Generators.PrintedAsCall<Base, Value> {
        precondition(!function.isEmpty, "A printed call needs a function name.")
        return .init(base: base, transform: transform, open: "\(function)(", label: label)
    }
}
