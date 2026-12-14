import XCTest

func expect(_ condition: Bool, _ what: String, file: StaticString = #filePath, line: UInt = #line) {
  XCTAssertTrue(condition, what, file: file, line: line)
}

func close(_ a: Double, _ b: Double, within tolerance: Double = 0.0001) -> Bool { abs(a - b) <= tolerance }
