/// Optional inclusive or exclusive endpoints for generated values.
///
/// Swift's closed, half-open, lower-bounded, and upper-bounded range types
/// all conform. An integer represents one exact value.
public protocol RangeBounds<Bound> {
    associatedtype Bound: Comparable

    var _lowerEndpoint: (value: Bound, isInclusive: Bool)? { get }
    var _upperEndpoint: (value: Bound, isInclusive: Bool)? { get }
}

extension Int: RangeBounds {
    public var _lowerEndpoint: (value: Int, isInclusive: Bool)? {
        (self, true)
    }

    public var _upperEndpoint: (value: Int, isInclusive: Bool)? {
        (self, true)
    }
}

extension ClosedRange: RangeBounds {
    public var _lowerEndpoint: (value: Bound, isInclusive: Bool)? {
        (lowerBound, true)
    }

    public var _upperEndpoint: (value: Bound, isInclusive: Bool)? {
        (upperBound, true)
    }
}

extension Range: RangeBounds {
    public var _lowerEndpoint: (value: Bound, isInclusive: Bool)? {
        (lowerBound, true)
    }

    public var _upperEndpoint: (value: Bound, isInclusive: Bool)? {
        precondition(!isEmpty)
        return (upperBound, false)
    }
}

extension PartialRangeFrom: RangeBounds {
    public var _lowerEndpoint: (value: Bound, isInclusive: Bool)? {
        (lowerBound, true)
    }

    public var _upperEndpoint: (value: Bound, isInclusive: Bool)? {
        nil
    }
}

extension PartialRangeThrough: RangeBounds {
    public var _lowerEndpoint: (value: Bound, isInclusive: Bool)? {
        nil
    }

    public var _upperEndpoint: (value: Bound, isInclusive: Bool)? {
        (upperBound, true)
    }
}

extension PartialRangeUpTo: RangeBounds {
    public var _lowerEndpoint: (value: Bound, isInclusive: Bool)? {
        nil
    }

    public var _upperEndpoint: (value: Bound, isInclusive: Bool)? {
        (upperBound, false)
    }
}

struct ValidatedSizeBounds {
    var minimum: Int
    var maximum: Int?

    init(minimum: Int = 0, maximum: Int? = nil) {
        precondition(minimum >= 0)
        if let maximum {
            precondition(maximum >= minimum)
        }
        self.minimum = minimum
        self.maximum = maximum
    }

    init(_ bounds: some RangeBounds<Int>) {
        self.init(
            minimum: inclusiveLowerBound(
                bounds._lowerEndpoint,
                default: 0,
            ),
            maximum: inclusiveUpperBound(bounds._upperEndpoint),
        )
    }

    /// The maximum size of a collection, which is unbounded unless given.
    var cMaximum: UInt64 {
        maximum.map(UInt64.init) ?? UInt64.max
    }

    /// The maximum size of text or bytes. Without one, libhegel applies its
    /// default budget, which no `Int` maximum can be mistaken for.
    var cTextMaximum: UInt64 {
        maximum.map(UInt64.init) ?? defaultTextMaximum
    }
}

/// `HEGEL_MAX_SIZE_DEFAULT`, whose `UINT64_MAX - 1` definition Swift cannot import.
private let defaultTextMaximum = UInt64.max - 1

func inclusiveLowerBound<Bound: FixedWidthInteger>(
    _ endpoint: (value: Bound, isInclusive: Bool)?,
    default defaultValue: Bound,
) -> Bound {
    guard let endpoint else {
        return defaultValue
    }
    guard !endpoint.isInclusive else {
        return endpoint.value
    }
    let (value, overflow) = endpoint.value.addingReportingOverflow(1)
    precondition(!overflow)
    return value
}

func inclusiveUpperBound<Bound: FixedWidthInteger>(
    _ endpoint: (value: Bound, isInclusive: Bool)?
) -> Bound? {
    guard let endpoint else {
        return nil
    }
    guard !endpoint.isInclusive else {
        return endpoint.value
    }
    let (value, overflow) = endpoint.value.subtractingReportingOverflow(1)
    precondition(!overflow)
    return value
}
