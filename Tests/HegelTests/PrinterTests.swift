import Hegel
import Testing

@Suite
struct PrinterTests {
    @Test
    func `groups break at their break points when too wide`() {
        var document = Document(maxWidth: 10)
        document.printer.group(open: "[", close: "]") { printer in
            printer.text("first,")
            printer.breakable()
            printer.text("second")
        }
        #expect(document.finish() == "[first,\n second]")
    }

    @Test
    func `if-break text appears only in the broken form`() {
        func print(_ printer: inout Printer) {
            printer.group(open: "[", close: "]") { printer in
                printer.text("1000,")
                printer.breakable()
                printer.text("2000")
                printer.ifBreak(",")
            }
        }

        var wide = Document()
        print(&wide.printer)
        #expect(wide.finish() == "[1000, 2000]")

        var narrow = Document(maxWidth: 8)
        print(&narrow.printer)
        #expect(narrow.finish() == "[1000,\n 2000,]")
    }

    @Test
    func `sequences separate their items`() {
        var document = Document(maxWidth: 8)
        document.printer.sequence(open: "{", close: "}", [1, 2, 3]) { printer, item in
            printer.text("\(item)")
        }
        #expect(document.finish() == "{1,\n 2,\n 3}")
    }

    @Test
    func `reflecting values reflows their representation`() {
        var document = Document(maxWidth: 20)
        document.printer.text(reflecting: [(1, "one"), (2, "two")])
        #expect(document.finish() == "[(1, \"one\"),\n (2, \"two\")]")
    }

    @Test
    func `text honors newlines as hard breaks`() {
        var document = Document()
        document.printer.group(indent: 2, open: "{", close: "}") { printer in
            printer.text("a\nb")
        }
        #expect(document.finish() == "{a\n  b}")
    }

    @Test
    func `comments end their line`() {
        var document = Document()
        document.printer.text("x")
        document.printer.comment("note")
        #expect(document.finish() == "x  // note")
    }

    @Test
    func `speculation keeps only accepted output`() throws {
        var document = Document()
        let rejected: Int? = document.printer.speculating { printer in
            printer.text("rejected")
            return nil
        }
        #expect(rejected == nil)
        #expect(throws: CancellationError.self) {
            try document.printer.speculating { printer -> Int? in
                printer.text("thrown")
                throw CancellationError()
            }
        }
        let accepted = document.printer.speculating { printer in
            printer.text("accepted")
            return 1
        }
        #expect(accepted == 1)
        #expect(document.finish() == "accepted")
    }

    @Test
    func `deferred printers fill in at their anchor`() {
        var document = Document()
        document.printer.text("[")
        var deferred = document.printer.deferred()
        document.printer.text("]")
        deferred.text("later")
        let deferredPrints = deferred.shouldPrint
        #expect(deferredPrints)
        #expect(document.finish() == "[later]")
    }

    @Test
    func `discarding printers print nothing`() {
        var printer = Printer.discarding
        let printerPrints = printer.shouldPrint
        #expect(!printerPrints)
        printer.text("ignored")
        var deferred = printer.deferred()
        let deferredPrints = deferred.shouldPrint
        #expect(!deferredPrints)
        deferred.text("ignored")

        let document = Document()
        let documentPrints = document.printer.shouldPrint
        #expect(documentPrints)
        #expect(document.finish() == "")
    }
}
