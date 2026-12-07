// MARK: - Numbers

extension Generators {
    public struct Integers<Value: FixedWidthInteger>: Generator {
        var range: ClosedRange<Value>
        public var label: GeneratorLabel

        public func draw(in testCase: borrowing TestCase) throws -> Value {
            try testCase.integer(in: range)
        }
    }

    public struct Booleans: Generator {
        var probability: Double
        public var label: GeneratorLabel

        public func draw(in testCase: borrowing TestCase) throws -> Bool {
            try testCase.boolean(probability: probability)
        }
    }

    public struct Floats<Value: BinaryFloatingPoint>: Generator {
        var options: FloatingPointOptions<Value>
        public var label: GeneratorLabel

        public func draw(in testCase: borrowing TestCase) throws -> Value {
            try testCase.float(options)
        }
    }
}

struct FloatingPointOptions<Value: BinaryFloatingPoint> {
    var width: UInt32
    var minimum: Value
    var maximum: Value
    var allowingNaN: Bool
    var allowingInfinity: Bool
    var allowingSubnormal: Bool
    var excludingMinimum: Bool
    var excludingMaximum: Bool

    init(
        in range: some RangeBounds<Value>,
        allowingNaN: Bool?,
        allowingInfinity: Bool?,
        allowingSubnormal: Bool,
    ) {
        // Hegel draws IEEE 754 binary32 and binary64 values.
        switch (Value.exponentBitCount, Value.significandBitCount) {
        case (8, 23): width = 32
        case (11, 52): width = 64
        default: preconditionFailure("Hegel generates only Float and Double values.")
        }
        let lower = range.lowerEndpoint
        let upper = range.upperEndpoint
        minimum = lower?.value ?? -.infinity
        maximum = upper?.value ?? .infinity
        precondition(!minimum.isNaN && !maximum.isNaN)
        precondition(minimum <= maximum)
        precondition(
            minimum < maximum || (lower?.isInclusive != false && upper?.isInclusive != false)
        )
        self.allowingNaN = allowingNaN ?? false
        self.allowingInfinity = allowingInfinity ?? (lower == nil || upper == nil)
        self.allowingSubnormal = allowingSubnormal
        excludingMinimum = lower?.isInclusive == false
        excludingMaximum = upper?.isInclusive == false
    }
}

// MARK: - Bytes and text

extension Generators {
    public struct Bytes: Generator {
        var size: ValidatedSizeBounds
        public var label: GeneratorLabel

        public func draw(in testCase: borrowing TestCase) throws -> [UInt8] {
            try testCase.bytes(size: size)
        }
    }

    public struct Strings: Generator {
        var specification: Result<StringGeneratorHandle, any Error>
        public var label: GeneratorLabel

        public func draw(in testCase: borrowing TestCase) throws -> String {
            try testCase.string(using: specification.get())
        }
    }

    public struct UnicodeScalars: Generator {
        var specification: Result<StringGeneratorHandle, any Error>
        public var label: GeneratorLabel

        public func draw(in testCase: borrowing TestCase) throws -> Unicode.Scalar {
            let string = try testCase.string(using: specification.get())
            guard let scalar = string.unicodeScalars.first else {
                throw HegelError("Hegel generated an empty Unicode scalar.")
            }
            return scalar
        }
    }
}
