import CHegel

// MARK: - Document

/// One pretty-printed document, laid out by Hegel's layout engine.
///
/// Print the content through `printer`, then render it once with `finish()`.
/// A test case owns the document its draws and notes print into; a standalone
/// document renders values yourself, and tests printing code.
///
///     var document = Document(maxWidth: 10)
///     document.printer.sequence(open: "[", close: "]", ["first", "second"]) {
///         $0.text($1)
///     }
///     document.finish()  // "[first,\n second]"
public struct Document: ~Copyable {
    /// The surface the document's content is printed through.
    public var printer: Printer

    /// Creates an empty document whose lines stay within `maxWidth` characters
    /// where its groups allow.
    public init(maxWidth: Int = 79) {
        precondition(maxWidth > 0, "A document needs a positive width.")
        var options: OpaquePointer?
        var handle: OpaquePointer?
        var result = unsafe hegel_printer_options_new(nil, &options)
        if result == HEGEL_OK {
            result = unsafe hegel_printer_options_set_max_width(nil, options, UInt64(maxWidth))
        }
        if result == HEGEL_OK {
            result = unsafe hegel_printer_new(nil, options, &handle)
        }
        _ = unsafe hegel_printer_options_free(nil, options)
        guard result == HEGEL_OK, let handle = unsafe handle else {
            preconditionFailure("Hegel could not create a document (error \(result.rawValue)).")
        }
        printer = unsafe Printer(handle: handle)
    }

    /// Splices in deferred content, lays the document out, and returns it.
    public consuming func finish() -> String {
        printer.render()
    }
}

// MARK: - Printer

/// The write surface of a pretty-printed document.
///
/// Output is built from text, break points, and the groups that decide them:
/// a break point renders as its separator while the enclosing group fits on
/// one line, and as a newline plus indentation once the group breaks. Groups
/// break as a whole, outermost first.
///
/// Printing happens while a value is drawn, so a generator that may reject a
/// draw prints each attempt inside `speculating(_:)` and keeps only the
/// accepted one.
@safe
public struct Printer: ~Copyable {
    // A nil handle discards everything, so one drawing body serves silent and
    // printed draws alike.
    private var handle: OpaquePointer?
    /// Carries libhegel's diagnostics for printing mistakes. Allocated only
    /// for a printer that prints.
    private var context: OpaquePointer?

    /// A printer that discards everything printed to it.
    public static var discarding: Printer {
        unsafe Printer(handle: nil)
    }

    /// Takes ownership of a printer handle.
    init(handle: OpaquePointer?) {
        unsafe self.handle = handle
        unsafe context = handle == nil ? nil : hegel_context_new()
    }

    deinit {
        // Silent draws create discarding printers, so keep their end free.
        guard let handle = unsafe handle else { return }
        _ = unsafe hegel_printer_free(nil, handle)
        _ = unsafe hegel_context_free(context)
    }

    /// Whether printing has any effect.
    ///
    /// False for a discarding printer and for one whose region was retracted
    /// or already rendered. Check it to skip formatting whose only purpose is
    /// to be printed.
    public var shouldPrint: Bool {
        guard let handle = unsafe handle else { return false }
        var live = false
        let result = unsafe hegel_printer_is_live(context, handle, &live)
        return result == HEGEL_OK && live
    }

    /// Emits literal text. Newlines become hard breaks.
    public mutating func text(_ text: String) {
        guard unsafe handle != nil else { return }
        for (index, line) in text.split(separator: "\n", omittingEmptySubsequences: false)
            .enumerated()
        {
            if index > 0 {
                hardBreak()
            }
            if !line.isEmpty {
                emit(String(line)) { unsafe hegel_printer_text($0, $1, $2) }
            }
        }
    }

    /// Emits the value's debug representation, `String(reflecting:)`, laid out
    /// through groups and break points as if it had been printed structurally.
    public mutating func text(reflecting value: some Any) {
        guard shouldPrint else { return }
        reflow(String(reflecting: value))
    }

    /// Lays out a flat representation through groups and break points.
    ///
    /// The engine recovers the bracket structure of `(…)`, `[…]`, and `{…}`
    /// groups with comma-separated items, keeping quoted literals whole, so a
    /// long representation wraps one item per line. Text that does not follow
    /// that shape is emitted verbatim.
    public mutating func reflow(_ representation: String) {
        guard let handle = unsafe handle else { return }
        let result = representation.withHegelString { representation in
            unsafe hegel_printer_reflow(context, handle, nil, representation)
        }
        tolerate(result)
    }

    /// Emits a break point that renders as `separator` while the enclosing
    /// group fits on one line.
    public mutating func breakable(_ separator: String = " ") {
        emit(separator) { unsafe hegel_printer_breakable($0, $1, $2) }
    }

    /// Emits text only if the innermost open group breaks across lines, such
    /// as a trailing comma that only the multi-line form needs.
    public mutating func ifBreak(_ text: String) {
        emit(text) { unsafe hegel_printer_if_break($0, $1, $2) }
    }

    /// Emits a newline followed by the current indentation.
    public mutating func hardBreak() {
        guard let handle = unsafe handle else { return }
        tolerate(unsafe hegel_printer_hard_break(context, handle))
    }

    /// Emits `open` and indents later break points by `indent` until the
    /// matching `endGroup(close:)`.
    public mutating func beginGroup(indent: Int, open: String) {
        precondition(indent >= 0, "A group cannot have a negative indent.")
        emit(open) { unsafe hegel_printer_begin_group($0, $1, UInt64(indent), $2) }
    }

    /// Undoes the innermost group's indentation and emits `close`.
    public mutating func endGroup(close: String) {
        emit(close) { unsafe hegel_printer_end_group($0, $1, $2) }
    }

    /// Prints `open`, then the body with break points indented by `indent`,
    /// then `close`, and returns the body's result. The indent defaults to the
    /// width of `open`, which aligns broken lines just inside the delimiter.
    public mutating func group<Result>(
        indent: Int? = nil,
        open: String,
        close: String,
        _ body: (inout Printer) throws -> Result,
    ) rethrows -> Result {
        beginGroup(indent: indent ?? open.count, open: open)
        let result = try body(&self)
        endGroup(close: close)
        return result
    }

    /// Prints items as a delimited, comma-separated sequence: on one line when
    /// it fits, otherwise one item per line, aligned just inside `open`.
    public mutating func sequence<Items: Sequence>(
        open: String,
        close: String,
        _ items: Items,
        _ print: (inout Printer, Items.Element) throws -> Void,
    ) rethrows {
        try group(open: open, close: close) { printer in
            for (index, item) in items.enumerated() {
                if index > 0 {
                    printer.separator()
                }
                try print(&printer, item)
            }
        }
    }

    /// Emits the separator between two items: a comma and a break point.
    public mutating func separator() {
        text(",")
        breakable(" ")
    }

    /// Adjusts the indentation of later break points by `delta`.
    public mutating func shiftIndent(by delta: Int) {
        guard let handle = unsafe handle else { return }
        tolerate(unsafe hegel_printer_shift_indent(context, handle, Int64(delta)))
    }

    /// Ends the current line with `  // text`. Every group open here breaks,
    /// since nothing may share a line with a comment.
    public mutating func comment(_ text: String) {
        emit("  // \(text)") { unsafe hegel_printer_comment($0, $1, $2) }
    }

    /// Prints the body's output only if the body returns a result.
    ///
    /// Output is discarded when the body returns nil or throws, so a rejected
    /// attempt, such as a filtered value or a duplicate element, never reaches
    /// the document.
    public mutating func speculating<Result>(
        _ body: (inout Printer) throws -> Result?
    ) rethrows -> Result? {
        guard let handle = unsafe handle else {
            return try body(&self)
        }
        tolerate(unsafe hegel_printer_begin_speculative(context, handle))
        let result: Result?
        do {
            result = try body(&self)
        } catch {
            _ = unsafe hegel_printer_abort_speculative(nil, handle)
            throw error
        }
        if result != nil {
            tolerate(unsafe hegel_printer_commit_speculative(context, handle))
        } else {
            tolerate(unsafe hegel_printer_abort_speculative(context, handle))
        }
        return result
    }

    /// Opens a hole at the current position and returns a printer that fills
    /// it, for a value whose representation is only known later.
    ///
    /// Whatever the returned printer prints, at any later point, appears here
    /// when the document renders. It discards its output once the document has
    /// rendered or the hole was printed inside a discarded speculation.
    public mutating func deferred() -> Printer {
        guard let handle = unsafe handle else { return .discarding }
        var child: OpaquePointer?
        let result = unsafe hegel_printer_deferred(context, handle, &child)
        tolerate(result)
        guard result == HEGEL_OK, let child = unsafe child else { return .discarding }
        return unsafe Printer(handle: child)
    }

    func render() -> String {
        guard let handle = unsafe handle else { return "" }
        // Resolving fails when nothing was deferred, which leaves nothing to splice.
        _ = unsafe hegel_printer_resolve(nil, handle)
        var output = unsafe hegel_printer_value_result_t(data: nil, len: 0)
        let result = unsafe hegel_printer_value(context, handle, &output)
        guard result == HEGEL_OK else {
            preconditionFailure(message(for: result))
        }
        defer { _ = unsafe hegel_printer_value_result_free(nil, &output) }
        return unsafe String(hegel_string_t(data: output.data, len: output.len))
    }

    @safe
    private mutating func emit(
        _ text: String,
        _ operation: (OpaquePointer?, OpaquePointer, hegel_string_t) -> hegel_result_t,
    ) {
        guard let handle = unsafe handle else { return }
        precondition(!text.contains("\n"), "Printed text cannot contain a newline.")
        let result = text.withHegelString { text in
            unsafe operation(context, handle, text)
        }
        tolerate(result)
    }

    /// Accepts a write to a dead region, which discards it, so a printer that
    /// outlives its document is harmless. Any other failure is a misuse.
    private func tolerate(_ result: hegel_result_t) {
        guard result != HEGEL_OK, result != HEGEL_E_INVALID_HANDLE else { return }
        preconditionFailure(message(for: result))
    }

    private func message(for result: hegel_result_t) -> String {
        let message = unsafe String(hegel_context_last_error(context))
        guard !message.isEmpty else {
            return "Hegel error \(result.rawValue)."
        }
        return "Hegel error \(result.rawValue): \(message)"
    }
}
