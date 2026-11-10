import Testing

// XCTAssert-style helpers on top of Swift Testing. Command Line Tools ship Testing but not XCTest,
// so these keep the older assertion style runnable with plain `swift test` (and still in Xcode).

func XCTAssertEqual<T: Equatable>(
    _ a: @autoclosure () throws -> T, _ b: @autoclosure () throws -> T,
    _ message: @autoclosure () -> String = "", sourceLocation: SourceLocation = #_sourceLocation
) rethrows {
    let (x, y) = (try a(), try b())
    #expect(x == y, Comment(rawValue: message()), sourceLocation: sourceLocation)
}

func XCTAssertNotEqual<T: Equatable>(
    _ a: @autoclosure () throws -> T, _ b: @autoclosure () throws -> T,
    _ message: @autoclosure () -> String = "", sourceLocation: SourceLocation = #_sourceLocation
) rethrows {
    let (x, y) = (try a(), try b())
    #expect(x != y, Comment(rawValue: message()), sourceLocation: sourceLocation)
}

func XCTAssertLessThanOrEqual<T: Comparable>(
    _ a: @autoclosure () throws -> T, _ b: @autoclosure () throws -> T,
    _ message: @autoclosure () -> String = "", sourceLocation: SourceLocation = #_sourceLocation
) rethrows {
    let (x, y) = (try a(), try b())
    #expect(x <= y, Comment(rawValue: message()), sourceLocation: sourceLocation)
}

func XCTAssertTrue(
    _ value: @autoclosure () throws -> Bool,
    _ message: @autoclosure () -> String = "", sourceLocation: SourceLocation = #_sourceLocation
) rethrows {
    let v = try value()
    #expect(v, Comment(rawValue: message()), sourceLocation: sourceLocation)
}

func XCTAssertFalse(
    _ value: @autoclosure () throws -> Bool,
    _ message: @autoclosure () -> String = "", sourceLocation: SourceLocation = #_sourceLocation
) rethrows {
    let v = try value()
    #expect(!v, Comment(rawValue: message()), sourceLocation: sourceLocation)
}

func XCTAssertNil<T>(
    _ value: @autoclosure () throws -> T?,
    _ message: @autoclosure () -> String = "", sourceLocation: SourceLocation = #_sourceLocation
) rethrows {
    let v = try value()
    #expect(v == nil, Comment(rawValue: message()), sourceLocation: sourceLocation)
}

func XCTAssertNotNil<T>(
    _ value: @autoclosure () throws -> T?,
    _ message: @autoclosure () -> String = "", sourceLocation: SourceLocation = #_sourceLocation
) rethrows {
    let v = try value()
    #expect(v != nil, Comment(rawValue: message()), sourceLocation: sourceLocation)
}

func XCTFail(_ message: String = "", sourceLocation: SourceLocation = #_sourceLocation) {
    Issue.record(Comment(rawValue: message), sourceLocation: sourceLocation)
}

func XCTAssertEqual<T: FloatingPoint>(
    _ a: @autoclosure () throws -> T, _ b: @autoclosure () throws -> T, accuracy: T,
    _ message: @autoclosure () -> String = "", sourceLocation: SourceLocation = #_sourceLocation
) rethrows {
    let (x, y) = (try a(), try b())
    #expect(abs(x - y) <= accuracy, Comment(rawValue: message()), sourceLocation: sourceLocation)
}
