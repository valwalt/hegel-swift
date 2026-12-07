// MARK: - Collections

extension Generators {
    public struct Arrays<Element: Generator>: Generator {
        var element: Element
        var size: ValidatedSizeBounds
        public var label: GeneratorLabel

        public func draw(in testCase: borrowing TestCase) throws -> [Element.Value] {
            try testCase.array(of: element, size: size)
        }
    }

    public struct Sets<Element: Generator>: Generator where Element.Value: Hashable {
        var element: Element
        var size: ValidatedSizeBounds
        public var label: GeneratorLabel

        public func draw(in testCase: borrowing TestCase) throws -> Set<Element.Value> {
            try testCase.set(of: element, size: size)
        }
    }

    public struct Dictionaries<Key: Generator, Element: Generator>: Generator
    where Key.Value: Hashable {
        var keys: Key
        var values: Element
        var size: ValidatedSizeBounds
        public var label: GeneratorLabel

        public func draw(in testCase: borrowing TestCase) throws -> [Key.Value: Element.Value] {
            try testCase.dictionary(keys: keys, values: values, size: size)
        }
    }
}

// MARK: - Fixed products

extension Generators {
    public struct InlineArrays<let count: Int, Element: Generator>: Generator {
        var element: Element
        public var label: GeneratorLabel

        public func draw(in testCase: borrowing TestCase) throws -> [count of Element.Value] {
            try [count of Element.Value] { _ in try testCase.drawSilently(element) }
        }
    }

    public struct Tuple<Value, each Element: Generator>: Generator {
        var elements: (repeat each Element)
        public var label: GeneratorLabel
        // Value duplicates the element pack's values because Swift 6.4 cannot match
        // `(repeat (each Element).Value)` against a concrete tuple in an opaque type.
        var pack: ((repeat (each Element).Value)) -> Value

        public func draw(in testCase: borrowing TestCase) throws -> Value {
            pack((repeat try testCase.drawSilently(each elements)))
        }
    }
}
