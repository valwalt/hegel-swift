/// A recipe for values whose choices are supplied by Hegel.
public protocol Generator<Value> {
    associatedtype Value

    /// Identifies the recipe to the shrinker, including its components' labels.
    ///
    /// Defaults to the conforming type's name, which suits a generator without
    /// components.
    var label: GeneratorLabel { get }

    /// Produces a value, printing it to `printer`.
    ///
    /// Draw each component through `TestCase.draw(_:printingTo:)`, which gives
    /// its choices a span of their own. Silent draws pass a discarding printer,
    /// so skip formatting that only printing needs when `Printer.shouldPrint`
    /// is false.
    func draw(in testCase: borrowing TestCase, printingTo printer: inout Printer) throws -> Value
}

extension Generator {
    public var label: GeneratorLabel {
        GeneratorLabel(String(reflecting: Self.self))
    }

    /// Draws without printing, in the caller's span.
    func draw(in testCase: borrowing TestCase) throws -> Value {
        var printer = Printer.discarding
        return try draw(in: testCase, printingTo: &printer)
    }

    public func eraseToAnyGenerator() -> AnyGenerator<Value> {
        AnyGenerator(self)
    }
}

/// Concrete generator recipes returned by the static factories on `Generator`.
public enum Generators {}

// MARK: - AnyGenerator

/// A type-erased generator, for dynamic branches and heterogeneous storage.
public struct AnyGenerator<Value>: Generator {
    public var label: GeneratorLabel
    private var body: (borrowing TestCase, inout Printer) throws -> Value

    public init(_ generator: some Generator<Value>) {
        if let generator = generator as? Self {
            self = generator
            return
        }
        label = generator.label
        // Erasure forwards without drawing anything itself, so it adds no span.
        body = { testCase, printer in
            try generator.draw(in: testCase, printingTo: &printer)
        }
    }

    init(
        label: GeneratorLabel,
        body: @escaping (borrowing TestCase, inout Printer) throws -> Value,
    ) {
        self.label = label
        self.body = body
    }

    public func draw(
        in testCase: borrowing TestCase,
        printingTo printer: inout Printer,
    ) throws -> Value {
        try body(testCase, &printer)
    }
}
