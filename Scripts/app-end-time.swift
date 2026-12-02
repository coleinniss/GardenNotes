// Prints the time (seconds) where a recording stops showing the app: the clip ends on the home screen after
// XCUITest quits the app, so this finds the last frame that still looks different from the final frame.
//   swift Scripts/app-end-time.swift clip.mp4
import AVFoundation
import CoreGraphics

let asset = AVURLAsset(url: URL(fileURLWithPath: CommandLine.arguments[1]))
let duration = CMTimeGetSeconds(asset.duration)
let gen = AVAssetImageGenerator(asset: asset)
gen.maximumSize = CGSize(width: 64, height: 64)
gen.requestedTimeToleranceBefore = .zero; gen.requestedTimeToleranceAfter = .zero

func pixels(_ t: Double) -> [UInt8]? {
    guard let img = try? gen.copyCGImage(at: CMTime(seconds: max(0, t), preferredTimescale: 600), actualTime: nil) else { return nil }
    var buf = [UInt8](repeating: 0, count: 64 * 64 * 4)
    let ctx = CGContext(data: &buf, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 256,
                        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.draw(img, in: CGRect(x: 0, y: 0, width: 64, height: 64))
    return buf
}
guard let last = pixels(duration - 0.05) else { print(duration); exit(0) }
var t = duration - 0.1
while t > 0, let p = pixels(t) {
    let diff = zip(p, last).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) } / p.count
    if diff > 40 { print(String(format: "%.2f", min(duration, t + 0.05))); exit(0) } // still clearly the app
    t -= 0.1
}
print(duration)
