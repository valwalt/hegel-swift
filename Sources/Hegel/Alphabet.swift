/// The Unicode scalars a string generator draws from.
///
/// A string literal is an alphabet of exactly its scalars:
///
///     .strings(of: "ACGT")
///
/// Otherwise an alphabet starts from the scalars a codec can encode, and
/// narrows them by range and general category:
///
///     .strings(of: Alphabet(codec: .ascii, excludingCategories: [.control]))
///
/// Surrogate code points are never drawn, since they are not scalars.
public struct Alphabet: Sendable, ExpressibleByStringLiteral {
    /// The scalars an encoding can represent.
    public enum Codec: Sendable {
        /// U+0000 through U+007F.
        case ascii
        /// U+0000 through U+00FF, as ISO 8859-1.
        case latin1
        /// Every scalar.
        case utf8
    }

    var codec: Codec
    var scalars: ClosedRange<Unicode.Scalar>
    var categories: Categories
    var included: String
    var excluded: String

    enum Categories {
        case including(Set<Unicode.GeneralCategory>)
        case excluding(Set<Unicode.GeneralCategory>)
    }

    /// Every scalar.
    public static var unicode: Alphabet { Alphabet() }

    /// The scalars U+0000 through U+007F.
    public static var ascii: Alphabet { Alphabet(codec: .ascii) }

    /// The scalars U+0000 through U+00FF.
    public static var latin1: Alphabet { Alphabet(codec: .latin1) }

    /// An alphabet of exactly the scalars of `scalars`.
    public init(_ scalars: String) {
        self.init(
            codec: .utf8,
            scalars: "\u{0}"..."\u{10FFFF}",
            categories: .including([]),
            included: scalars,
            excluded: "",
        )
    }

    public init(stringLiteral scalars: String) {
        self.init(scalars)
    }

    /// The scalars `codec` encodes within `scalars`, further restricted to
    /// `categories` when given.
    ///
    /// The scalars of `included` are added after the restrictions, then
    /// the scalars of `excluded` removed.
    public init(
        codec: Codec = .utf8,
        scalars: ClosedRange<Unicode.Scalar> = "\u{0}"..."\u{10FFFF}",
        categories: Set<Unicode.GeneralCategory>? = nil,
        including included: String = "",
        excluding excluded: String = "",
    ) {
        self.init(
            codec: codec,
            scalars: scalars,
            categories: categories.map { .including($0) } ?? .excluding([]),
            included: included,
            excluded: excluded,
        )
    }

    /// The scalars `codec` encodes within `scalars`, except those in
    /// `excludedCategories`.
    ///
    /// The scalars of `included` are added after the restrictions, then
    /// the scalars of `excluded` removed.
    public init(
        codec: Codec = .utf8,
        scalars: ClosedRange<Unicode.Scalar> = "\u{0}"..."\u{10FFFF}",
        excludingCategories excludedCategories: Set<Unicode.GeneralCategory>,
        including included: String = "",
        excluding excluded: String = "",
    ) {
        self.init(
            codec: codec,
            scalars: scalars,
            categories: .excluding(excludedCategories),
            included: included,
            excluded: excluded,
        )
    }

    private init(
        codec: Codec,
        scalars: ClosedRange<Unicode.Scalar>,
        categories: Categories,
        included: String,
        excluded: String,
    ) {
        self.codec = codec
        self.scalars = scalars
        self.categories = categories
        self.included = included
        self.excluded = excluded
    }
}

extension Unicode.GeneralCategory {
    /// The category's two-letter Unicode abbreviation.
    var abbreviation: StaticString {
        switch self {
        case .uppercaseLetter: "Lu"
        case .lowercaseLetter: "Ll"
        case .titlecaseLetter: "Lt"
        case .modifierLetter: "Lm"
        case .otherLetter: "Lo"
        case .nonspacingMark: "Mn"
        case .spacingMark: "Mc"
        case .enclosingMark: "Me"
        case .decimalNumber: "Nd"
        case .letterNumber: "Nl"
        case .otherNumber: "No"
        case .connectorPunctuation: "Pc"
        case .dashPunctuation: "Pd"
        case .openPunctuation: "Ps"
        case .closePunctuation: "Pe"
        case .initialPunctuation: "Pi"
        case .finalPunctuation: "Pf"
        case .otherPunctuation: "Po"
        case .mathSymbol: "Sm"
        case .currencySymbol: "Sc"
        case .modifierSymbol: "Sk"
        case .otherSymbol: "So"
        case .spaceSeparator: "Zs"
        case .lineSeparator: "Zl"
        case .paragraphSeparator: "Zp"
        case .control: "Cc"
        case .format: "Cf"
        case .surrogate: "Cs"
        case .privateUse: "Co"
        case .unassigned: "Cn"
        @unknown default: preconditionFailure("Unknown Unicode general category \(self).")
        }
    }
}
