# ``Hegel``

@Metadata {
    @DisplayName("Hegel for Swift")
}

Property-based testing for Swift Testing, powered by [Hegel](https://hegel.dev).

## Overview

This package is a Swift interface to [Hegel](https://github.com/hegeldev/hegel), a property-based testing engine shared by libraries in many languages. Describe the inputs a test accepts, and Hegel searches them for a failure, then shrinks it to a small counterexample. Read more about [how Hegel works](https://hegel.dev/explanation/how-hegel-works).

Draw inputs from the test case that `property` supplies, and check them with `#expect`. The `.hegel` trait goes on the test or its suite:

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

To test sequences of operations rather than single inputs, describe them as a ``StateMachine()`` and pass it to ``TestCase/run(_:)``.

## Topics

### Essentials

- ``property(fileID:line:_:)-87ky2``
- ``TestCase``
- ``Testing/Trait/hegel``

### Generating values

- ``Generator``
- ``Gen``
- ``AnyGenerator``
- ``Alphabet``
- ``RangeBounds``
- ``GeneratorLabel``
- ``Generators``

### Stateful testing

- ``StateMachine()``
- ``Rule()``
- ``Invariant(alwaysCheck:)``
- ``Pool``
- ``StateMachine``
- ``Rule``
- ``Invariant``

### Configuration

- ``Testing/Trait/hegel(_:)``
- ``HegelTrait``
- ``Settings``

### Printing

- ``Printer``
- ``Document``

### Errors

- ``RunError``
- ``HegelError``
