// Draws BibleAtlas/Verse/LinksGlow.heic: every link with 8 or more votes, the
// light the links map lies on. The site adds it up afresh on the graphics chip
// (web/src/gl/arcs.ts); here nothing in it ever changes, so it is drawn once.
// Run after `make data` when the links change (LinksTests says when they have):
//   swift -O ios/scripts/glow.swift [path to the repository, if not this one]
//
// The left edge is the line of the Bible, the right edge the tallest arc, the
// top Genesis 1:1 and the bottom Revelation 22:21. An arc keeps its shape when
// that box is stretched, so one picture fits the map at every size. It is light
// on black, to be laid over the sky with "screen", as the site lays its own.
// The numbers here are LinksMap.swift's and must stay equal to them.

import CoreGraphics
import Foundation
import ImageIO

let here = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let repo = CommandLine.arguments.count > 1 ? URL(fileURLWithPath: CommandLine.arguments[1]) : here.appendingPathComponent("../..").standardizedFileURL
let W = 960, H = 1200

// MARK: the links

let file = try Data(contentsOf: repo.appendingPathComponent("web/public/data/atlas.bin"))
func whole(_ at: Int, _ bytes: Int) -> Int { (0..<bytes).reduce(0) { $0 | Int(file[at + $1]) << (8 * $1) } }
/// A section of atlas.bin as whole numbers (container.rs).
func column(_ name: String, _ bytes: Int) -> [Int] {
    for i in 0..<whole(8, 4) {
        let at = 16 + i * 32
        guard String(decoding: file[at..<at + 16].prefix { $0 != 0 }, as: UTF8.self) == name else { continue }
        let count = whole(at + 20, 4), from = whole(at + 24, 4)
        return (0..<count).map { whole(from + $0 * bytes, bytes) }
    }
    fatalError("atlas.bin has no \(name)")
}
let book = column("v_book", 1), off = column("x_off", 4), dst = column("x_dst", 4)
let votes = column("x_votes", 2).map { $0 > 32767 ? $0 - 65536 : $0 }
let n = book.count, matthew = book.firstIndex(of: 39)!

// MARK: the shape and the colors

/// How far down the line a verse is: the Old Testament the top 45 in 100, the New the last 52.
func down(_ v: Int) -> Double {
    v < matthew ? 0.449 * Double(v) / Double(matthew - 1) : 0.478 + 0.522 * Double(v - matthew) / Double(n - 1 - matthew)
}
let stops: [SIMD3<Double>] = [0xff5f6d, 0xff9a4a, 0xffd34e, 0x8be36f, 0x2fd6c5, 0x4b9bff, 0x8c6dff, 0xe86bff].map {
    SIMD3(Double($0 >> 16 & 255), Double($0 >> 8 & 255), Double($0 & 255)) / 255
}
/// The site's color for a link: where its earlier end is in the canon, with 40 verses' room between books.
func hue(_ v: Int) -> SIMD3<Double> {
    let f = (Double(v) + 0.5 + 40 * Double(book[v])) / Double(n + 40 * 65) * 7
    let i = min(Int(f), 6)
    return stops[i] + (stops[i + 1] - stops[i]) * (f - Double(i))
}

// MARK: adding the light

var light = [SIMD3<Double>](repeating: .zero, count: W * H)
var drawn = 0, mark = 0
for v in 0..<n {
    for e in off[v]..<off[v + 1] where votes[e] >= 8 {
        let u = dst[e]
        drawn += 1
        mark = (mark &* 31 &+ v &* 7 &+ u &+ votes[e]) & 0xffff_ffff
        let a = down(v) * Double(H - 1), b = down(u) * Double(H - 1)
        let tall = pow(abs(down(u) - down(v)), 0.6) * Double(W - 1)
        let c = hue(min(u, v)) * (0.25 + 0.75 * min(1, log(Double(votes[e])) / log(150)))
        // One dab for each half pixel along the arc, shared between the pixels around it.
        let dabs = max(2, Int((abs(b - a) + 2 * tall) * 2))
        for i in 0..<dabs {
            let t = (Double(i) + 0.5) / Double(dabs)
            let y = a + (b - a) * t, x = tall * sin(.pi * t)
            let long = hypot(b - a, tall * .pi * cos(.pi * t)) / Double(dabs)
            let ix = Int(x), iy = Int(y), fx = x - Double(ix), fy = y - Double(iy)
            for (dx, dy, part) in [(0, 0, (1 - fx) * (1 - fy)), (1, 0, fx * (1 - fy)), (0, 1, (1 - fx) * fy), (1, 1, fx * fy)] where ix + dx < W && iy + dy < H {
                light[(iy + dy) * W + ix + dx] += c * (part * long)
            }
        }
    }
}

// MARK: the site's tone map, which keeps each color its own where links crowd

let strength = min(0.5, 0.03 * (8.0 / 4).squareRoot()) * 1.15
var pixels = [UInt8](repeating: 255, count: W * H * 4)
for i in light.indices {
    let a = light[i] * strength, peak = a.max()
    var c = peak > 0 ? a / peak * (1 - exp(-peak)) : .zero
    let s = min(max((peak - 2.5) / 6.5, 0), 1)
    c += (SIMD3(repeating: 1) - c) * (s * s * (3 - 2 * s) * 0.35)
    for k in 0..<3 { pixels[i * 4 + k] = UInt8((min(max(c[k], 0), 1) * 255).rounded()) }
}

let image = CGImage(
    width: W, height: H, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: W * 4,
    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
    provider: CGDataProvider(data: Data(pixels) as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent
)!
let out = here.appendingPathComponent("../BibleAtlas/Verse/LinksGlow.heic").standardizedFileURL
let to = CGImageDestinationCreateWithURL(out as CFURL, "public.heic" as CFString, 1, nil)!
// The links it was drawn from, for LinksTests.
let from = "\(drawn) links, \(mark)"
CGImageDestinationAddImage(to, image, [
    kCGImageDestinationLossyCompressionQuality: 0.72,
    kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFImageDescription: from],
] as CFDictionary)
guard CGImageDestinationFinalize(to) else { fatalError("could not write \(out.lastPathComponent)") }
print("\(out.lastPathComponent): \(from), \(try Data(contentsOf: out).count / 1024) KB")
