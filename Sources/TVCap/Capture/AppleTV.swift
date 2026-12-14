import AVFoundation
import CoreMediaIO

enum AppleTV {
  /// CoreMediaIO hides screen capture devices until these are set.
  static func allowDiscovery() {
    for selector in [kCMIOHardwarePropertyAllowScreenCaptureDevices, kCMIOHardwarePropertyAllowWirelessScreenCaptureDevices] {
      var prop = CMIOObjectPropertyAddress(
        mSelector: CMIOObjectPropertySelector(selector),
        mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
        mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
      var on: UInt32 = 1
      CMIOObjectSetPropertyData(CMIOObjectID(kCMIOObjectSystemObject), &prop, 0, nil, UInt32(MemoryLayout<UInt32>.size), &on)
    }
  }

  static func devices() -> [AVCaptureDevice] {
    AVCaptureDevice.DiscoverySession(deviceTypes: [.external], mediaType: .muxed, position: .unspecified).devices
  }
}
