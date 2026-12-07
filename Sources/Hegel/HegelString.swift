import CHegel

// libhegel passes UTF-8 as a pointer and a byte count, so interior NUL bytes
// survive the boundary in both directions. Like `withCString`, the lending
// functions are safe because the borrowed pointer cannot outlive `body`.

extension String {
    /// Lends the string's UTF-8 to libhegel for the duration of `body`.
    @safe
    func withHegelString<Result>(_ body: (hegel_string_t) throws -> Result) rethrows -> Result {
        let count = utf8.count
        return try withCString { data in
            try unsafe body(hegel_string_t(data: data, len: count))
        }
    }

    /// Lends the string to a libhegel parameter that takes an optional string.
    @safe
    func withHegelStringPointer<Result>(
        _ body: (UnsafePointer<hegel_string_t>) throws -> Result
    ) rethrows -> Result {
        try withHegelString { string in
            try withUnsafePointer(to: string) { try unsafe body($0) }
        }
    }

    /// Copies a string libhegel lends to the caller.
    init(_ string: hegel_string_t) {
        self = unsafe String(
            decoding: UnsafeRawBufferPointer(start: string.data, count: string.len),
            as: UTF8.self,
        )
    }
}

extension String? {
    /// Lends the string, or NULL when absent, to an optional libhegel parameter.
    @safe
    func withHegelStringPointer<Result>(
        _ body: (UnsafePointer<hegel_string_t>?) throws -> Result
    ) rethrows -> Result {
        guard let self else { return try body(nil) }
        return try self.withHegelStringPointer { try unsafe body($0) }
    }
}
