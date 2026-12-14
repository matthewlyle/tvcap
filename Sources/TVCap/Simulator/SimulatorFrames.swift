import AVFoundation
import SimBridge
import CoreVideo
import SimBridge
import Foundation
import VideoToolbox

final class SimulatorFrames {
  private var pool: CVPixelBufferPool?
  private var poolSize = CGSize.zero
  private var transfer: VTPixelTransferSession?

  func sample(from surface: IOSurfaceRef) -> CMSampleBuffer? {
    var wrapped: Unmanaged<CVPixelBuffer>?
    CVPixelBufferCreateWithIOSurface(nil, surface, nil, &wrapped)
    guard let source = wrapped?.takeRetainedValue() else { return nil }
    let width = CVPixelBufferGetWidth(source), height = CVPixelBufferGetHeight(source)
    guard width > 0, height > 0 else { return nil }
    let scale = width > 1920 ? 1920 / CGFloat(width) : 1
    let size = CGSize(width: (CGFloat(width) * scale).rounded(), height: (CGFloat(height) * scale).rounded())
    if pool == nil || poolSize != size {
      CVPixelBufferPoolCreate(nil, nil, [
        kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey: Int(size.width), kCVPixelBufferHeightKey: Int(size.height),
        kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary, kCVPixelBufferMetalCompatibilityKey: true,
      ] as CFDictionary, &pool)
      poolSize = size
    }
    if transfer == nil { VTPixelTransferSessionCreate(allocator: nil, pixelTransferSessionOut: &transfer) }
    var made: CVPixelBuffer?
    guard let pool, let transfer, CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made) == kCVReturnSuccess, let frame = made,
      VTPixelTransferSessionTransferImage(transfer, from: source, to: frame) == noErr else { return nil }
    var format: CMVideoFormatDescription?
    CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: frame, formatDescriptionOut: &format)
    var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()), decodeTimeStamp: .invalid)
    var sample: CMSampleBuffer?
    guard let format else { return nil }
    CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: frame, formatDescription: format, sampleTiming: &timing, sampleBufferOut: &sample)
    return sample
  }
}

extension SimBridge: SimulatorDevice {}
