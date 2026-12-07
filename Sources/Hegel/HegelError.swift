/// An error reported by the Hegel runtime or its Swift binding.
public struct HegelError: Error, CustomStringConvertible, Sendable {
    public var description: String

    public init(_ description: String) {
        self.description = description
    }
}

/// A run Hegel aborted instead of letting the property pass or fail.
public struct RunError: Error, CustomStringConvertible, Sendable {
    /// Why Hegel aborted a run.
    @nonexhaustive
    public enum Kind: Sendable, Equatable {
        /// A health check failed, since the run would test poorly or slowly.
        /// Suppress it with `suppressingHealthChecks` if that is intended.
        case failedHealthCheck(Settings.HealthChecks)
        /// The test behaved nondeterministically under the `.error`
        /// nondeterminism strictness. The default strictness confirms such
        /// failures by replaying them, and reports them with a caveat.
        case flaky
        /// Too few test cases satisfied the property's assumptions.
        case unsatisfiable
        /// Hegel was misused, or failed itself; the description says how.
        case other
    }

    public var kind: Kind
    /// The engine's explanation.
    public var description: String

    public init(_ kind: Kind, description: String) {
        self.kind = kind
        self.description = description
    }
}
