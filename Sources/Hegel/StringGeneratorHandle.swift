import CHegel

/// A libhegel string generator, built once and drawn from by every test case.
@safe
final class StringGeneratorHandle {
    var context: Context
    var handle: OpaquePointer

    /// Builds a generator with one of libhegel's string generator constructors.
    private init(
        _ construct: (OpaquePointer, UnsafeMutablePointer<OpaquePointer?>) throws -> hegel_result_t
    ) throws {
        let context = try Context()
        var handle: OpaquePointer?
        try context.check(unsafe construct(context.handle, &handle))
        guard let handle = unsafe handle else {
            throw HegelError("Hegel returned an empty string generator.")
        }
        self.context = consume context
        unsafe self.handle = handle
    }

    deinit {
        _ = unsafe hegel_string_generator_free(context.handle, handle)
    }

    static func text(
        size: ValidatedSizeBounds,
        alphabet: Alphabet = .unicode,
    ) throws -> StringGeneratorHandle {
        let (categories, excludedCategories): ([hegel_string_t]?, [hegel_string_t]) =
            switch alphabet.categories {
            case .including(let categories):
                unsafe (categories.map { unsafe $0.abbreviation.hegelString }, [])
            case .excluding(let categories):
                unsafe (nil, categories.map { unsafe $0.abbreviation.hegelString })
            }
        return try alphabet.codec.name.withHegelStringPointer { codec in
            try alphabet.included.withHegelString { included in
                try alphabet.excluded.withHegelString { excluded in
                    try unsafe categories.withHegelList { categories, categoriesCount in
                        try unsafe excludedCategories.withHegelList {
                            excludedCategories,
                            excludedCount in
                            try unsafe StringGeneratorHandle { context, handle in
                                unsafe hegel_string_generator_text(
                                    context,
                                    UInt64(size.minimum),
                                    size.cTextMaximum,
                                    codec,
                                    alphabet.scalars.lowerBound.value,
                                    alphabet.scalars.upperBound.value,
                                    categories,
                                    categoriesCount,
                                    excludedCategories,
                                    excludedCount,
                                    included,
                                    excluded,
                                    handle,
                                )
                            }
                        }
                    }
                }
            }
        }
    }

    /// Generates strings that match `pattern` in Python `re` syntax, entirely
    /// or anywhere within them.
    static func regex(
        _ pattern: String,
        fullMatch: Bool,
        alphabet: Alphabet?,
    ) throws -> StringGeneratorHandle {
        // An empty size admits an empty alphabet, which leaves a match no
        // padding.
        let alphabet = try alphabet.map { try text(size: .init(maximum: 0), alphabet: $0) }
        return try pattern.withHegelString { pattern in
            try unsafe StringGeneratorHandle { context, handle in
                unsafe hegel_string_generator_regex(
                    context,
                    pattern,
                    fullMatch,
                    alphabet?.handle,
                    handle,
                )
            }
        }
    }

    static func emails() throws -> StringGeneratorHandle {
        unsafe try StringGeneratorHandle { unsafe hegel_string_generator_email($0, $1) }
    }

    static func urls() throws -> StringGeneratorHandle {
        unsafe try StringGeneratorHandle { unsafe hegel_string_generator_url($0, $1) }
    }

    static func domains(maxLength: Int) throws -> StringGeneratorHandle {
        unsafe try StringGeneratorHandle {
            unsafe hegel_string_generator_domain($0, UInt64(maxLength), $1)
        }
    }
}

extension Alphabet.Codec {
    /// The codec's name in libhegel, or nil for every scalar.
    fileprivate var name: String? {
        switch self {
        case .ascii: "ascii"
        case .latin1: "latin-1"
        case .utf8: nil
        }
    }
}

extension StaticString {
    /// The string as libhegel reads it, valid for the life of the process.
    fileprivate var hegelString: hegel_string_t {
        precondition(hasPointerRepresentation)
        return unsafe hegel_string_t(
            data: UnsafeRawPointer(utf8Start).assumingMemoryBound(to: CChar.self),
            len: utf8CodeUnitCount,
        )
    }
}

extension [hegel_string_t]? {
    /// Lends the strings to a libhegel list parameter, where NULL means no
    /// list and differs from an empty one.
    fileprivate func withHegelList<Result>(
        _ body: (UnsafePointer<hegel_string_t>?, Int) throws -> Result
    ) rethrows -> Result {
        guard let self else {
            return try body(nil, 0)
        }
        return try unsafe self.withHegelList(body)
    }
}

extension [hegel_string_t] {
    fileprivate func withHegelList<Result>(
        _ body: (UnsafePointer<hegel_string_t>?, Int) throws -> Result
    ) rethrows -> Result {
        // An empty array may have no storage, yet the list must not be NULL.
        guard unsafe !isEmpty else {
            return try unsafe withUnsafePointer(to: hegel_string_t(data: nil, len: 0)) {
                try unsafe body($0, 0)
            }
        }
        return try withUnsafeBufferPointer { try unsafe body($0.baseAddress, count) }
    }
}
