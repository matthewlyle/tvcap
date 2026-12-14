import AVFoundation
import AppKit
import CoreImage
import UniformTypeIdentifiers

final class VideoClip {
  let asset: AVURLAsset
  let duration: Double
  let player: AVPlayer
  let output = AVPlayerItemVideoOutput(pixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
  var start: Double
  var end: Double
  private static let ciContext = CIContext(options: [.cacheIntermediates: false])

  init(asset: AVURLAsset, duration: Double) {
    self.asset = asset
    self.duration = duration
    start = 0
    end = duration
    let item = AVPlayerItem(asset: asset)
    item.add(output)
    player = AVPlayer(playerItem: item)
    player.actionAtItemEnd = .none
  }

  static func isVideo(_ url: URL) -> Bool {
    UTType(filenameExtension: url.pathExtension)?.conforms(to: .movie) == true
  }

  static func load(_ url: URL, done: @escaping (VideoClip?, CGImage?) -> Void) {
    let asset = AVURLAsset(url: url)
    Task {
      guard let duration = try? await asset.load(.duration).seconds, duration > 0 else { return await MainActor.run { done(nil, nil) } }
      let generator = AVAssetImageGenerator(asset: asset)
      generator.appliesPreferredTrackTransform = true
      generator.requestedTimeToleranceBefore = .zero
      generator.requestedTimeToleranceAfter = .zero
      let image = try? await generator.image(at: .zero).image
      await MainActor.run { done(image == nil ? nil : VideoClip(asset: asset, duration: duration), image) }
    }
  }

  static func image(_ buffer: CVPixelBuffer) -> CGImage? {
    let image = CIImage(cvPixelBuffer: buffer)
    return ciContext.createCGImage(image, from: image.extent, format: .BGRA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
  }

  func currentFrame(at time: CMTime? = nil) -> CGImage? {
    let time = time ?? player.currentTime()
    guard output.hasNewPixelBuffer(forItemTime: time), let buffer = output.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil) else { return nil }
    return Self.image(buffer)
  }

  func exactFrame(at seconds: Double, done: @escaping (CGImage?) -> Void) {
    let generator = AVAssetImageGenerator(asset: asset)
    generator.appliesPreferredTrackTransform = true
    generator.requestedTimeToleranceBefore = .zero
    generator.requestedTimeToleranceAfter = .zero
    generator.generateCGImageAsynchronously(for: CMTime(seconds: seconds, preferredTimescale: 600)) { image, _, _ in
      DispatchQueue.main.async { done(image) }
    }
  }

  func thumbnails(count: Int, height: CGFloat, done: @escaping ([CGImage]) -> Void) {
    let generator = AVAssetImageGenerator(asset: asset)
    generator.appliesPreferredTrackTransform = true
    generator.maximumSize = CGSize(width: height * 4, height: height * 2)
    let times = (0..<count).map { CMTime(seconds: duration * (Double($0) + 0.5) / Double(count), preferredTimescale: 600) }
    Task {
      var images: [CGImage] = []
      for time in times { if let image = try? await generator.image(at: time).image { images.append(image) } }
      await MainActor.run { [images] in done(images) }
    }
  }
}
