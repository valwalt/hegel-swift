/// A recipe for values whose choices are supplied by Hegel.
///
/// Draw values with `TestCase.draw(_:)`, which reports each value with a
/// failing test case, or with `TestCase.drawSilently(_:)`. Either groups the
/// draw's choices in a span labelled with the generator's `label`. A generator
/// built from other generators draws them through the test case too, so each
/// component's choices get a span of their own.
///
/// A generator prints each value's representation as it draws it. Generators
/// that compute their values, such as integers, strings, `map`, `constant`,
/// `sampled`, and `Gen`, print the value's debug representation. Generators
/// that assemble values from components, such as collections, tuples,
/// `optional`, `filter`, `flatMap`, and `recursive`, print each component
/// through its own generator. `oneOf` and `AnyGenerator` print through the
/// generator they hold. Change how a generator prints with `printed(with:)`
/// or `printedByReflection()`.
///
/// Hegel searches with silent draws and replays failures with printing ones.
/// A silent draw runs the same `draw(in:printingTo:)` with a printer that
/// discards everything, so both make the same choices. Skip formatting done
/// only for printing when `Printer.shouldPrint` is false.
public protocol Generator<Value> {
    associatedtype Value

    /// Identifies the drawing recipe, including the labels of its components.
    ///
    /// The default label is derived from the conforming type's name, which suits a
    /// generator with no component generators.
    var label: GeneratorLabel { get }

    /// Produces a value, printing its representation to `printer`.
    ///
    /// Called inside this generator's span by `TestCase.draw(_:printingTo:)`,
    /// and by `TestCase.drawSilently(_:)` with a discarding printer. Draw
    /// components through `TestCase.draw(_:printingTo:)` too.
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

    /// Erases the recipe's concrete type while retaining its identity, draws, and printing.
    public func eraseToAnyGenerator() -> AnyGenerator<Value> {
        AnyGenerator(self)
    }
}

/// Concrete generator recipes returned by the static factories on `Generator`.
public enum Generators {}

// MARK: - AnyGenerator

/// An explicitly type-erased generator, for dynamic branches and heterogeneous storage.
///
/// Erasing a generator keeps how it prints.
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
