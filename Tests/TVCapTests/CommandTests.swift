import XCTest
@testable import TVCap

final class CommandTests: XCTestCase {
  func testEveryCommandHasItsOwnName() {
    let names = Command.all.map(\.name)
    expect(Set(names).count == names.count, "no two commands share a name")
  }

  func testATwoWordNameWinsOverItsFirstWord() {
    expect(Command.find(["rec", "start", "out.mov"])?.command.name == "rec start", "rec start is its own command")
    expect(Command.find(["rec", "start", "out.mov"])?.used == 2, "and its arguments start after both words")
    expect(Command.find(["rec", "5", "out.mov"])?.command.name == "rec", "rec with a time is the script's")
    expect(Command.find(["nonsense"]) == nil, "an unknown word finds nothing")
  }

  func testHelpLeavesOutPlumbing() {
    expect(Command.help.contains("tvcap shot <out.png> [width]"), "help shows a command with its arguments")
    expect(!Command.help.contains("tvcap quit"), "but not the commands the script uses on the app's behalf")
    expect(!Command.json.contains("\"quit\""), "and neither does the JSON")
  }

  func testEveryCommandSaysWhatItDoes() {
    expect(Command.all.allSatisfy { !$0.summary.isEmpty }, "each command has a summary")
  }
}
