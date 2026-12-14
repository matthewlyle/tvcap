import AVFoundation
import AppKit

final class ExportStop: @unchecked Sendable {
  private let lock = NSLock()
  private var stopped = false
  func stop() { lock.withLock { stopped = true } }
  var isStopped: Bool { lock.withLock { stopped } }
}


enum VideoExport {
  struct Failure: LocalizedError {
    let errorDescription: String?
  }

  static func write(_ asset: AVURLAsset, range: CMTimeRange, composition start: Composition, scale: CGFloat, to url: URL,
                    cancelled: @escaping () -> Bool = { false }, progress: @escaping (Double) -> Void) async throws {
    // The target may be the file being read.
    let temp = url.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).mov")
    do {
      try await write(asset, range: range, composition: start, scale: scale, temp: temp, cancelled: cancelled, progress: progress)
      try? FileManager.default.removeItem(at: url)
      try FileManager.default.moveItem(at: temp, to: url)
    } catch {
      try? FileManager.default.removeItem(at: temp)
      throw error
    }
  }

  private static func write(_ asset: AVURLAsset, range: CMTimeRange, composition start: Composition, scale: CGFloat, temp url: URL,
                            cancelled: @escaping () -> Bool, progress: @escaping (Double) -> Void) async throws {
    let reader = try AVAssetReader(asset: asset)
    reader.timeRange = range
    let writer = try AVAssetWriter(outputURL: url, fileType: .mov)

    guard let videoTrack = try await asset.loadTracks(withMediaType: .video).first else { throw Failure(errorDescription: "The file has no video.") }
    let frameRate = try await videoTrack.load(.nominalFrameRate)
    let videoOut = AVAssetReaderTrackOutput(track: videoTrack, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
    videoOut.alwaysCopiesSampleData = false
    reader.add(videoOut)

    let size = start.layout.size
    let width = Int(size.width * scale) & ~1, height = Int(size.height * scale) & ~1
    let videoIn = AVAssetWriterInput(mediaType: .video, outputSettings: [
      // H.264 stops at 4096 x 2304.
      AVVideoCodecKey: width > 4096 || height > 2304 ? AVVideoCodecType.hevc : AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
      AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: width * height * 6, AVVideoExpectedSourceFrameRateKey: max(frameRate, 30)],
    ])
    videoIn.expectsMediaDataInRealTime = false
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: videoIn, sourcePixelBufferAttributes: [
      kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: width,
      kCVPixelBufferHeightKey as String: height,
    ])
    writer.add(videoIn)

    var audioOut: AVAssetReaderTrackOutput?, audioIn: AVAssetWriterInput?
    if let audioTrack = try await asset.loadTracks(withMediaType: .audio).first,
      let description = try await audioTrack.load(.formatDescriptions).first,
      let basic = CMAudioFormatDescriptionGetStreamBasicDescription(description)?.pointee {
      let output = AVAssetReaderTrackOutput(track: audioTrack, outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM])
      let input = AVAssetWriterInput(mediaType: .audio, outputSettings: [
        AVFormatIDKey: kAudioFormatMPEG4AAC, AVNumberOfChannelsKey: min(Int(basic.mChannelsPerFrame), 2),
        AVSampleRateKey: basic.mSampleRate, AVEncoderBitRateKey: 192_000,
      ])
      if reader.canAdd(output), writer.canAdd(input) {
        reader.add(output)
        writer.add(input)
        (audioOut, audioIn) = (output, input)
      }
    }

    guard reader.startReading() else { throw reader.error ?? Failure(errorDescription: "Couldn’t read the video.") }
    guard writer.startWriting() else { throw writer.error ?? Failure(errorDescription: "Couldn’t write the video.") }
    writer.startSession(atSourceTime: range.start)

    let total = max(range.duration.seconds, 0.001)
    var composition = start
    let videoQueue = DispatchQueue(label: "tvcap.export.video"), audioQueue = DispatchQueue(label: "tvcap.export.audio")
    // The writer interleaves sound and picture. Each input needs its own queue.
    await withTaskGroup(of: Void.self) { group in
      group.addTask {
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
          videoIn.requestMediaDataWhenReady(on: videoQueue) {
            while videoIn.isReadyForMoreMediaData {
              let more: Bool = autoreleasepool {
                guard !cancelled(), writer.status == .writing,
                  let sample = videoOut.copyNextSampleBuffer(), let buffer = CMSampleBufferGetImageBuffer(sample) else { return false }
                let time = CMSampleBufferGetPresentationTimeStamp(sample)
                guard let frame = VideoClip.image(buffer), let pool = adaptor.pixelBufferPool else { return true }
                var out: CVPixelBuffer?
                CVPixelBufferPoolCreatePixelBuffer(nil, pool, &out)
                guard let out else { return true }
                composition.setFrame(frame)
                CVPixelBufferLockBaseAddress(out, [])
                if let context = CGContext(data: CVPixelBufferGetBaseAddress(out), width: width, height: height, bitsPerComponent: 8,
                                           bytesPerRow: CVPixelBufferGetBytesPerRow(out), space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                           bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) {
                  context.setFillColor(NSColor.black.cgColor)
                  context.fill(CGRect(x: 0, y: 0, width: width, height: height))
                  composition.draw(in: context, height: height, scale: CGFloat(width) / size.width)
                }
                CVPixelBufferUnlockBaseAddress(out, [])
                guard adaptor.append(out, withPresentationTime: time) else { return false }
                progress(min((time - range.start).seconds / total, 1))
                return true
              }
              if !more {
                videoIn.markAsFinished()
                return done.resume()
              }
            }
          }
        }
      }
      if let audioOut, let audioIn {
        group.addTask {
          await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            audioIn.requestMediaDataWhenReady(on: audioQueue) {
              while audioIn.isReadyForMoreMediaData {
                guard !cancelled(), writer.status == .writing, let sample = audioOut.copyNextSampleBuffer(), audioIn.append(sample) else {
                  audioIn.markAsFinished()
                  return done.resume()
                }
              }
            }
          }
        }
      }
    }
    if cancelled() {
      reader.cancelReading()
      writer.cancelWriting()
      throw CancellationError()
    }
    if reader.status == .failed { writer.cancelWriting(); throw reader.error ?? Failure(errorDescription: "Reading the video failed.") }
    if writer.status == .failed { throw writer.error ?? Failure(errorDescription: "Writing the video failed.") }
    await writer.finishWriting()
    if writer.status != .completed { throw writer.error ?? Failure(errorDescription: "Writing the video failed.") }
  }
}
