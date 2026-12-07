/// A recipe for values whose choices are supplied by Hegel.
///
/// Draw values with `TestCase.draw(_:)`, which groups each draw's choices in a
/// span labelled with the generator's `label`. A generator built from other
/// generators draws them through `TestCase.drawSilently(_:)`, so each
/// component's choices get a span of their own.
public protocol Generator<Value> {
    associatedtype Value

    /// Identifies the drawing recipe, including the labels of its components.
    ///
    /// The default label is derived from the conforming type's name, which suits a
    /// generator with no component generators.
    var label: GeneratorLabel { get }

    /// Produces a value. Called by `TestCase.draw(_:)` inside this generator's span.
    func draw(in testCase: borrowing TestCase) throws -> Value
}

extension Generator {
    public var label: GeneratorLabel {
        GeneratorLabel(String(reflecting: Self.self))
    }

    /// Erases the recipe's concrete type while retaining its identity and draws.
    public func eraseToAnyGenerator() -> AnyGenerator<Value> {
        AnyGenerator(self)
    }
}

/// Concrete generator recipes returned by the static factories on `Generator`.
public enum Generators {}

/// An explicitly type-erased generator, for dynamic branches and heterogeneous storage.
public struct AnyGenerator<Value>: Generator {
    public var label: GeneratorLabel
    private var body: (borrowing TestCase) throws -> Value

    public init(_ generator: some Generator<Value>) {
        label = generator.label
        // Erasure forwards without drawing anything itself, so it adds no span.
        body = { testCase in try generator.draw(in: testCase) }
    }

    init(label: GeneratorLabel, body: @escaping (borrowing TestCase) throws -> Value) {
        self.label = label
        self.body = body
    }

    public func draw(in testCase: borrowing TestCase) throws -> Value {
        try body(testCase)
    }
}
