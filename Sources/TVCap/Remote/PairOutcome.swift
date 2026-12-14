/// What a `pair pin` reply from the helper means: paired, a wrong code, or some other failure.
enum PairOutcome: Equatable {
  case paired(identifier: String)
  case wrongCode
  case failed(reason: String)

  /// The helper's wrong-code reply; any other `error …` is a failure with its own reason.
  static let wrongCodeReply = "error that code didn't match"

  init(reply: String) {
    let parts = reply.split(separator: " ", maxSplits: 1)
    if parts.count == 2, parts[0] == "ok" {
      self = .paired(identifier: String(parts[1]))
    } else if reply == Self.wrongCodeReply {
      self = .wrongCode
    } else {
      let reason = reply.hasPrefix("error ") ? String(reply.dropFirst(6)) : reply
      self = .failed(reason: reason.isEmpty ? "the TV didn't answer" : reason)
    }
  }

  /// The note for the window and the `error` line for `tvcap pair`; nil once paired.
  var note: String? {
    switch self {
    case .paired: return nil
    case .wrongCode: return "That code didn't match."
    case .failed(let reason): return "Couldn't pair: \(reason)."
    }
  }
}
