import CHegel

// MARK: - Collections

extension Generators {
    public struct Arrays<Element: Generator>: Generator {
        var element: Element
        var size: ValidatedSizeBounds
        public var label: GeneratorLabel

        public func draw(in testCase: borrowing TestCase) throws -> [Element.Value] {
            let collection = try CollectionHandle(in: testCase, size: size)
            var elements: [Element.Value] = []
            while try collection.hasMore(in: testCase) {
                elements.append(try testCase.drawSilently(element))
            }
            return elements
        }
    }

    public struct Sets<Element: Generator>: Generator where Element.Value: Hashable {
        var element: Element
        var size: ValidatedSizeBounds
        public var label: GeneratorLabel

        public func draw(in testCase: borrowing TestCase) throws -> Set<Element.Value> {
            let collection = try CollectionHandle(in: testCase, size: size)
            var elements: Set<Element.Value> = []
            while try collection.hasMore(in: testCase) {
                if !elements.insert(try testCase.drawSilently(element)).inserted {
                    try collection.reject(in: testCase)
                }
            }
            return elements
        }
    }

    public struct Dictionaries<Key: Generator, Element: Generator>: Generator
    where Key.Value: Hashable {
        var keys: Key
        var values: Element
        var size: ValidatedSizeBounds
        public var label: GeneratorLabel

        public func draw(in testCase: borrowing TestCase) throws -> [Key.Value: Element.Value] {
            let collection = try CollectionHandle(in: testCase, size: size)
            var dictionary: [Key.Value: Element.Value] = [:]
            while try collection.hasMore(in: testCase) {
                let key = try testCase.drawSilently(keys)
                guard dictionary.index(forKey: key) == nil else {
                    try collection.reject(in: testCase)
                    continue
                }
                dictionary[key] = try testCase.drawSilently(values)
            }
            return dictionary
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

// MARK: - CollectionHandle

/// A libhegel collection, which decides when a variable-size draw stops.
@safe
struct CollectionHandle: ~Copyable {
    private var rawValue: OpaquePointer

    init(in testCase: borrowing TestCase, size: ValidatedSizeBounds) throws {
        var collection: OpaquePointer?
        try testCase.checkDraw(
            unsafe hegel_new_collection(
                testCase.context.handle,
                testCase.handle,
                UInt64(size.minimum),
                size.cMaximum,
                &collection,
            )
        )
        guard let collection = unsafe collection else {
            throw HegelError("Hegel returned an empty collection handle.")
        }
        unsafe rawValue = collection
    }

    deinit {
        _ = unsafe hegel_collection_free(nil, rawValue)
    }

    /// Whether the collection draws another element.
    func hasMore(in testCase: borrowing TestCase) throws -> Bool {
        var more = false
        try testCase.checkDraw(
            unsafe hegel_collection_more(
                testCase.context.handle,
                testCase.handle,
                rawValue,
                &more,
            )
        )
        return more
    }

    /// Rejects the element just drawn, such as a duplicate, without counting it.
    func reject(in testCase: borrowing TestCase) throws {
        try testCase.checkDraw(
            unsafe hegel_collection_reject(
                testCase.context.handle,
                testCase.handle,
                rawValue,
                nil,
            )
        )
    }
}
