import Foundation
import Metal
import PocketXRCore

/// 2D mode checked from a terminal, with no glasses: PocketXR --flat-test.
///
/// The renderer is given made-up pictures and draws them off screen as the glasses would get them: 1920 x 1080 at its
/// own size, which must come back byte for byte; a 2880 x 1080 picture larger than the glasses, whose left 1920
/// pixels must come back as they are; a HiDPI 3840 x 2160 picture of 2 x 2 blocks, which must average each block to
/// the block's colour; and a 960 x 540 picture at half scale, whose edges must be the black around it. No window, no
/// permission and no screen is read.
enum FlatTools {
    static func run() -> Int32 {
        guard let device = MTLCreateSystemDefaultDevice() else {
            print("No graphics card that Metal can use: nothing was drawn.")
            return 1
        }
        guard let renderer = FlatRenderer(device: device, pixelFormat: .bgra8Unorm) else {
            print("The 2D mode renderer could not be made (its shaders did not compile; see the line above).")
            return 1
        }
        var ok = true
        func result(_ name: String, _ pass: Bool, _ detail: String = "") {
            print("\(pass ? "ok" : "FAIL")  \(name)\(detail.isEmpty ? "" : ": \(detail)")")
            ok = ok && pass
        }

        // A picture at its own size comes back byte for byte.
        if let source = bytePattern(width: 1920, height: 1080, device: device),
           let drawn = draw(renderer, device: device, source: source, rect: SIMD4<Float>(0, 0, 1920, 1080),
                            target: (1920, 1080)) {
            let same = compare(drawn.pixels, drawnWidth: drawn.width, source: source.pixels, sourceWidth: source.width,
                               sourceHeight: source.height, from: (0, 0), size: (1920, 1080), tolerance: 0)
            result("1920 x 1080 at its own size is 1:1", same.failed == 0, same.detail)
        } else {
            result("1920 x 1080 at its own size is 1:1", false, "the picture could not be made")
        }

        // A wide picture, larger than the glasses: its left 1920 pixels are the glasses' picture, at one texel a pixel.
        if let source = bytePattern(width: 2880, height: 1080, device: device),
           let drawn = draw(renderer, device: device, source: source, rect: SIMD4<Float>(0, 0, 2880, 1080),
                            target: (1920, 1080)) {
            let same = compare(drawn.pixels, drawnWidth: drawn.width, source: source.pixels, sourceWidth: source.width,
                               sourceHeight: source.height, from: (0, 0), size: (1920, 1080), tolerance: 0)
            result("2880 x 1080 is clipped at its left 1920 pixels, 1:1", same.failed == 0, same.detail)
        } else {
            result("2880 x 1080 is clipped at its left 1920 pixels, 1:1", false, "the picture could not be made")
        }

        // HiDPI: a 2x picture in 2 x 2 blocks. Each glasses pixel averages one block, so text-sized detail stays whole.
        if let source = blockPattern(width: 3840, height: 2160, device: device),
           let drawn = draw(renderer, device: device, source: source, rect: SIMD4<Float>(0, 0, 1920, 1080),
                            target: (1920, 1080)) {
            let same = compare(drawn.pixels, drawnWidth: drawn.width, source: source.pixels, sourceWidth: source.width,
                               sourceHeight: source.height, from: (0, 0), size: (1920, 1080), tolerance: 1,
                               sourceStep: 2)
            result("3840 x 2160 HiDPI averages each 2 x 2 block", same.failed == 0, same.detail)
        } else {
            result("3840 x 2160 HiDPI averages each 2 x 2 block", false, "the picture could not be made")
        }

        // Half scale: the picture is in the middle, the rest black.
        if let source = solid(width: 960, height: 540, red: 0x20, green: 0x80, blue: 0x40, device: device),
           let drawn = draw(renderer, device: device, source: source, rect: SIMD4<Float>(480, 270, 960, 540),
                            target: (1920, 1080)) {
            let middle = pixel(drawn.pixels, drawn.width, x: 960, y: 540)
            let corner = pixel(drawn.pixels, drawn.width, x: 10, y: 10)
            let pass = abs(Int(middle.b) - 0x40) <= 1 && abs(Int(middle.g) - 0x80) <= 1 && abs(Int(middle.r) - 0x20) <= 1
                && corner.b == 0 && corner.g == 0 && corner.r == 0
            result("960 x 540 at half scale is centred, black around", pass)
        } else {
            result("960 x 540 at half scale is centred, black around", false, "the picture could not be made")
        }

        return ok ? 0 : 1
    }

    /// Blue, green, red, alpha, top row first: each pixel's place in the picture, so a shift or a missed texel shows.
    private static func bytePattern(width: Int, height: Int, device: MTLDevice) -> (pixels: [UInt8], width: Int, height: Int, texture: MTLTexture)? {
        var p = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let o = (y * width + x) * 4
                p[o] = UInt8((x ^ y) & 0xFF)
                p[o + 1] = UInt8(y & 0xFF)
                p[o + 2] = UInt8(x & 0xFF)
                p[o + 3] = 255
            }
        }
        return texture(p, width: width, height: height, device: device).map { (pixels: p, width: width, height: height, texture: $0) }
    }

    /// A 2x picture whose 2 x 2 blocks are one colour: after averaging, each glasses pixel is the block's colour.
    private static func blockPattern(width: Int, height: Int, device: MTLDevice) -> (pixels: [UInt8], width: Int, height: Int, texture: MTLTexture)? {
        var p = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let bx = x / 2, by = y / 2
                let o = (y * width + x) * 4
                p[o] = UInt8((bx ^ by) & 0xFF)
                p[o + 1] = UInt8(by & 0xFF)
                p[o + 2] = UInt8(bx & 0xFF)
                p[o + 3] = 255
            }
        }
        return texture(p, width: width, height: height, device: device).map { (pixels: p, width: width, height: height, texture: $0) }
    }

    private static func solid(width: Int, height: Int, red: UInt8, green: UInt8, blue: UInt8,
                              device: MTLDevice) -> (pixels: [UInt8], width: Int, height: Int, texture: MTLTexture)? {
        var p = [UInt8](repeating: 255, count: width * height * 4)
        for i in stride(from: 0, to: p.count, by: 4) {
            p[i] = blue
            p[i + 1] = green
            p[i + 2] = red
        }
        return texture(p, width: width, height: height, device: device).map { (pixels: p, width: width, height: height, texture: $0) }
    }

    private static func texture(_ pixels: [UInt8], width: Int, height: Int, device: MTLDevice) -> MTLTexture? {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        d.usage = .shaderRead
        guard pixels.count >= width * height * 4, let t = device.makeTexture(descriptor: d) else { return nil }
        t.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: pixels, bytesPerRow: width * 4)
        return t
    }

    /// One picture drawn as one 2D mode rectangle into a target, read back blue, green, red, alpha, top row first.
    private static func draw(_ renderer: FlatRenderer, device: MTLDevice, source: (pixels: [UInt8], width: Int, height: Int, texture: MTLTexture),
                             rect: SIMD4<Float>, target: (width: Int, height: Int)) -> (pixels: [UInt8], width: Int, height: Int)? {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: target.width, height: target.height,
                                                         mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .managed
        guard let out = device.makeTexture(descriptor: d) else { return nil }
        var commands: MTLCommandBuffer?
        renderer.draw(into: out, sprites: [FlatSprite(texture: source.texture, rect: rect, brightness: 1, snap: true)]) { cb in
            if let blit = cb.makeBlitCommandEncoder() {
                blit.synchronize(resource: out)
                blit.endEncoding()
            }
            commands = cb
        }
        commands?.waitUntilCompleted()
        guard commands?.error == nil else {
            print("Drawing failed: \(commands?.error?.localizedDescription ?? "unknown")")
            return nil
        }
        var p = [UInt8](repeating: 0, count: target.width * target.height * 4)
        out.getBytes(&p, bytesPerRow: target.width * 4, from: MTLRegionMake2D(0, 0, target.width, target.height), mipmapLevel: 0)
        return (p, target.width, target.height)
    }

    /// How many pixels of [drawn] differ from [source]'s pixels starting at [from], for [size], [sourceStep] source
    /// pixels a drawn pixel (1, or 2 for a picture that is averaged in 2 x 2 blocks).
    private static func compare(_ drawn: [UInt8], drawnWidth: Int, source: [UInt8], sourceWidth: Int, sourceHeight: Int,
                                from: (x: Int, y: Int), size: (width: Int, height: Int), tolerance: Int,
                                sourceStep: Int = 1) -> (failed: Int, detail: String) {
        var failed = 0
        var first = ""
        for y in 0..<size.height {
            for x in 0..<size.width {
                let sx = from.x + x * sourceStep
                let sy = from.y + y * sourceStep
                guard sx < sourceWidth, sy < sourceHeight else { continue }
                let so = (sy * sourceWidth + sx) * 4
                let doff = (y * drawnWidth + x) * 4
                let diff = (0..<3).map { abs(Int(drawn[doff + $0]) - Int(source[so + $0])) }.max() ?? 0
                if diff > tolerance {
                    failed += 1
                    if first.isEmpty {
                        first = "at \(x),\(y): \(drawn[doff])/\(drawn[doff + 1])/\(drawn[doff + 2]) not \(source[so])/\(source[so + 1])/\(source[so + 2])"
                    }
                }
            }
        }
        return (failed, failed == 0 ? "\(size.width) x \(size.height) match" : "\(failed) pixels differ, first \(first)")
    }

    private static func pixel(_ p: [UInt8], _ width: Int, x: Int, y: Int) -> (b: UInt8, g: UInt8, r: UInt8) {
        let o = (y * width + x) * 4
        return (p[o], p[o + 1], p[o + 2])
    }
}
