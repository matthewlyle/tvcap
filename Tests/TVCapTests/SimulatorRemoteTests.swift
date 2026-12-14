import XCTest
@testable import TVCap

final class FakeSimulator: SimulatorDevice {
  let udid = "AAAA-1111", name = "Test TV"
  var isBooted = true
  var events: [String] = []
  func button(_ code: UInt32, down: Bool) { events.append("\(String(code, radix: 16)) \(down ? "down" : "up")") }
  func touch(_ phase: Int32, x: Double, y: Double) { events.append(String(format: "touch%d %.2f,%.2f", phase, x, y)) }
}
func remote(_ device: FakeSimulator) -> SimulatorRemote {
  let remote = SimulatorRemote(device)
  remote.wait = { _ in }
  remote.simctl = { _ in (false, Data()) }
  return remote
}

final class SimulatorRemoteTests: XCTestCase {
  func testAPressRepliesWithWhenItWasSent() {
    let device = FakeSimulator(), r = remote(device)
    let reply = r.run("press select")
    expect(reply.hasPrefix("ok select="), "a press replies with when it was sent: \(reply)")
    expect(device.events == ["190 down", "190 up"], "select is button 0x190, down then up: \(device.events)")
  }

  func testMenuHomeAndPlayPauseCodes() {
    let device = FakeSimulator(), r = remote(device)
    _ = r.run("press menu home play_pause")
    expect(device.events == ["191 down", "191 up", "192 down", "192 up", "194 down", "194 up"], "menu, home and play/pause codes: \(device.events)")
  }

  func testADoublePressIsTwoPresses() {
    let device = FakeSimulator(), r = remote(device)
    _ = r.run("press select:double")
    expect(device.events.count == 4, "a double press is two presses")
    var waited: [TimeInterval] = []
    r.wait = { waited.append($0) }
    _ = r.run("press select:hold")
    expect(waited.first == 1, "a hold keeps the button down for a second")
  }

  func testAnArrowIsASwipeAcrossTheMiddleOf() {
    let device = FakeSimulator(), r = remote(device)
    let reply = r.run("press down")
    expect(reply.hasPrefix("ok down="), "an arrow replies like a button: \(reply)")
    expect(device.events.first == "touch0 0.50,0.40", "a down arrow starts above the middle: \(device.events.first ?? "")")
    expect(device.events.last == "touch2 0.50,0.60", "and ends below it: \(device.events.last ?? "")")
    expect(device.events.dropFirst().dropLast().allSatisfy { $0.hasPrefix("touch1") }, "with only moves in between")
    device.events = []
    _ = r.run("press left")
    expect(device.events.first == "touch0 0.60,0.50" && device.events.last == "touch2 0.40,0.50", "a left arrow swipes right to left")
  }

  func testAnUnknownKeySaysSo() {
    let device = FakeSimulator(), r = remote(device)
    expect(r.run("press skip_forward") == "error skip_forward isn't available on a simulator", "an unknown key says so")
    expect(device.events.isEmpty, "and sends nothing")
    expect(r.run("text aGk=").hasPrefix("error"), "typing text isn't offered")
    expect(r.run("paired") == "ok yes AAAA-1111", "a simulator counts as paired")
    expect(r.run("power") == "ok on", "and as on")
    expect(r.run("nonsense").hasPrefix("error unknown command"), "an unknown command is an error")
  }

  func testASwipeUsesTheAppleTVS01000() {
    let device = FakeSimulator(), r = remote(device)
    expect(r.run("swipe 500 500 500 900 200") == "ok", "a swipe is accepted")
    expect(device.events.first == "touch0 0.50,0.50" && device.events.last == "touch2 0.50,0.90", "and maps 0–1000 onto the surface: \(device.events.first ?? "") → \(device.events.last ?? "")")
  }

  func testASimulatorThatShutDownSaysSo() {
    let device = FakeSimulator(), r = remote(device)
    device.isBooted = false
    expect(r.run("press select") == "error Test TV isn't running", "a simulator that shut down says so")
    expect(device.events.isEmpty, "and gets no input")
  }

  func testTheAppListComesFromSimctlSPropertyList() {
    let device = FakeSimulator(), r = remote(device)
    var asked: [String] = []
    r.simctl = { arguments in
      asked = arguments
      return (true, Data(#"{ "com.b" = { CFBundleDisplayName = "Zed"; }; "com.a" = { CFBundleName = "alpha"; }; "com.c" = { }; }"#.utf8))
    }
    expect(r.run("apps") == #"ok [{"id":"com.a","name":"alpha"},{"id":"com.b","name":"Zed"}]"#, "apps are listed by name, skipping any without one: \(r.run("apps"))")
    expect(asked == ["listapps", "AAAA-1111"], "by asking simctl for this simulator's apps")
    r.simctl = { arguments in asked = arguments; return (true, Data()) }
    expect(r.run("launch com.a") == "ok" && asked == ["launch", "AAAA-1111", "com.a"], "launching asks simctl to open the app")
  }
}
