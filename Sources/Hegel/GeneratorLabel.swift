import CHegel

/// Identifies a generator to the shrinker.
///
/// The engine treats spans with equal labels as drawn by the same generator,
/// and so as candidates for swapping, duplicating, and reordering. Generators
/// that draw the same shape of value should share a label; generators that
/// draw different shapes should not. A label only needs to be stable within a
/// single test case.
public struct GeneratorLabel: Hashable, Sendable {
    package var rawValue: UInt64

    /// The label of a generator with no component generators.
    ///
    /// Prefix the name with your library's name to keep it clear of Hegel's own labels.
    public init(_ name: String) {
        precondition(!name.utf8.contains(0), "A generator label name cannot contain a NUL byte.")
        var label: UInt64 = 0
        let result = name.withCString { name in
            unsafe hegel_label_from_name(nil, name, &label)
        }
        precondition(result == HEGEL_OK)
        rawValue = label
    }

    /// The label of a generator built from component generators.
    ///
    /// Pass the components in the order the generator draws them, so that, say,
    /// arrays of integers and arrays of strings get different labels.
    public init(_ name: String, components: [Self]) {
        self.init(combining: [Self(name)] + components)
    }

    /// Combines labels in order. Combining a single label does not return it unchanged.
    public init(combining labels: [Self]) {
        var label: UInt64 = 0
        let result = labels.map(\.rawValue).withUnsafeBufferPointer { labels in
            unsafe hegel_label_combine(nil, labels.baseAddress, labels.count, &label)
        }
        precondition(result == HEGEL_OK)
        rawValue = label
    }
}
