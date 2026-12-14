import Darwin
import Foundation

// MARK: - Unix sockets

func unixAddress(_ path: String) -> sockaddr_un? {
  var addr = sockaddr_un()
  addr.sun_family = sa_family_t(AF_UNIX)
  let bytes = Array(path.utf8)
  guard bytes.count < MemoryLayout.size(ofValue: addr.sun_path) else { return nil }
  withUnsafeMutableBytes(of: &addr.sun_path) { $0.copyBytes(from: bytes) }
  return addr
}

func withSockaddr<T>(_ addr: inout sockaddr_un, _ body: (UnsafePointer<sockaddr>, socklen_t) -> T) -> T {
  withUnsafePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { body($0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
}

func readLine(_ fd: Int32) -> String {
  var data = Data()
  var byte: UInt8 = 0
  while data.count < 65536, read(fd, &byte, 1) == 1, byte != 10 { data.append(byte) }
  return String(decoding: data, as: UTF8.self)
}

func setTimeout(_ fd: Int32, seconds: Int) {
  var time = timeval(tv_sec: seconds, tv_usec: 0)
  setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &time, socklen_t(MemoryLayout<timeval>.size))
  setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &time, socklen_t(MemoryLayout<timeval>.size))
}

func ask(_ path: String, _ command: String, timeout: Int = 100) -> String? {
  guard let fd = connectUnix(path) else { return nil }
  defer { close(fd) }
  setTimeout(fd, seconds: timeout)
  guard writeAll(fd, command) else { return nil }
  let reply = readLine(fd)
  return reply.isEmpty ? nil : reply
}
func connectUnix(_ path: String) -> Int32? {
  guard var addr = unixAddress(path) else { return nil }
  let fd = socket(AF_UNIX, SOCK_STREAM, 0)
  guard withSockaddr(&addr, { connect(fd, $0, $1) }) == 0 else { close(fd); return nil }
  return fd
}

func writeAll(_ fd: Int32, _ text: String) -> Bool {
  let bytes = Array((text + "\n").utf8)
  return bytes.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) } == bytes.count
}
