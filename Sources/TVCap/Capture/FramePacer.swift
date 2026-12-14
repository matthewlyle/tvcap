import Foundation

struct FramePacer {
  private var lags: [(arrived: Double, lag: Double)] = []
  private(set) var lead: Double?
  private(set) var hold: Double = 0

  mutating func note(arrived: Double, pts: Double) {
    lags.append((arrived, arrived - pts))
    if let first = lags.firstIndex(where: { arrived - $0.arrived < 4 }), first > 0 { lags.removeFirst(first) }
    let sorted = lags.map(\.lag).sorted()
    let fastest = sorted[0]
    let wanted = fastest + min(max(sorted[sorted.count * 95 / 100] - fastest + 0.012, 0.02), 0.2)
    if let current = lead, wanted < current, current - wanted <= 0.25 {
      lead = current - min(current - wanted, 0.0004)
    } else {
      lead = wanted
    }
    hold = (lead ?? fastest) - fastest
  }

  func due(at time: Double) -> Double { lead.map { time - $0 } ?? .infinity }
}
