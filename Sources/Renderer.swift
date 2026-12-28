import AppKit
import Metal
import QuartzCore

/// Draws the octopus with two Metal draw calls per frame: solid parts, then see-through effects.
final class Renderer {
    /// Same memory layout as `U` in the shader.
    struct Look {
        var tint = V4(1, 1, 1, 1)
        var view = V4(0, 0, 1, 0)   // centre x, centre y, 1 / half the visible width, time
        var effect = V4.zero        // x: strength of the colour waves
    }

    private static let shader = """
        #include <metal_stdlib>
        using namespace metal;
        struct V { float4 position; float4 normal; float4 color; };
        struct U { float4 tint; float4 view; float4 effect; };
        struct Out { float4 position [[position]]; float3 normal; float3 world; float4 color; float skin; };

        vertex Out vertexMain(uint id [[vertex_id]], const device V* vertices [[buffer(0)]], constant U& u [[buffer(1)]]) {
            V v = vertices[id];
            Out o;
            o.position = float4((v.position.xy - u.view.xy) * u.view.z, 0.5 - v.position.z / 600, 1);
            o.normal = v.normal.xyz;
            o.world = v.position.xyz;
            o.color = v.color;
            o.skin = v.position.w;
            return o;
        }

        fragment float4 fragmentMain(Out in [[stage_in]], constant U& u [[buffer(1)]]) {
            float3 rgb = in.color.rgb;
            if (in.skin > 0.5) {
                float3 n = normalize(in.normal);
                rgb *= u.tint.rgb;
                // Colour waves, like an octopus showing off.
                float wave = in.world.y * 0.022 + sin(in.world.x * 0.07 + u.view.w * 2) * 0.12 - u.view.w * 0.55;
                float3 rainbow = 0.7 + 0.3 * cos(6.2832 * (wave + float3(0, 0.33, 0.67)));
                rgb = mix(rgb, rainbow, u.effect.x * 0.75);
                // Paler underside, soft light from the upper left, thin bright edge.
                rgb *= mix(0.95, 1.16, saturate(0.35 - n.y * 0.65));
                float light = smoothstep(0.1, 0.95, dot(n, normalize(float3(-0.45, 0.6, 0.65))) * 0.5 + 0.5);
                rgb *= mix(float3(0.62, 0.5, 0.68), float3(1.06), light);
                rgb += pow(saturate(dot(n, normalize(float3(-0.3, 0.42, 0.85)))), 40) * 0.22;
                rgb += pow(1 - saturate(n.z), 3) * float3(0.2, 0.14, 0.19);
            }
            return float4(saturate(rgb) * in.color.a, in.color.a);
        }
        """

    let device: MTLDevice
    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private let solidDepth: MTLDepthStencilState, clearDepth: MTLDepthStencilState
    private var multisample: MTLTexture?, depth: MTLTexture?
    private var buffers = [(MTLBuffer?, MTLBuffer?)](repeating: (nil, nil), count: 3)
    private var turn = 0
    private let free = DispatchSemaphore(value: 3)

    init() throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
            throw CocoaError(.featureUnsupported)
        }
        self.device = device
        self.queue = queue
        let library = try device.makeLibrary(source: Self.shader, options: nil)
        let description = MTLRenderPipelineDescriptor()
        description.vertexFunction = library.makeFunction(name: "vertexMain")
        description.fragmentFunction = library.makeFunction(name: "fragmentMain")
        description.rasterSampleCount = 4
        description.depthAttachmentPixelFormat = .depth32Float
        let color = description.colorAttachments[0]!
        color.pixelFormat = .bgra8Unorm
        color.isBlendingEnabled = true
        color.destinationRGBBlendFactor = .oneMinusSourceAlpha
        color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        pipeline = try device.makeRenderPipelineState(descriptor: description)
        func depthState(write: Bool) -> MTLDepthStencilState {
            let description = MTLDepthStencilDescriptor()
            description.depthCompareFunction = .less
            description.isDepthWriteEnabled = write
            return device.makeDepthStencilState(descriptor: description)!
        }
        solidDepth = depthState(write: true)
        clearDepth = depthState(write: false)
    }

    func draw(_ solid: Mesh, _ clear: Mesh, _ look: Look, to layer: CAMetalLayer) {
        guard let drawable = layer.nextDrawable() else { return }
        encode(solid, clear, look, into: drawable.texture)?.present(drawable)
        finish()
    }

    /// Renders one square picture off screen, for the icon and the clip overview.
    func image(_ solid: Mesh, _ clear: Mesh, _ look: Look, pixels: Int) -> CGImage? {
        let description = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: pixels, height: pixels, mipmapped: false)
        description.usage = .renderTarget
        description.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: description),
              let commands = encode(solid, clear, look, into: texture) else { return nil }
        finish()
        commands.waitUntilCompleted()
        var bytes = [UInt8](repeating: 0, count: pixels * pixels * 4)
        texture.getBytes(&bytes, bytesPerRow: pixels * 4, from: MTLRegionMake2D(0, 0, pixels, pixels), mipmapLevel: 0)
        let info = CGBitmapInfo.byteOrder32Little.union(CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue))
        return CGDataProvider(data: Data(bytes) as CFData).flatMap {
            CGImage(width: pixels, height: pixels, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: pixels * 4,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: info, provider: $0, decode: nil,
                    shouldInterpolate: false, intent: .defaultIntent)
        }
    }

    private var pending: MTLCommandBuffer?

    private func finish() {
        guard let commands = pending else { return }
        pending = nil
        commands.addCompletedHandler { [free] _ in free.signal() }
        commands.commit()
    }

    private func encode(_ solid: Mesh, _ clear: Mesh, _ look: Look, into target: MTLTexture) -> MTLCommandBuffer? {
        guard let commands = queue.makeCommandBuffer() else { return nil }
        if multisample?.width != target.width { makeTextures(target.width, target.height) }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = multisample
        pass.colorAttachments[0].resolveTexture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .multisampleResolve
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.depthAttachment.texture = depth
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.storeAction = .dontCare
        pass.depthAttachment.clearDepth = 1

        // Three sets of buffers take turns, so the CPU never overwrites what the GPU still reads.
        free.wait()
        turn = (turn + 1) % 3
        let vertexSize = MemoryLayout<Vertex>.stride, solidBytes = solid.vertices.count * vertexSize
        let solidIndexBytes = solid.indices.count * 4
        guard let vertices = room(buffers[turn].0, solidBytes + clear.vertices.count * vertexSize),
              let indices = room(buffers[turn].1, solidIndexBytes + clear.indices.count * 4),
              let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { free.signal(); return nil }
        buffers[turn] = (vertices, indices)
        solid.vertices.withUnsafeBytes { vertices.contents().copyMemory(from: $0.baseAddress!, byteCount: $0.count) }
        solid.indices.withUnsafeBytes { indices.contents().copyMemory(from: $0.baseAddress!, byteCount: $0.count) }
        var look = look
        encoder.setRenderPipelineState(pipeline)
        encoder.setVertexBytes(&look, length: MemoryLayout<Look>.stride, index: 1)
        encoder.setFragmentBytes(&look, length: MemoryLayout<Look>.stride, index: 1)
        encoder.setVertexBuffer(vertices, offset: 0, index: 0)
        encoder.setDepthStencilState(solidDepth)
        encoder.drawIndexedPrimitives(type: .triangle, indexCount: solid.indices.count, indexType: .uint32, indexBuffer: indices, indexBufferOffset: 0)
        if !clear.indices.isEmpty {
            clear.vertices.withUnsafeBytes { (vertices.contents() + solidBytes).copyMemory(from: $0.baseAddress!, byteCount: $0.count) }
            clear.indices.withUnsafeBytes { (indices.contents() + solidIndexBytes).copyMemory(from: $0.baseAddress!, byteCount: $0.count) }
            encoder.setVertexBufferOffset(solidBytes, index: 0)
            encoder.setDepthStencilState(clearDepth)
            encoder.drawIndexedPrimitives(type: .triangle, indexCount: clear.indices.count, indexType: .uint32, indexBuffer: indices, indexBufferOffset: solidIndexBytes)
        }
        encoder.endEncoding()
        pending = commands
        return commands
    }

    private func room(_ buffer: MTLBuffer?, _ bytes: Int) -> MTLBuffer? {
        if let buffer, buffer.length >= bytes { return buffer }
        return device.makeBuffer(length: bytes * 3 / 2, options: .storageModeShared)
    }

    private func makeTextures(_ width: Int, _ height: Int) {
        func make(_ format: MTLPixelFormat) -> MTLTexture? {
            let description = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: width, height: height, mipmapped: false)
            description.textureType = .type2DMultisample
            description.sampleCount = 4
            description.usage = .renderTarget
            description.storageMode = device.supportsFamily(.apple1) ? .memoryless : .private
            return device.makeTexture(descriptor: description)
        }
        multisample = make(.bgra8Unorm)
        depth = make(.depth32Float)
    }
}

/// A transparent view the renderer draws into.
final class MetalView: NSView {
    let metal = CAMetalLayer()

    init(device: MTLDevice) {
        super.init(frame: .zero)
        metal.device = device
        metal.pixelFormat = .bgra8Unorm
        metal.isOpaque = false
        metal.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        layer = metal
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func fit(scale: CGFloat) {
        let size = CGSize(width: bounds.width * scale, height: bounds.height * scale)
        guard metal.drawableSize != size else { return }
        metal.contentsScale = scale
        metal.drawableSize = size
    }
}
