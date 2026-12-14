import AppKit

func makeGIFFile(from movie: URL, _ done: @escaping (Result<URL, Error>) -> Void) {
  let output = movie.deletingPathExtension().appendingPathExtension("gif")
  guard let ffmpeg = ["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg"].first(where: FileManager.default.isExecutableFile) else {
    return done(.failure(NSError(domain: "tvcap", code: 30, userInfo: [NSLocalizedDescriptionKey: "ffmpeg not found"])))
  }
  let process = Process()
  process.executableURL = URL(fileURLWithPath: ffmpeg)
  process.arguments = ["-v", "error", "-y", "-i", movie.path, "-vf",
                       "fps=15,scale=960:-1:flags=lanczos,split[a][b];[a]palettegen=stats_mode=diff[p];[b][p]paletteuse=dither=bayer:bayer_scale=5",
                       output.path]
  process.terminationHandler = { p in
    DispatchQueue.main.async {
      done(p.terminationStatus == 0 ? .success(output)
        : .failure(NSError(domain: "tvcap", code: 31, userInfo: [NSLocalizedDescriptionKey: "ffmpeg failed"])))
    }
  }
  do { try process.run() } catch { done(.failure(error)) }
}
