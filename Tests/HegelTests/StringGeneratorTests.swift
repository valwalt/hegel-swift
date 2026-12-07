import Hegel
import Testing

@Suite
struct StringGeneratorTests {
    @Test(.hegel(generationSettings(testCases: 50)))
    func `a literal alphabet draws exactly its scalars`() throws {
        var drawn: Set<Unicode.Scalar> = []

        try property { tc in
            let string = try tc.draw(.strings(of: "ab", size: 1...))
            let scalar = try tc.draw(.unicodeScalars(of: "xyz"))
            let character = try tc.draw(.characters(of: "xyz"))
            drawn.formUnion(string.unicodeScalars)
            drawn.insert(scalar)
            drawn.formUnion(character.unicodeScalars)
        }

        #expect(drawn == ["a", "b", "x", "y", "z"])
    }

    @Test(.hegel(generationSettings(testCases: 50)))
    func `codecs and ranges bound the scalars`() throws {
        try property { tc in
            let ascii = try tc.draw(.strings(of: .ascii))
            let latin1 = try tc.draw(.strings(of: .latin1))
            let ranged = try tc.draw(.strings(of: Alphabet(codec: .ascii, scalars: "a"..."ÿ")))

            #expect(ascii.unicodeScalars.allSatisfy { $0.isASCII })
            #expect(latin1.unicodeScalars.allSatisfy { $0.value <= 0xFF })
            #expect(ranged.unicodeScalars.allSatisfy { ("a"..."\u{7F}").contains($0) })
        }
    }

    @Test(.hegel(generationSettings(testCases: 50)))
    func `categories select scalars and characters adjust them`() throws {
        var selected: Set<Unicode.Scalar> = []
        var remaining: Set<Unicode.Scalar> = []

        try property { tc in
            // From 0 through F: the digits, seven symbols, and A through F.
            let letters = Alphabet(scalars: "0"..."F", categories: [.uppercaseLetter])
            let nonDigits = Alphabet(
                scalars: "0"..."F",
                excludingCategories: [.decimalNumber],
                including: "7",
                excluding: "@",
            )
            selected.formUnion(try tc.draw(.strings(of: letters, size: 1...)).unicodeScalars)
            remaining.formUnion(try tc.draw(.strings(of: nonDigits, size: 1...)).unicodeScalars)
        }

        #expect(selected == Set("ABCDEF".unicodeScalars))
        #expect(remaining == Set(":;<=>?ABCDEF7".unicodeScalars))
    }

    @Test(.hegel(generationSettings(testCases: 50)))
    func `patterns match whole strings or within them`() throws {
        var padded = false

        try property { tc in
            let whole = try tc.draw(.strings(matching: "[a-c]x+"))
            let restricted = try tc.draw(.strings(of: "pq", matching: #"\w+"#))
            let containing = try tc.draw(.strings(of: "ab", containingMatchOf: "b"))

            #expect(("a"..."c").contains(whole.first!))
            #expect(whole.dropFirst().allSatisfy { $0 == "x" } && whole.count >= 2)
            #expect(!restricted.isEmpty && restricted.allSatisfy { "pq".contains($0) })
            #expect(containing.contains("b") && containing.allSatisfy { "ab".contains($0) })
            padded = padded || containing != "b"
        }

        #expect(padded)
    }

    @Test(.hegel(generationSettings(testCases: 50)))
    func `internet strings have their shapes`() throws {
        try property { tc in
            let email = try tc.draw(.emails)
            let url = try tc.draw(.urls)
            let domain = try tc.draw(.domains(maxLength: 10))

            #expect(email.contains("@"))
            #expect(url.hasPrefix("http://") || url.hasPrefix("https://"))
            #expect(domain.count <= 10)
            #expect(
                domain.allSatisfy {
                    $0.isASCII && ($0.isLetter || $0.isNumber || "-.".contains($0))
                }
            )
        }
    }

    @Test(.hegel(generationSettings()))
    func `reports an alphabet with no scalars`() throws {
        try withKnownIssue {
            try property { tc in
                let empty = Alphabet(codec: .ascii, scalars: "é"..."ü")
                _ = try tc.draw(.strings(of: empty, size: 1...))
            }
        } matching: { issue in
            issue.error is HegelError
        }
    }
}
