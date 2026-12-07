# Hegel for Swift

Property-based testing for [Swift Testing](https://github.com/swiftlang/swift-testing), powered by [Hegel](https://github.com/hegeldev/hegel-rust). Hegel generates test inputs and shrinks failures to small counterexamples.

> [!IMPORTANT]
> `hegel-swift` is a work in progress and breaking changes are expected.

## Installation

Add the package to your `Package.swift` dependencies:

```swift
.package(url: "https://github.com/semantical/hegel-swift", from: "0.2.0")
```

Then add its `Hegel` product to your test target:

```swift
.product(name: "Hegel", package: "hegel-swift")
```



The `HegelMacros` trait is enabled by default. To use Hegel without its state-machine macros, add `traits: []` to the package dependency. When working on this repository, `swift test --disable-default-traits` selects that same configuration.


The package requires Swift 6.4 or later. The libraries cover these targets:

| Platform                     | Architectures |
|------------------------------|---------------|
| Linux (glibc)                | arm64, x86_64 |
| macOS 26 or later            | arm64         |
| Windows (MSVC)               | arm64, x86_64 |
| WASI Preview 1               | wasm32        |

Wasm uses the matching Swift 6.4 Wasm SDK with `--disable-default-traits --disable-xctest`. The package supplies entropy and monotonic time through WASI. The upstream Wasm backend does not support filesystem persistence, `hegel.toml`, environment-based profile selection, or concurrent state machines. Built-in profiles and explicit Swift settings work on Wasm.

## Writing a property

Use `#expect` inside `property`, with the `.hegel` trait on the test:

```swift
import Hegel
import Testing

@Test(.hegel)
func reversingTwice() throws {
    try property { testCase in
        let values = try testCase.draw(.arrays(of: .integers))
        #expect(Array(values.reversed().reversed()) == values)
    }
}
```

The trait can also be inherited from a containing `@Suite`. Swift Testing parameterized tests are not supported; draw the arguments from the test case instead.

Generators are values conforming to `Generator<Value>`. Factories for numbers, strings, collections, and tuples are static members of `Generator`, so they read as leading-dot expressions wherever a generator is expected. They return concrete types such as `Generators.Integers<Int>` and `Generators.Arrays<Element>`. Compose any generator with `map`, `flatMap`, `filter`, and `optional`, or use a `Gen { testCase in ... }` closure for an imperative recipe. Use `recursive` for trees, with separate branch and leaf generators.

Give stored generators and helpers an opaque `some Generator<Value>` type, which keeps the concrete recipe without spelling it out:

```swift
func positiveIntegers() -> some Generator<Int> {
    .integers(in: 1...100)
}
```

Integer and floating-point literals in a range default to `Int` and `Double`. For other types, give the generator a contextual type, as in `let byte: some Generator<UInt8> = .integers(in: 200...255)`, or type one of the bounds, as in `.floats(in: Float(-1)...1)`. The full-range forms take the type explicitly: `.integers(UInt64.self)` and `.floats(Float.self)`. The bare `.integers` and `.floats` generate `Int` and `Double`.

Custom types can conform directly. Every draw through `TestCase.draw` groups its choices for the shrinker under the generator's label, so draw component generators through the test case as well. The default label identifies the concrete type:

```swift
struct Coordinates: Generator {
    var bounds: ClosedRange<Int>

    func draw(in testCase: borrowing TestCase) throws -> (Int, Int) {
        let x = try testCase.draw(.integers(in: bounds))
        let y = try testCase.draw(.integers(in: bounds))
        return (x, y)
    }
}
```

Composed generators combine their components' labels. Custom `Gen` closures use their declaration site as their identity, or an explicit `name`. A custom wrapper can supply a `GeneratorLabel` combined from its components' labels; labels only need to be stable within a test case.

Use `AnyGenerator<Value>` or `.eraseToAnyGenerator()` when storage or a dynamic branch needs a single concrete type. Erasure forwards the source label and draws. `oneOf` accepts different conforming types directly; `recursive` passes an `AnyGenerator<Value>` to its branch closure so the recursive type stays finite.

For stateful tests, `@StateMachine` collects methods marked with `@Rule` and `@Invariant`. Hegel generates and shrinks sequences of rules. Invariants run at the start and end of each sequence and at points selected by Hegel. See the [state-machine tests](Tests/HegelTests/StateMachineTests.swift) for examples.

## Failures and configuration

The library suppresses intermediate expectation failures while searching and shrinking. Swift Testing reports the failure from the minimized case with a reproduction blob attached. To replay it, temporarily use `@Test(.hegel.reproducing("..."))`, then remove the reproduction setting to resume normal exploration.

Hegel resolves settings from an engine profile when a property starts. Local runs use `development`: up to 100 valid cases, with failures stored under `.hegel/examples`. Add `.hegel/` to your `.gitignore`. Recognized CI environments select `ci`, which disables the database, enables deterministic unseeded runs, and prints a copy-pasteable reproduction trait.

Define profiles in `hegel.toml` at the package or workspace root:

```toml
[profiles.ci]
test_cases = 1_000

[profiles.nightly]
test_cases = 10_000
```

Select one with `@Test(.hegel.profile("nightly"))`, `HEGEL_DEFAULT_PROFILE=nightly`, or a top-level `default = "nightly"` entry in the file. A custom profile inherits the environment's defaults unless it specifies `extends`; `extends = "base"` selects the plain engine defaults. The engine searches upward from the working directory, or loads the file named by `HEGEL_CONFIG`, and caches the configuration for the process. Invalid configuration is reported as a test error.

Swift settings are explicit overrides: the selected profile is resolved first, then suite overrides and test overrides are applied field by field. For example, a test using `.hegel.verbosity(.quiet)` retains its suite's case count and seed. `@Test(.hegel.profile("nightly").testCases(2_000))` overrides only the profile's case count.
