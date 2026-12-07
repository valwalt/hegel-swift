# Hegel for Swift

Property-based testing for [Swift Testing](https://github.com/swiftlang/swift-testing), powered by [Hegel](https://github.com/hegeldev/hegel). Hegel generates test inputs and shrinks failures to small counterexamples.

Properties are ordinary Swift Testing tests. Hegel runs a property silently while it searches for a failure and shrinks it, then runs the shrunk case once more, so its `#expect` failures and thrown errors are recorded as regular Swift Testing issues, with what the case drew attached as comments.

> [!IMPORTANT]
> `hegel-swift` is a work in progress and breaking changes are expected.

## Installation

Add the package to your `Package.swift` dependencies:

```swift
.package(url: "https://github.com/valwalt/hegel-swift", .upToNextMinor(from: "0.4.0"))
```

Then add its `Hegel` product to your test target:

```swift
.product(name: "Hegel", package: "hegel-swift")
```

The package requires Swift 6.4 or later and covers these targets:

| Platform                     | Architectures |
|------------------------------|---------------|
| Linux (glibc)                | arm64, x86_64 |
| macOS 26 or later            | arm64         |
| Windows (MSVC)               | arm64, x86_64 |
| WASI Preview 1               | wasm32        |

The default `HegelMacros` trait provides the state-machine macros; add `traits: []` to the dependency to go without them. On Wasm, build with `--disable-default-traits --disable-xctest`. Failures are not stored there, and profiles cannot come from `hegel.toml` or the environment.

## Writing a property

Use `#expect` inside `property`, with the `.hegel` trait on the test or its suite:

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

Generators read as leading-dot expressions, such as `.integers(in: 1...100)`, `.strings(of: .ascii)`, or `.arrays(of: .booleans, size: 1...5)`. Compose them with `map`, `flatMap`, `filter`, and `optional`, or write an imperative recipe as a `Gen { testCase in ... }` closure.

## Stateful testing

`@StateMachine` collects the methods marked `@Rule` and `@Invariant`. Hegel runs sequences of rules, checks the invariants between them, and shrinks a failing sequence. This one checks a `RingBuffer`, which overwrites its oldest element when full, against an array:

```swift
@StateMachine
struct RingBufferMachine {
    var buffer = RingBuffer<Int>(capacity: 3)
    var model: [Int] = []

    @Rule
    mutating func push(_ testCase: borrowing TestCase) throws {
        let value = try testCase.draw(.integers(in: 0...9))
        buffer.push(value)
        model.append(value)
        if model.count > 3 { model.removeFirst() }
    }

    @Rule
    mutating func pop() {
        let expected = model.isEmpty ? nil : model.removeFirst()
        #expect(buffer.pop() == expected)
    }

    @Invariant
    func countsMatch() {
        #expect(buffer.count == model.count)
    }
}

@Test(.hegel)
func ringBuffer() async throws {
    try await property { testCase in
        try await testCase.run(RingBufferMachine())
    }
}
```

Rather than mixing every rule evenly, Hegel enables a random subset of them at a time, which is known as [swarm testing](https://users.cs.utah.edu/~regehr/papers/swarm12.pdf). Some sequences here only push, so they fill the buffer far sooner than an even mix of pushes and pops would.

## Failures

If `push` forgets to advance the oldest position when it overwrites, the test fails with the shrunk sequence and a reproduction blob:

```
Test ringBuffer() recorded an issue at RingBufferTests.swift:20:9: Expectation failed: buffer.pop() == expected
Checking invariants on the initial state.
Step 1: push {
  let draw1 = 0
}
Step 2: push {
  let draw1 = 0
}
Step 3: push {
  let draw1 = 0
}
Step 4: push {
  let draw1 = 1
}
Step 5: pop {
}
Rule pop failed:
Hegel reproduction: AXicpcihEQAACMNAYtmB/dekGMC3oveXCi2ZB5YHs/Kr0CskAKY=
```

To replay it, temporarily add `.hegel.reproducing("...")` to the test. When Hegel cannot complete a run, for example because a health check fails, `property` throws a `RunError`.

## Configuration

Settings come from an engine profile. Local runs use `development`, which runs up to 100 cases and stores failures under `.hegel/`, so add that to your `.gitignore`. CI environments select `ci`, which runs deterministically without the database. Define your own in `hegel.toml` at the package root:

```toml
[profiles.nightly]
test_cases = 10_000
```

Select one with `@Test(.hegel.profile("nightly"))` or `HEGEL_DEFAULT_PROFILE=nightly`. Swift settings can override single fields of the profile, like `.hegel.profile("nightly").testCases(2_000)`.
