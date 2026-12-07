import CHegel

extension Generator {
    /// Generates recursively defined values from distinct leaf and branch cases.
    ///
    /// Hegel chooses whether each subvalue is a leaf or a branch. Branches nest
    /// at most `maxDepth` levels, and an attempt that exceeds `maxLeaves` leaf
    /// values is discarded and retried with a smaller target.
    ///
    /// The subtree passed to `branch` is erased to give the recursive definition a finite type.
    public static func recursive<Leaf: Generator, Branch: Generator>(
        maxDepth: Int = 32,
        maxLeaves: Int = 100,
        branch: @escaping (AnyGenerator<Leaf.Value>) -> Branch,
        leaf: () -> Leaf,
    ) -> Self where Self == Generators.Recursive<Leaf, Branch> {
        precondition(maxDepth >= 0)
        precondition(maxLeaves >= 0)
        return .init(
            definition: RecursiveGeneratorDefinition(leaf: leaf(), branch: branch),
            maxDepth: maxDepth,
            maxLeaves: maxLeaves,
        )
    }
}

extension Generators {
    public struct Recursive<Leaf: Generator, Branch: Generator>: Generator
    where Leaf.Value == Branch.Value {
        fileprivate var definition: RecursiveGeneratorDefinition<Leaf, Branch>
        var maxDepth: Int
        var maxLeaves: Int

        public var label: GeneratorLabel { definition.label }

        /// Draws a value, printing each leaf and branch through its generator,
        /// and nothing for an abandoned attempt.
        public func draw(
            in testCase: borrowing TestCase,
            printingTo printer: inout Printer,
        ) throws -> Leaf.Value {
            let recursion = try testCase.recursion(maxDepth: maxDepth, maxLeaves: maxLeaves)
            while true {
                let value = try printer.speculating { printer -> Leaf.Value? in
                    do {
                        // The root shares this generator's span and label, so it forwards.
                        return try definition.subtree(recursion: recursion, depth: 0)
                            .draw(in: testCase, printingTo: &printer)
                    } catch RecursionControl.leafBudgetExceeded {
                        try testCase.retry(recursion)
                        return nil
                    } catch RecursionControl.mispriced {
                        return nil
                    }
                }
                if let value {
                    return value
                }
            }
        }
    }
}

private final class RecursiveGeneratorDefinition<Leaf: Generator, Branch: Generator>
where Leaf.Value == Branch.Value {
    var label: GeneratorLabel
    var leaf: Leaf
    var branch: (AnyGenerator<Leaf.Value>) -> Branch

    init(leaf: Leaf, branch: @escaping (AnyGenerator<Leaf.Value>) -> Branch) {
        label = GeneratorLabel("hegel-swift.recursive", components: [leaf.label])
        self.leaf = leaf
        self.branch = branch
    }

    func subtree(recursion: RecursionHandle, depth: UInt64) -> AnyGenerator<Leaf.Value> {
        AnyGenerator(label: label) { [self, recursion] testCase, printer in
            let value: Leaf.Value
            if try testCase.shouldBranch(recursion, depth: depth) {
                let branch = branch(subtree(recursion: recursion, depth: depth + 1))
                value = try testCase.draw(branch, printingTo: &printer)
            } else {
                try testCase.countLeaf(recursion)
                value = try testCase.draw(leaf, printingTo: &printer)
            }
            guard depth == 0 else { return value }
            try testCase.finish(recursion)
            return value
        }
    }
}

/// Unwinds an abandoned recursive draw. libhegel discards the attempt's open spans.
enum RecursionControl: Error {
    case leafBudgetExceeded
    case mispriced
}

@safe
private final class RecursionHandle {
    var rawValue: OpaquePointer

    init(_ rawValue: OpaquePointer) {
        unsafe self.rawValue = rawValue
    }

    deinit {
        _ = unsafe hegel_recursion_free(nil, rawValue)
    }
}

extension TestCase {
    fileprivate func recursion(
        maxDepth: Int,
        maxLeaves: Int,
    ) throws -> RecursionHandle {
        var recursion: OpaquePointer?
        try checkDraw(
            unsafe hegel_new_recursion(
                context.handle,
                handle,
                UInt64(maxDepth),
                UInt64(maxLeaves),
                &recursion,
            )
        )
        guard let recursion = unsafe recursion else {
            throw HegelError("Hegel returned an empty recursion handle.")
        }
        return unsafe RecursionHandle(recursion)
    }

    fileprivate func shouldBranch(
        _ recursion: RecursionHandle,
        depth: UInt64,
    ) throws -> Bool {
        var branch = false
        try checkDraw(
            unsafe hegel_recursion_branch(
                context.handle,
                handle,
                recursion.rawValue,
                depth,
                &branch,
            )
        )
        return branch
    }

    fileprivate func countLeaf(_ recursion: RecursionHandle) throws {
        let result = unsafe hegel_recursion_leaf(
            context.handle,
            handle,
            recursion.rawValue,
        )
        guard result != HEGEL_E_RETRY else {
            throw RecursionControl.leafBudgetExceeded
        }
        try checkDraw(result)
    }

    fileprivate func retry(_ recursion: RecursionHandle) throws {
        try checkDraw(
            unsafe hegel_recursion_retry(
                context.handle,
                handle,
                recursion.rawValue,
            )
        )
    }

    fileprivate func finish(_ recursion: RecursionHandle) throws {
        let result = unsafe hegel_recursion_finish(
            context.handle,
            handle,
            recursion.rawValue,
        )
        guard result != HEGEL_E_RETRY else {
            throw RecursionControl.mispriced
        }
        try checkDraw(result)
    }
}
