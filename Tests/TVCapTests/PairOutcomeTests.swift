import XCTest
@testable import TVCap

final class PairOutcomeTests: XCTestCase {
  func testAnIdentifierMeansPaired() {
    expect(PairOutcome(reply: "ok abc-123") == .paired(identifier: "abc-123"), "ok <id> pairs")
  }

  func testOnlyTheWrongCodeReplyIsAWrongCode() {
    expect(PairOutcome(reply: "error that code didn't match") == .wrongCode, "the helper's wrong-code reply")
    expect(PairOutcome(reply: "error that code didn't match").note == "That code didn't match.", "says so")
  }

  func testOtherFailuresKeepTheirReason() {
    expect(PairOutcome(reply: "error the TV didn't answer") == .failed(reason: "the TV didn't answer"), "reason kept")
    expect(PairOutcome(reply: "error the TV didn't answer").note == "Couldn't pair: the TV didn't answer.", "and shown")
    expect(PairOutcome(reply: "error remote not available").note != PairOutcome.wrongCode.note, "not a wrong code")
  }
}
