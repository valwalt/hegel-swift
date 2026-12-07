/// A generator built from an imperative sequence of draws.
///
/// The draws are part of the built value, so they are not reported on their
/// own: the value prints its debug representation.
public struct Gen<Value>: Generator {
    public var label: GeneratorLabel
    private var body: (borrowing TestCase) throws -> Value

    /// The declaration site identifies this recipe to the shrinker. Supply a unique
    /// `name` to share its identity across declaration sites or source rearrangements.
    public init(
        name: String? = nil,
        fileID: StaticString = #fileID,
        line: UInt = #line,
        column: UInt = #column,
        _ draw: @escaping (borrowing TestCase) throws -> Value,
    ) {
        label = GeneratorLabel(
            "hegel-swift.gen<\(String(describing: Value.self))>:\(name ?? "\(fileID):\(line):\(column)")"
        )
        body = draw
    }

    public func draw(
        in testCase: borrowing TestCase,
        printingTo printer: inout Printer,
    ) throws -> Value {
        let value = try body(testCase)
        printer.text(reflecting: value)
        return value
    }
}
