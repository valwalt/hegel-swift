import CHegel

// MARK: - Collections

extension Generators {
    public struct Arrays<Element: Generator>: Generator {
        var element: Element
        var size: ValidatedSizeBounds
        /// Makes a check, fresh for each array, that admits an element only
        /// when no element before it has the same key.
        var uniqueness: (() -> (Element.Value) -> Bool)?
        public var label: GeneratorLabel

        /// Draws an array, printing each element through its generator, and
        /// nothing for a duplicate.
        public func draw(
            in testCase: borrowing TestCase,
            printingTo printer: inout Printer,
        ) throws -> [Element.Value] {
            let collection = try CollectionHandle(in: testCase, size: size)
            let admits = uniqueness?()
            return try printer.group(open: "[", close: "]") { printer in
                var elements: [Element.Value] = []
                while try collection.hasMore(in: testCase) {
                    guard let admits else {
                        if !elements.isEmpty {
                            printer.separator()
                        }
                        elements.append(
                            try testCase.draw(element, printingTo: &printer)
                        )
                        continue
                    }
                    let new = try printer.speculating { printer -> Element.Value? in
                        if !elements.isEmpty {
                            printer.separator()
                        }
                        let value = try testCase.draw(element, printingTo: &printer)
                        return admits(value) ? value : nil
                    }
                    if let new {
                        elements.append(new)
                    } else {
                        try collection.reject(in: testCase)
                    }
                }
                return elements
            }
        }

        /// Generates arrays in which no two elements have the same key.
        public func uniqued<Key: Hashable>(on key: @escaping (Element.Value) -> Key) -> Self {
            var arrays = self
            arrays.uniqueness = {
                var keys: Set<Key> = []
                return { keys.insert(key($0)).inserted }
            }
            return arrays
        }
    }

    public struct Sets<Element: Generator>: Generator where Element.Value: Hashable {
        var element: Element
        var size: ValidatedSizeBounds
        public var label: GeneratorLabel

        /// Draws a set, printing each element through its generator, and
        /// nothing for a duplicate.
        public func draw(
            in testCase: borrowing TestCase,
            printingTo printer: inout Printer,
        ) throws -> Set<Element.Value> {
            let collection = try CollectionHandle(in: testCase, size: size)
            return try printer.group(open: "Set([", close: "])") { printer in
                var elements: Set<Element.Value> = []
                while try collection.hasMore(in: testCase) {
                    let new = try printer.speculating { printer -> Element.Value? in
                        if !elements.isEmpty {
                            printer.separator()
                        }
                        let value = try testCase.draw(element, printingTo: &printer)
                        return elements.contains(value) ? nil : value
                    }
                    if let new {
                        elements.insert(new)
                    } else {
                        try collection.reject(in: testCase)
                    }
                }
                return elements
            }
        }
    }

    public struct Dictionaries<Key: Generator, Element: Generator>: Generator
    where Key.Value: Hashable {
        var keys: Key
        var values: Element
        var size: ValidatedSizeBounds
        public var label: GeneratorLabel

        /// Draws a dictionary, printing each key and value through its
        /// generator, and nothing for a duplicate key.
        public func draw(
            in testCase: borrowing TestCase,
            printingTo printer: inout Printer,
        ) throws -> [Key.Value: Element.Value] {
            let collection = try CollectionHandle(in: testCase, size: size)
            return try printer.group(open: "[", close: "]") { printer in
                var dictionary: [Key.Value: Element.Value] = [:]
                while try collection.hasMore(in: testCase) {
                    let key = try printer.speculating { printer -> Key.Value? in
                        if !dictionary.isEmpty {
                            printer.separator()
                        }
                        let key = try testCase.draw(keys, printingTo: &printer)
                        return dictionary.index(forKey: key) == nil ? key : nil
                    }
                    guard let key else {
                        try collection.reject(in: testCase)
                        continue
                    }
                    printer.text(": ")
                    dictionary[key] = try testCase.draw(values, printingTo: &printer)
                }
                if dictionary.isEmpty {
                    printer.text(":")
                }
                return dictionary
            }
        }
    }
}

extension Generators {
    public struct Permutations<Value>: Generator {
        var values: [Value]
        public var label: GeneratorLabel

        public func draw(
            in testCase: borrowing TestCase,
            printingTo printer: inout Printer,
        ) throws -> [Value] {
            // Each position takes one of the values not yet placed, so the
            // permutation shrinks toward the supplied order.
            let collection = try CollectionHandle(
                in: testCase,
                size: ValidatedSizeBounds(minimum: values.count, maximum: values.count),
            )
            var remaining = values
            var permutation: [Value] = []
            while !remaining.isEmpty, try collection.hasMore(in: testCase) {
                let index = try testCase.integer(in: 0...(remaining.count - 1))
                permutation.append(remaining.remove(at: index))
            }
            printer.text(reflecting: permutation)
            return permutation
        }
    }
}

extension Generators.Arrays where Element.Value: Hashable {
    /// Generates arrays in which no element repeats.
    public func uniqued() -> Self {
        uniqued { $0 }
    }
}

// MARK: - Fixed products

extension Generators {
    public struct InlineArrays<let count: Int, Element: Generator>: Generator {
        var element: Element
        public var label: GeneratorLabel

        /// Draws an inline array, printing each element through its generator.
        public func draw(
            in testCase: borrowing TestCase,
            printingTo printer: inout Printer,
        ) throws -> [count of Element.Value] {
            try printer.group(open: "[", close: "]") { printer in
                try [count of Element.Value] { index in
                    if index > 0 {
                        printer.separator()
                    }
                    return try testCase.draw(element, printingTo: &printer)
                }
            }
        }
    }

    public struct Tuple<Value, each Element: Generator>: Generator {
        var elements: (repeat each Element)
        public var label: GeneratorLabel
        // Value duplicates the element pack's values because Swift 6.4 cannot match
        // `(repeat (each Element).Value)` against a concrete tuple in an opaque type.
        var pack: ((repeat (each Element).Value)) -> Value

        /// Draws a tuple, printing each element through its generator.
        public func draw(
            in testCase: borrowing TestCase,
            printingTo printer: inout Printer,
        ) throws -> Value {
            try printer.group(open: "(", close: ")") { printer in
                var drawn = 0
                func draw<Component: Generator>(
                    _ component: Component
                ) throws -> Component.Value {
                    if drawn > 0 {
                        printer.separator()
                    }
                    drawn += 1
                    return try testCase.draw(component, printingTo: &printer)
                }
                return pack((repeat try draw(each elements)))
            }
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
