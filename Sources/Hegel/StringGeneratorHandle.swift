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

    static func text(size: ValidatedSizeBounds) throws -> StringGeneratorHandle {
        unsafe try StringGeneratorHandle { context, handle in
            unsafe hegel_string_generator_text(
                context,
                UInt64(size.minimum),
                size.cTextMaximum,
                nil,
                0,
                UInt32.max,
                nil,
                0,
                nil,
                0,
                hegel_string_t(data: nil, len: 0),
                hegel_string_t(data: nil, len: 0),
                handle,
            )
        }
    }
}
