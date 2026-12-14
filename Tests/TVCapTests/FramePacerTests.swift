import XCTest
@testable import TVCap

final class FramePacerTests: XCTestCase {
  func testFramesThatArriveEvenlyAreHeldForTheMinimum() {
    var pacer = FramePacer()
    for i in 0..<120 { pacer.note(arrived: Double(i) / 60 + 0.050, pts: Double(i) / 60) }
    expect(close(pacer.hold, 0.020), "even arrivals hold 20 ms, got \(pacer.hold)")
    expect(close(pacer.lead ?? 0, 0.070), "lead is the fastest lag plus the hold")
    expect(close(pacer.due(at: 10), 10 - 0.070), "a frame is due once the clock passes its timestamp plus the lead")
  }

  func testALeadLeftFarOutByAStrayTimestamp() {
    var pacer = FramePacer()
    for i in 0..<60 { pacer.note(arrived: Double(i) / 60 + 3.0, pts: Double(i) / 60) }
    pacer.note(arrived: 20.05, pts: 20)
    expect(close(pacer.lead ?? 0, 0.070), "a lead seconds too long snaps back, got \(pacer.lead ?? -1)")
  }

  func testNoFramesYet() {
    expect(FramePacer().due(at: 5) == .infinity, "an empty pacer holds nothing back")
  }

  func testABunchedArrivalGrowsTheHoldAtOnceTo() {
    var pacer = FramePacer()
    for i in 0..<60 { pacer.note(arrived: Double(i) / 60 + 0.050, pts: Double(i) / 60) }
    for i in 60..<70 { pacer.note(arrived: Double(i) / 60 + 0.110, pts: Double(i) / 60) }
    expect(close(pacer.hold, 0.072), "a 60 ms late burst holds 72 ms, got \(pacer.hold)")
  }

  func testTheHoldNeverExceeds200MsHoweverLateFrames() {
    var pacer = FramePacer()
    for i in 0..<60 { pacer.note(arrived: Double(i) / 60 + (i % 2 == 0 ? 0.05 : 0.9), pts: Double(i) / 60) }
    expect(close(pacer.hold, 0.2), "the hold is capped at 200 ms, got \(pacer.hold)")
  }

  func testAfterALateBurstAgesOutTheHoldShrinks() {
    var pacer = FramePacer()
    for i in 0..<30 { pacer.note(arrived: Double(i) / 60 + 0.150, pts: Double(i) / 60) }
    for i in 30..<60 { pacer.note(arrived: Double(i) / 60 + 0.050, pts: Double(i) / 60) }
    let grown = pacer.lead ?? 0
    var last = grown
    var largestStep = 0.0
    for i in 360..<480 {
      pacer.note(arrived: Double(i) / 60 + 0.050, pts: Double(i) / 60)
      largestStep = max(largestStep, last - (pacer.lead ?? 0))
      last = pacer.lead ?? 0
    }
    expect(last < grown, "the lead shrinks once arrivals calm down")
    expect(largestStep <= 0.00041, "it shrinks by at most 0.4 ms a frame, got \(largestStep)")
  }
}
