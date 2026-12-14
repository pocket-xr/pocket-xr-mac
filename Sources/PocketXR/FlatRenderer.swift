import Metal
import PocketXRCore
import QuartzCore
import simd

/// One screen in the 2D mode view: its picture and where its rectangle goes in the glasses' picture, pixels, top left
/// at (0, 0). It is drawn as it is, not projected, bent or turned: a rectangle translated by the head.
struct FlatSprite {
    var texture: MTLTexture
    var rect: SIMD4<Float> // x, y, width, height in the glasses' pixels
    var brightness: Float
    /// Round the rectangle to whole pixels: the picture is at rest, so it is drawn one screen pixel to one glasses
    /// pixel. While the head moves it stays fractional, so the movement is smooth.
    var snap: Bool
}

/// Draws the 2D mode view: each screen a textured rectangle in the glasses' picture, translated by the head and
/// clipped by the picture. No vertices in space, no projection, no curve, no corners, no glow, no edge fade. The
/// screen's picture is sampled at one texel a pixel when it is at its own resolution; a HiDPI or scaled picture is
/// sampled over each pixel's footprint, so text stays whole.
final class FlatRenderer {
    let device: MTLDevice
    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private let sampler: MTLSamplerState

    private struct FlatUniforms {
        var viewport: SIMD2<Float> // the glasses' picture, pixels
        var pad0: SIMD2<Float> = .zero
        var rect: SIMD4<Float> // x, y, width, height, pixels
        var brightness: Float = 1
        var pad1: Float = 0
        var pad2: Float = 0
        var pad3: Float = 0
    }

    init?(device: MTLDevice, pixelFormat: MTLPixelFormat) {
        self.device = device
        guard let q = device.makeCommandQueue() else { return nil }
        queue = q
        do {
            let lib = try device.makeLibrary(source: Self.shaderSource, options: nil)
            let p = MTLRenderPipelineDescriptor()
            p.vertexFunction = lib.makeFunction(name: "flatVertex")
            p.fragmentFunction = lib.makeFunction(name: "flatFragment")
            p.colorAttachments[0].pixelFormat = pixelFormat
            p.colorAttachments[0].isBlendingEnabled = false
            pipeline = try device.makeRenderPipelineState(descriptor: p)
        } catch {
            plog("flat renderer: shaders failed: \(error)")
            return nil
        }
        let s = MTLSamplerDescriptor()
        s.minFilter = .linear
        s.magFilter = .linear
        s.mipFilter = .notMipmapped
        s.sAddressMode = .clampToEdge
        s.tAddressMode = .clampToEdge
        guard let samp = device.makeSamplerState(descriptor: s) else { return nil }
        sampler = samp
    }

    /// One frame into [drawable]: a black picture, then each sprite over it. A sprite larger than the picture is
    /// clipped by it; a sprite off the picture is not seen. [drawable]'s texture is the glasses' whole picture.
    func draw(drawable: CAMetalDrawable, sprites: [FlatSprite]) {
        draw(into: drawable.texture, sprites: sprites) { $0.present(drawable) }
    }

    /// The same frame into a texture, for a drawable or one read back (PocketXR --flat-test). [finish] is given the
    /// commands before they are sent, to present the drawable or read the picture back.
    func draw(into target: MTLTexture, sprites: [FlatSprite], finish: ((MTLCommandBuffer) -> Void)? = nil) {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        guard let cb = queue.makeCommandBuffer(), let enc = cb.makeRenderCommandEncoder(descriptor: pass) else { return }
        enc.setRenderPipelineState(pipeline)
        enc.setFragmentSamplerState(sampler, index: 0)
        let viewport = SIMD2<Float>(Float(target.width), Float(target.height))
        for sprite in sprites {
            guard sprite.rect.z > 0, sprite.rect.w > 0 else { continue }
            var rect = sprite.rect
            if sprite.snap {
                // The picture is at rest: whole pixels, so a screen at its own resolution is one to one. The still
                // lock decides; while the head moves the rectangle stays fractional and the movement is smooth.
                rect.x = rect.x.rounded()
                rect.y = rect.y.rounded()
            }
            var u = FlatUniforms(viewport: viewport, rect: rect, brightness: sprite.brightness)
            enc.setVertexBytes(&u, length: MemoryLayout<FlatUniforms>.stride, index: 0)
            enc.setFragmentBytes(&u, length: MemoryLayout<FlatUniforms>.stride, index: 0)
            enc.setFragmentTexture(sprite.texture, index: 0)
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        }
        enc.endEncoding()
        finish?(cb)
        cb.commit()
    }

    static let shaderSource = """
    #include <metal_stdlib>
    using namespace metal;

    struct FlatUniforms {
        float2 viewport;
        float2 pad0;
        float4 rect;
        float brightness;
        float pad1;
        float pad2;
        float pad3;
    };

    struct FlatOut {
        float4 position [[position]];
        float2 uv;
    };

    // A rectangle in the glasses' picture, pixels, top left at (0, 0), as two triangles. The picture's top left is
    // uv (0, 0).
    vertex FlatOut flatVertex(uint vid [[vertex_id]], constant FlatUniforms &u [[buffer(0)]]) {
        float2 corners[4] = { float2(0.0, 0.0), float2(1.0, 0.0), float2(0.0, 1.0), float2(1.0, 1.0) };
        float2 c = corners[vid];
        float2 p = u.rect.xy + c * u.rect.zw;
        FlatOut o;
        o.position = float4(p.x / u.viewport.x * 2.0 - 1.0, 1.0 - p.y / u.viewport.y * 2.0, 0.0, 1.0);
        o.uv = c;
        return o;
    }

    // The screen's picture for one glasses pixel. At its own size one sample, as it is; drawn smaller (HiDPI, or a
    // scale under 1) the samples cover the glasses pixel's footprint, so no screen pixel is skipped and text stays
    // whole. The rectangle's width and height in pixels are the picture's size on the glasses; the texture's size is
    // its own. No projection: uv is linear across the rectangle.
    fragment float4 flatFragment(FlatOut in [[stage_in]], constant FlatUniforms &u [[buffer(0)]],
                                 texture2d<float> tex [[texture(0)]], sampler s [[sampler(0)]]) {
        float2 size = max(u.rect.zw, float2(1.0));
        float2 foot = float2(tex.get_width(), tex.get_height()) / size;
        float n = clamp(ceil(max(foot.x, foot.y)), 1.0, 4.0);
        if (n <= 1.0) {
            return float4(tex.sample(s, in.uv).rgb * u.brightness, 1.0);
        }
        int count = int(n);
        float2 duv = 1.0 / size;
        float3 sum = float3(0.0);
        for (int j = 0; j < count; j++) {
            for (int i = 0; i < count; i++) {
                float2 o = ((float(i) + 0.5) / n - 0.5) * duv;
                sum += tex.sample(s, in.uv + o).rgb;
            }
        }
        return float4(sum / float(count * count) * u.brightness, 1.0);
    }
    """
}
