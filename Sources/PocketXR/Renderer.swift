import Metal
import PocketXRCore
import QuartzCore
import simd

/// How one frame is to look, from the settings.
struct RenderOptions {
    /// Each eye's vertical field of view, degrees.
    var fovYDeg = 38.0
    /// The eyes' distance apart, metres.
    var ipd = 0.063
    /// The screens' brightness, 0.3 to 1.
    var brightness = 1.0
    /// The focused screen's outline, 0 off to 1, and its colour.
    var glow = 1.0
    var glowColor = Look.accent
    /// Which screen is focused (the one the pointer is on), nil for none.
    var focused: Int?
    var edgeFade = EdgeFade.soft
    /// One picture across the whole display even when it is 3840x1080: Steady mode, where the glasses show that
    /// picture as one wide flat canvas (Ultrawide), not as a left and a right eye.
    var mono = false
    /// Quick pointer: the panel the pointer is on and where on it (u, v, width, height), and its picture.
    var pointer: (panel: Int, rect: SIMD4<Float>)?
    var pointerTexture: MTLTexture?
    /// The pointer's ring (PointerLocator): the panel, where on it (u, v), its radius in the panel's 1080-high pixels
    /// and its strength, 0 to 1.
    var locator: (panel: Int, u: Float, v: Float, radius: Float, strength: Float)?
    /// Depth between windows (WindowDepth): 0 for off, else how much, 0.1 to 1. Drawn only with two eyes' pictures,
    /// and only for the screens the renderer has been given the windows of (Renderer.layers).
    var windowDepth = 0.0
    /// Night Shift in the glasses: per-channel gains for everything drawn, (1, 1, 1) neutral.
    var nightShift = NightShiftTint.neutral
}

/// One screen's windows for Depth between windows: [windows] front first, as WindowDepth.layers gives them; the level
/// each is drawn at now, in the same order (not whole while a window is on its way to a new level); and the desktop's.
struct ScreenLayers {
    var windows: [WindowLayer]
    var levels: [Double]
    var desktop: Double
}

/// Draws the Space on the glasses: each screen a textured panel (flat or bent round the head), seen from the head's
/// pose, once per eye in 3D side by side (each half of a 3840x1080 picture), else once. Corners are rounded and the
/// focused screen carries a rim of light. Then Pocket XR's edge fade, so panels end in black (the glasses show black
/// as see-through) rather than at a hard line.
///
/// With Depth between windows (WindowDepth), in 3D, a screen is drawn in several passes: the desktop, then its
/// windows from the back to the front (those next to each other in that order and at one level together), every
/// pass the same picture cut to its windows and drawn as far behind the screen as their level says.
final class Renderer {
    let device: MTLDevice
    private let queue: MTLCommandQueue
    private let panelPipeline: MTLRenderPipelineState
    private let layerPipeline: MTLRenderPipelineState
    private let fadePipeline: MTLRenderPipelineState
    private let sampler: MTLSamplerState
    /// Bound where no pointer is drawn, so the shader always has a texture there.
    private let blank: MTLTexture
    /// Each placement's mesh, made once and kept until the placement changes.
    private var meshes = [MeshKey: Mesh]()

    private struct MeshKey: Hashable {
        var yaw: Double, pitch: Double, width: Double, aspect: Double, distance: Double, curve: Double
        init(_ p: PanelPlacement) {
            yaw = p.yawDeg; pitch = p.pitchDeg; width = p.widthDeg; aspect = p.aspect; distance = p.distance; curve = p.curve
        }
    }

    private struct Mesh {
        var buffer: MTLBuffer
        var count: Int
    }

    private struct PanelUniforms {
        var mvp: simd_float4x4
        var tint: SIMD4<Float> // shown where there is no picture yet
        var glow: SIMD4<Float> // the rim's colour, alpha its strength
        var size: SIMD2<Float> // the panel's size in its own pixels, for the corners and the rim
        var hasTexture: Float
        var brightness: Float
        var pointer: SIMD4<Float> = .zero // Quick pointer on this panel: u, v, width, height
        var hasPointer: Float = 0
        var locator: SIMD4<Float> = .zero // the pointer's ring: u, v, radius in the panel's pixels, strength
        var locatorColor: SIMD4<Float> = .zero
        /// Depth between windows, for one pass: how many times further from the head than the screen it is drawn;
        /// the first and the last of the windows it draws (both WindowDepth.maxLayers for the desktop behind them
        /// all); and how far under a window in front this level can show, as a part of the screen's width.
        var layer: SIMD4<Float> = .zero
        /// Night Shift in the glasses: per-channel gains, (1, 1, 1) neutral.
        var nightShift: SIMD4<Float> = SIMD4(1, 1, 1, 1)
    }

    /// Each panel's windows, by panel, for Depth between windows: drawn only in 3D and with RenderOptions.windowDepth
    /// above 0. Nil, a missing entry, or no windows draws that screen as one picture, as without it.
    var layers = [ScreenLayers?]()

    private struct FadeUniforms {
        var size: SIMD2<Float> // the eye's viewport, pixels
        var pad: SIMD2<Float> = .zero
        var edges: SIMD4<Float> // fade widths, pixels: left, right, top, bottom
    }

    init?(device: MTLDevice, pixelFormat: MTLPixelFormat) {
        self.device = device
        guard let q = device.makeCommandQueue() else { return nil }
        queue = q
        do {
            let lib = try device.makeLibrary(source: Self.shaderSource, options: nil)
            let p = MTLRenderPipelineDescriptor()
            p.vertexFunction = lib.makeFunction(name: "panelVertex")
            p.fragmentFunction = lib.makeFunction(name: "panelFragment")
            p.colorAttachments[0].pixelFormat = pixelFormat
            // Corners are cut with alpha, over the black behind.
            p.colorAttachments[0].isBlendingEnabled = true
            p.colorAttachments[0].sourceRGBBlendFactor = .sourceAlpha
            p.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
            p.colorAttachments[0].sourceAlphaBlendFactor = .one
            p.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha
            panelPipeline = try device.makeRenderPipelineState(descriptor: p)
            // The same blending, with the shaders that draw one level of a screen.
            p.vertexFunction = lib.makeFunction(name: "layerVertex")
            p.fragmentFunction = lib.makeFunction(name: "layerFragment")
            layerPipeline = try device.makeRenderPipelineState(descriptor: p)
            let f = MTLRenderPipelineDescriptor()
            f.vertexFunction = lib.makeFunction(name: "fadeVertex")
            f.fragmentFunction = lib.makeFunction(name: "fadeFragment")
            f.colorAttachments[0].pixelFormat = pixelFormat
            f.colorAttachments[0].isBlendingEnabled = true
            f.colorAttachments[0].sourceRGBBlendFactor = .sourceAlpha
            f.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
            f.colorAttachments[0].sourceAlphaBlendFactor = .one
            f.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha
            fadePipeline = try device.makeRenderPipelineState(descriptor: f)
        } catch {
            plog("renderer: shaders failed: \(error)")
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
        let bd = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 1, height: 1, mipmapped: false)
        bd.usage = .shaderRead
        guard let b = device.makeTexture(descriptor: bd) else { return nil }
        b.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: [UInt8](repeating: 0, count: 4), bytesPerRow: 4)
        blank = b
    }

    /// The placement's mesh as a buffer of x, y, z, u, v per vertex (a triangle strip in head-centred space).
    private func mesh(for placement: PanelPlacement) -> Mesh? {
        let key = MeshKey(placement)
        if let m = meshes[key] { return m }
        // A change of layout leaves the old meshes unused; they are few, but not kept for ever.
        if meshes.count > 24 { meshes.removeAll() }
        let vertices: [PanelVertex] = placement.mesh(columns: placement.curve > 0 ? 64 : 1)
        var floats = [Float]()
        floats.reserveCapacity(vertices.count * 5)
        for v in vertices {
            floats.append(v.position.x)
            floats.append(v.position.y)
            floats.append(v.position.z)
            floats.append(v.uv.x)
            floats.append(v.uv.y)
        }
        guard !floats.isEmpty,
              let buffer = device.makeBuffer(bytes: floats, length: floats.count * MemoryLayout<Float>.stride, options: .storageModeShared)
        else { return nil }
        let m = Mesh(buffer: buffer, count: vertices.count)
        meshes[key] = m
        return m
    }

    /// One frame into [drawable]: [panels] seen from [head].
    func draw(drawable: CAMetalDrawable, head: Quat, panels: [(PanelPlacement, MTLTexture?)], options: RenderOptions) {
        draw(into: drawable.texture, head: head, panels: panels, options: options) { $0.present(drawable) }
    }

    /// One frame into [target], a drawable's texture or one made to be read back (PocketXR --window-depth). [finish]
    /// is given the commands before they are sent, to add showing the drawable or reading the picture back.
    func draw(into target: MTLTexture, head: Quat, panels: [(PanelPlacement, MTLTexture?)], options: RenderOptions,
              finish: (MTLCommandBuffer) -> Void) {
        let w = target.width, h = target.height
        let sbs = !options.mono && GlassesOptics.isSideBySide(width: w, height: h)
        // Depth between windows is seen by the two eyes' pictures differing: with one picture there is nothing to see.
        let depth = sbs && options.windowDepth > 0
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        guard let cb = queue.makeCommandBuffer(), let enc = cb.makeRenderCommandEncoder(descriptor: pass) else { return }
        let fade = options.edgeFade.widths
        // Each eye: its offset in metres (right positive), its viewport x and width, and which side is the outer one.
        let eyes: [(Double, Int, Int, Bool, Bool)] = sbs
            ? [(-options.ipd / 2, 0, w / 2, true, false), (options.ipd / 2, w / 2, w / 2, false, true)]
            : [(0, 0, w, true, true)]
        for (eyeX, vx, vw, leftOuter, rightOuter) in eyes {
            enc.setViewport(MTLViewport(originX: Double(vx), originY: 0, width: Double(vw), height: Double(h), znear: 0, zfar: 1))
            // Depth between windows narrows where a pass may draw; each eye starts with its whole half.
            let eye = MTLScissorRect(x: vx, y: 0, width: vw, height: h)
            enc.setScissorRect(eye)
            let proj = SpaceMath.perspective(fovYDeg: options.fovYDeg, aspect: Double(vw) / Double(h))
            let view = SpaceMath.view(head: head, eyeX: eyeX)
            let vp = proj * view
            enc.setRenderPipelineState(panelPipeline)
            enc.setFragmentSamplerState(sampler, index: 0)
            for (index, (placement, texture)) in panels.enumerated() {
                guard let mesh = mesh(for: placement) else { continue }
                let lit = options.focused == index && options.glow > 0 && panels.count > 1
                let g = options.glowColor
                // The panel's own pixels: 1080 high, so the corner and the rim are the same size on every screen.
                let size = SIMD2<Float>(Float(1080 * placement.aspect), 1080)
                var u = PanelUniforms(
                    mvp: vp,
                    tint: SIMD4(0.12, 0.14, 0.19, 1), // Pocket XR's raised glass, a placeholder until the first frame
                    glow: SIMD4(Float(g.r), Float(g.g), Float(g.b), lit ? Float(options.glow) : 0),
                    size: size,
                    hasTexture: texture == nil ? 0 : 1,
                    brightness: Float(options.brightness),
                    nightShift: SIMD4(options.nightShift, 1)
                )
                let pointerHere = options.pointer?.panel == index && options.pointerTexture != nil
                if pointerHere, let spot = options.pointer {
                    u.pointer = spot.rect
                    u.hasPointer = 1
                }
                if let ring = options.locator, ring.panel == index, ring.strength > 0 {
                    u.locator = SIMD4(ring.u, ring.v, ring.radius, ring.strength)
                    u.locatorColor = SIMD4(Float(g.r), Float(g.g), Float(g.b), 1)
                }
                enc.setFragmentTexture(pointerHere ? options.pointerTexture : blank, index: 1)
                enc.setVertexBuffer(mesh.buffer, offset: 0, index: 0)
                if let texture { enc.setFragmentTexture(texture, index: 0) }
                let cut = depth && texture != nil && index < layers.count ? layers[index] : nil
                let windows = cut.map { min($0.windows.count, $0.levels.count, WindowDepth.maxLayers) } ?? 0
                guard let cut, windows > 0 else {
                    enc.setVertexBytes(&u, length: MemoryLayout<PanelUniforms>.stride, index: 1)
                    enc.setFragmentBytes(&u, length: MemoryLayout<PanelUniforms>.stride, index: 1)
                    enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: mesh.count)
                    continue
                }
                // Each window's edges on the screen (left, top, right, bottom). An edge at the screen's own edge is put
                // well past it, so the screen's edge stays the panel's (its rounded corners, drawn as ever) and is not
                // cut a second time.
                var edges = [SIMD4<Float>](repeating: .zero, count: WindowDepth.maxLayers)
                for k in 0..<windows {
                    let l = cut.windows[k]
                    edges[k] = SIMD4(l.x0 <= 0 ? -1 : Float(l.x0), l.y0 <= 0 ? -1 : Float(l.y0), l.x1 >= 1 ? 2 : Float(l.x1), l.y1 >= 1 ? 2 : Float(l.y1))
                }
                enc.setRenderPipelineState(layerPipeline)
                enc.setFragmentBytes(edges, length: edges.count * MemoryLayout<SIMD4<Float>>.stride, index: 2)
                // One level: [first] to [last] of the windows, or the desktop, drawn [level] levels back, and no
                // further out in this eye's picture than [within] of the screen can reach.
                func drawLevel(_ level: Double, first: Int, last: Int, within: SIMD4<Float>?) {
                    let further = WindowDepth.scale(level: level, amount: options.windowDepth, distance: placement.distance)
                    var scissor = eye
                    if let within {
                        guard let r = Self.reach(of: within, on: placement, further: further, vp: vp, eye: eye) else { return }
                        scissor = r
                    }
                    // How far this level can be seen under the edge of a window at the screen's own distance: an eye is
                    // half the eye distance from the middle, and sees the level moved by that much less its nearer
                    // share of it. Half as much again for a curved or turned screen, and two pixels for the soft edge.
                    let reach = 1.5 * options.ipd / 2 * (1 - 1 / further) / max(placement.sizeMetres.x, 1e-6) + 2.0 / Double(size.x)
                    u.layer = SIMD4(Float(further), Float(first), Float(last), Float(reach))
                    enc.setScissorRect(scissor)
                    enc.setVertexBytes(&u, length: MemoryLayout<PanelUniforms>.stride, index: 1)
                    enc.setFragmentBytes(&u, length: MemoryLayout<PanelUniforms>.stride, index: 1)
                    enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: mesh.count)
                }
                // The desktop first, then the windows from the back to the front, so each is drawn over what is behind
                // it. Windows next to each other in that order and at one level (a window and the menu bar, a sheet
                // and its window) are one pass: they are one flat picture, and nothing shows where they meet.
                drawLevel(cut.desktop, first: WindowDepth.maxLayers, last: WindowDepth.maxLayers, within: nil)
                var last = windows - 1
                while last >= 0 {
                    var first = last
                    while first > 0, cut.levels[first - 1] == cut.levels[last] { first -= 1 }
                    var within = SIMD4<Float>(2, 2, -1, -1)
                    for k in first...last {
                        within = SIMD4(min(within.x, edges[k].x), min(within.y, edges[k].y), max(within.z, edges[k].z), max(within.w, edges[k].w))
                    }
                    drawLevel(cut.levels[last], first: first, last: last, within: within)
                    last = first - 1
                }
                enc.setScissorRect(eye)
                enc.setRenderPipelineState(panelPipeline)
            }
            if options.edgeFade != .off {
                // The widths are for a 1920 wide eye.
                let k = Float(vw) / 1920
                let l = Float(leftOuter ? fade.outer : fade.inner) * k
                let r = Float(rightOuter ? fade.outer : fade.inner) * k
                let v = Float(fade.vertical) * k
                enc.setRenderPipelineState(fadePipeline)
                var f = FadeUniforms(size: SIMD2(Float(vw), Float(h)), edges: SIMD4(l, r, v, v))
                enc.setFragmentBytes(&f, length: MemoryLayout<FadeUniforms>.stride, index: 0)
                enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            }
        }
        enc.endEncoding()
        finish(cb)
        cb.commit()
    }

    /// The part of one eye's picture that [within] of a screen (left, top, right, bottom, 0 to 1) can be drawn in when
    /// it is [further] times as far from the head: around its corners and points along its edges as that eye sees
    /// them, and eight pixels over. Kept inside [eye], that eye's half of the picture. Nil when none of it is in the
    /// picture; the whole of [eye] when a part of it is behind the head, where no place in the picture can be worked out.
    private static func reach(of within: SIMD4<Float>, on placement: PanelPlacement, further: Double, vp: simd_float4x4,
                              eye: MTLScissorRect) -> MTLScissorRect? {
        let x0 = Double(max(within.x, 0)), y0 = Double(max(within.y, 0)), x1 = Double(min(within.z, 1)), y1 = Double(min(within.w, 1))
        guard x1 > x0, y1 > y0 else { return nil }
        var low = SIMD2<Double>(.infinity, .infinity), high = SIMD2<Double>(-.infinity, -.infinity)
        let steps = 8
        for j in 0...steps {
            for i in 0...steps {
                let u = x0 + (x1 - x0) * Double(i) / Double(steps), v = y0 + (y1 - y0) * Double(j) / Double(steps)
                let p = PanelCurve.point(placement, x: u - 0.5, y: 0.5 - v) * further
                let clip = vp * SIMD4<Float>(Float(p.x), Float(p.y), Float(p.z), 1)
                guard clip.w > 0.01 else { return eye }
                let at = SIMD2(Double(eye.x) + (Double(clip.x / clip.w) + 1) / 2 * Double(eye.width), (1 - Double(clip.y / clip.w)) / 2 * Double(eye.height))
                low = simd_min(low, at)
                high = simd_max(high, at)
            }
        }
        let left = max(Int(low.x.rounded(.down)) - 8, eye.x), right = min(Int(high.x.rounded(.up)) + 8, eye.x + eye.width)
        let top = max(Int(low.y.rounded(.down)) - 8, eye.y), bottom = min(Int(high.y.rounded(.up)) + 8, eye.y + eye.height)
        guard right > left, bottom > top else { return nil }
        return MTLScissorRect(x: left, y: top, width: right - left, height: bottom - top)
    }

    static let shaderSource = """
    #include <metal_stdlib>
    using namespace metal;

    struct PanelVertexIn { packed_float3 position; packed_float2 uv; };
    struct PanelUniforms { float4x4 mvp; float4 tint; float4 glow; float2 size; float hasTexture; float brightness;
                           float4 pointer; float hasPointer; float4 locator; float4 locatorColor; float4 layer;
                           float4 nightShift; };
    struct PanelOut { float4 position [[position]]; float2 uv; };

    // The mesh is already in head-centred space; the picture's top left is uv (0, 0).
    vertex PanelOut panelVertex(uint vid [[vertex_id]], const device PanelVertexIn *vertices [[buffer(0)]],
                                constant PanelUniforms &u [[buffer(1)]]) {
        PanelOut o;
        o.position = u.mvp * float4(float3(vertices[vid].position), 1.0);
        o.uv = float2(vertices[vid].uv);
        return o;
    }

    // Distance in the panel's pixels from the inside of a rounded rectangle's edge: negative inside.
    static float roundedBox(float2 p, float2 halfSize, float radius) {
        float2 q = abs(p) - halfSize + radius;
        return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius;
    }

    // The screen's picture for one glasses pixel. Drawn larger than its pixels, one bilinear sample, as before. Drawn
    // smaller (a 1920 pixel screen across fewer glasses pixels: smaller screens, Steady mode under 100 %, HiDPI), one
    // sample skipped most of its pixels and text broke up; now n x n samples spread over the glasses pixel's footprint,
    // n about the screen pixels it spans, 2 to 4 (ScreenSampling.taps). dx and dy are the uv change across one pixel.
    static float3 screenColour(texture2d<float> tex, sampler s, float2 uv, float2 dx, float2 dy) {
        float2 texels = float2(tex.get_width(), tex.get_height());
        float foot = max(length(dx * texels), length(dy * texels));
        if (!(foot > 1.0)) return tex.sample(s, uv, level(0)).rgb;
        int n = int(clamp(ceil(foot), 2.0, 4.0));
        float3 sum = float3(0.0);
        for (int j = 0; j < n; j++) {
            for (int i = 0; i < n; i++) {
                float2 o = ((float(i) + 0.5) / float(n) - 0.5) * dx + ((float(j) + 0.5) / float(n) - 0.5) * dy;
                sum += tex.sample(s, uv + o, level(0)).rgb;
            }
        }
        return sum / float(n * n);
    }

    // The panel at the point [uv] of the screen, showing the picture's point [at] (the same point, but for Depth between
    // windows, which also dims it to [light] of itself and, where the picture is carried on under a window's edge,
    // leaves the Quick pointer out).
    static float4 panelPixel(PanelUniforms u, texture2d<float> tex, texture2d<float> pointerTex, sampler s,
                             float2 uv, float2 at, float light, bool carried) {
        float2 p = (uv - 0.5) * u.size;
        float d = roundedBox(p, u.size * 0.5, 22.0);
        // Smooth over about a pixel and a half of the panel, whatever its size on the display.
        float edge = max(fwidth(d), 0.75);
        float alpha = 1.0 - smoothstep(-edge, edge, d);
        float2 duvx = dfdx(uv), duvy = dfdy(uv);
        float3 colour = u.hasTexture < 0.5 ? u.tint.rgb : screenColour(tex, s, at, duvx, duvy) * u.brightness * light;
        // Quick pointer: its picture (alpha premultiplied) over the screen's.
        if (u.hasPointer > 0.5 && !carried) {
            float2 pp = (uv - u.pointer.xy) / max(u.pointer.zw, float2(1e-6));
            if (all(pp >= 0.0) && all(pp <= 1.0)) {
                float4 c = pointerTex.sample(s, pp);
                colour = colour * (1.0 - c.a) + c.rgb * u.brightness;
            }
        }
        // The pointer's ring for a moment after it arrives (PointerLocator): a bright ring with a dark edge either side,
        // so it shows on light and dark pictures alike.
        if (u.locator.w > 0.0) {
            float off = abs(length(p - (u.locator.xy - 0.5) * u.size) - u.locator.z);
            float px = max(fwidth(off), 0.75);
            float ring = 1.0 - smoothstep(3.0 - px, 3.0 + px, off);
            float shade = 1.0 - smoothstep(6.0 - px, 6.0 + px, off);
            colour = mix(colour, float3(0.0), shade * 0.6 * u.locator.w);
            colour = mix(colour, mix(u.locatorColor.rgb, float3(1.0), 0.35), ring * u.locator.w);
        }
        // The focused screen: a thin rim of light at the edge, and a soft fall of it inward.
        float inside = max(-d, 0.0);
        float rim = (1.0 - smoothstep(2.0, 5.0, inside)) * 0.9 + exp(-inside / 26.0) * 0.28;
        colour = mix(colour, u.glow.rgb, saturate(rim * u.glow.a));
        // Night Shift in the glasses: the same warm white point macOS gives the Mac's screen, on everything here.
        colour *= u.nightShift.rgb;
        return float4(colour, alpha);
    }

    fragment float4 panelFragment(PanelOut in [[stage_in]], constant PanelUniforms &u [[buffer(1)]],
                                  texture2d<float> tex [[texture(0)]], texture2d<float> pointerTex [[texture(1)]],
                                  sampler s [[sampler(0)]]) {
        return panelPixel(u, tex, pointerTex, s, in.uv, in.uv, 1.0, false);
    }

    // Depth between windows. The same mesh, as many times further from the head (the origin) as the pass's level says:
    // from the middle of the head it covers what it covered, and each eye, a little to one side, sees it shifted.
    vertex PanelOut layerVertex(uint vid [[vertex_id]], const device PanelVertexIn *vertices [[buffer(0)]],
                                constant PanelUniforms &u [[buffer(1)]]) {
        PanelOut o;
        o.position = u.mvp * float4(float3(vertices[vid].position) * u.layer.x, 1.0);
        o.uv = float2(vertices[vid].uv);
        return o;
    }

    // The front-most window that has the point [at] of the screen: 12 for none (the desktop shows there). [windows]
    // are the screen's windows, front first: each one's edges on the screen as left, top, right, bottom, 0 to 1 (all 0
    // past the last).
    static float windowAt(constant float4 *windows, float2 at) {
        float top = 12.0;
        for (int k = 11; k >= 0; k--) {
            float4 r = windows[k];
            if (at.x >= r.x && at.x < r.z && at.y >= r.y && at.y < r.w) top = float(k);
        }
        return top;
    }

    fragment float4 layerFragment(PanelOut in [[stage_in]], constant PanelUniforms &u [[buffer(1)]],
                                  constant float4 *windows [[buffer(2)]],
                                  texture2d<float> tex [[texture(0)]], texture2d<float> pointerTex [[texture(1)]],
                                  sampler s [[sampler(0)]]) {
        float first = u.layer.y, last = u.layer.z;
        bool desktop = first > 11.5;
        // The front-most window at this point of the screen, and how much of this pixel the pass's own windows cover:
        // each window all of it inside, none outside, and half at its edge, added up, so two windows that meet cover
        // the pixels along their meeting whole.
        float2 perPixel = max(fwidth(in.uv), float2(0.000001));
        // How near the edge of a window in front this level's picture may be read: half of what one of the glasses'
        // pixels takes in, and a little over half a pixel of the picture. Read any nearer, some of that window's
        // picture comes with it, and a dark window behind a light one had a light line down its edge (seen in a
        // picture of a Mac's desktop drawn this way, 7 Dec 2026).
        float2 clear = 0.5 * perPixel + 0.6 / float2(tex.get_width(), tex.get_height());
        float top = 12.0;
        float cover = desktop ? 1.0 : 0.0;
        float2 at = in.uv;
        for (int k = 11; k >= 0; k--) {
            float4 r = windows[k];
            float2 low = in.uv - r.xy, high = r.zw - in.uv;
            if (low.x >= 0.0 && high.x > 0.0 && low.y >= 0.0 && high.y > 0.0) top = float(k);
            float2 inside = min(low, high) / perPixel;
            if (float(k) >= first && float(k) <= last) cover += saturate(min(inside.x, inside.y) + 0.5);
            if (float(k) < first) {
                // A window in front, right beside this point: the picture is read from a little further off it.
                bool level = low.y > 0.0 && high.y > 0.0, upright = low.x > 0.0 && high.x > 0.0;
                if (level && low.x < 0.0 && low.x > -clear.x) at.x = r.x - clear.x;
                if (level && high.x <= 0.0 && high.x > -clear.x) at.x = r.z + clear.x;
                if (upright && low.y < 0.0 && low.y > -clear.y) at.y = r.y - clear.y;
                if (upright && high.y <= 0.0 && high.y > -clear.y) at.y = r.w + clear.y;
            }
        }
        cover = saturate(cover);
        float shade = 1.0;
        bool carried = false;
        if (top < first) {
            // This point of the picture belongs to a window in front, so what this level has here was never captured.
            // An eye can still see a little way under that window's edge. Where this level shows just outside that
            // edge, its picture there is carried on under the edge as in a mirror (the picture as far outside the edge
            // as this point is inside it: carrying on the edge's own pixels drew a streak from every letter there),
            // darker the further under, and fading out before as far under as an eye could ever see; anywhere else
            // nothing is drawn.
            float4 r = windows[int(min(top, 11.0))];
            at = in.uv;
            float2 low = at - r.xy, high = r.zw - at;
            float2 under = min(low, high) / (u.layer.w * float2(1.0, u.size.x / u.size.y));
            float2 px = max(1.5 / u.size, clear);
            float2 outside = at;
            if (under.x <= under.y) {
                outside.x = low.x < high.x ? r.x - px.x : r.z + px.x;
                at.x = low.x < high.x ? r.x - low.x - px.x : r.z + high.x + px.x;
            } else {
                outside.y = low.y < high.y ? r.y - px.y : r.w + px.y;
                at.y = low.y < high.y ? r.y - low.y - px.y : r.w + high.y + px.y;
            }
            float there = windowAt(windows, outside);
            bool own = desktop ? there > 11.5 : (there >= first && there <= last);
            float deep = min(under.x, under.y);
            shade = mix(1.0, 0.5, saturate(deep));
            cover *= own ? saturate((1.0 - deep) * 4.0) : 0.0;
            carried = true;
        }
        float4 colour = panelPixel(u, tex, pointerTex, s, in.uv, at, shade, carried);
        return float4(colour.rgb, colour.a * cover);
    }

    struct FadeUniforms { float2 size; float2 pad; float4 edges; };
    struct FadeOut { float4 position [[position]]; float2 uv; };

    vertex FadeOut fadeVertex(uint vid [[vertex_id]]) {
        float2 corners[4] = { float2(-1, -1), float2(1, -1), float2(-1, 1), float2(1, 1) };
        FadeOut o;
        o.position = float4(corners[vid], 0.0, 1.0);
        o.uv = float2((corners[vid].x + 1) * 0.5, (1 - corners[vid].y) * 0.5);
        return o;
    }

    // Black, more opaque toward each edge of the eye's picture (Pocket XR's edge fade).
    fragment float4 fadeFragment(FadeOut in [[stage_in]], constant FadeUniforms &f [[buffer(0)]]) {
        float2 p = in.uv * f.size;
        float a = 0.0;
        a = max(a, 1.0 - saturate(p.x / max(f.edges.x, 0.001)));
        a = max(a, 1.0 - saturate((f.size.x - p.x) / max(f.edges.y, 0.001)));
        a = max(a, 1.0 - saturate(p.y / max(f.edges.z, 0.001)));
        a = max(a, 1.0 - saturate((f.size.y - p.y) / max(f.edges.w, 0.001)));
        return float4(0.0, 0.0, 0.0, a);
    }
    """
}
