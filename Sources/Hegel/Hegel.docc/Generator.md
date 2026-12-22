# ``Hegel/Generator``

## Overview

Generators read as leading-dot expressions where they are drawn:

```swift
let names = try testCase.draw(.arrays(of: .strings(of: .ascii), size: 1...5))
let even = try testCase.draw(.integers(in: 0...50).map { $0 * 2 })
```

When one draw depends on another, write the recipe as a ``Gen``. Conform a type of your own to control how its values are labelled and printed.

## Topics

### Numbers and Booleans

- ``integers``
- ``integers(in:)``
- ``integers(_:)``
- ``floats``
- ``floats(in:allowingNaN:allowingInfinity:allowingSubnormal:)``
- ``floats(_:allowingNaN:allowingInfinity:allowingSubnormal:)``
- ``booleans``
- ``booleans(probabilityOfTrue:)``

### Text and bytes

- ``strings``
- ``strings(of:)``
- ``strings(of:size:)``
- ``strings(of:matching:)``
- ``strings(of:containingMatchOf:)``
- ``characters``
- ``characters(of:)``
- ``unicodeScalars``
- ``unicodeScalars(of:)``
- ``bytes``
- ``bytes(size:)``

### Internet strings

- ``emails``
- ``urls``
- ``domains``
- ``domains(maxLength:)``

### Collections and tuples

- ``arrays(of:)``
- ``arrays(of:size:)``
- ``inlineArrays(of:)``
- ``sets(of:)``
- ``sets(of:size:)``
- ``dictionaries(keys:values:)``
- ``dictionaries(keys:values:size:)``
- ``permutations(of:)``
- ``tuple(_:)``

### Choosing among values

- ``constant(_:)``
- ``cases(of:)``
- ``sampled(from:)-(BidirectionalCollection<Output>)``
- ``sampled(from:)-(Collection<Output>)``
- ``sampled(from:sortedBy:)``
- ``sampledIfPresent(from:)-(BidirectionalCollection<Output>)``
- ``sampledIfPresent(from:)-(Collection<Output>)``
- ``sampledIfPresent(from:sortedBy:)``
- ``oneOf(_:)-2a5xf``
- ``oneOf(_:)-([Generator<Output>])``

### Composing generators

- ``map(_:)``
- ``flatMap(_:)``
- ``filter(_:)``
- ``optional(probabilityOfSome:)``
- ``recursive(maxDepth:maxLeaves:branch:leaf:)``
- ``eraseToAnyGenerator()``

### Customizing reports

- ``printed(with:)``
- ``printedByReflection()``

### Conforming to Generator

- ``Value``
- ``draw(in:printingTo:)``
- ``label``
