#if DEBUG
import MetalKit
import SwiftUI

private enum ArchiveFixture {
    static let monthPitch: CGFloat = 46
    static let counts = [16, 20, 26, 15, 29, 21, 32, 14, 20, 41, 31, 19]
    static let months = Calendar.current.monthSymbols
}

struct PaperArchiveStudy: View {
    @State private var dragOrigin: CGFloat?
    @State private var month = 5
    @State private var revealed = false
    @State private var interacted = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Label("Year in Receipts", systemImage: "books.vertical.fill").font(.headline)
                Spacer()
                Button(action: close) { Image(systemName: "xmark").frame(width: 32, height: 32) }
                    .buttonStyle(.glass).buttonBorderShape(.circle).accessibilityLabel("Close")
            }
            .padding(.horizontal, 24)
            VStack(alignment: .leading, spacing: 1) {
                Text("\(ArchiveFixture.counts.reduce(0, +))")
                    .font(.system(size: 100, weight: .bold)).tracking(-6)
                Text("Receipts in 2026").font(.title3.bold())
                Text("Across 58 merchants").foregroundStyle(.black.opacity(0.63))
            }
            .padding(.horizontal, 24)
            .padding(.top, 12)
            .offset(y: revealed || reduceMotion ? 0 : 12)
            .opacity(revealed || reduceMotion ? 1 : 0)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.48), value: revealed)
            Spacer(minLength: 0)
            GeometryReader { geo in
                PaperSurface(cursor: cursor, reduced: reduceMotion, interacted: interacted)
                    .background { ArchiveWindow().padding(.vertical, -geo.size.width * 0.62) }
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 1).onChanged { value in
                        // Anchor to the touch-down month, regardless of where the finger lands.
                        interacted = true
                        let origin = dragOrigin ?? cursor
                        dragOrigin = origin
                        let pitch = geo.size.width / 393 * ArchiveFixture.monthPitch
                        scrub(origin - value.translation.width / pitch)
                    }.onEnded { _ in
                        dragOrigin = nil
                        cursor = CGFloat(month)
                    })
            }
                .aspectRatio(393 / 428, contentMode: .fit)
                .zIndex(-1)
                .accessibilityHidden(true)
            Spacer(minLength: 0)
            HStack {
                Text(ArchiveFixture.months[month]).font(.title3.bold())
                Spacer()
                Text("\(ArchiveFixture.counts[month]) receipts").font(.system(.subheadline, design: .monospaced))
            }
            .padding(.horizontal, 24)
            GeometryReader { geo in
                HStack(alignment: .bottom, spacing: 0) {
                    ForEach(0..<12) { i in
                        VStack(spacing: 8) {
                            Rectangle().fill(i == month ? Color.orange : .black.opacity(0.3))
                                .frame(width: i == month ? 10 : 5, height: CGFloat(ArchiveFixture.counts[i]) * 0.7)
                            Text(String(format: "%02d", i + 1)).font(.system(size: 11, design: .monospaced))
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .frame(height: 62, alignment: .bottom)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                    interacted = true
                    scrub(value.location.x / geo.size.width * 12 - 0.5)
                }.onEnded { _ in cursor = CGFloat(month) })
            }
            .frame(height: 72)
            .padding(.horizontal, 14)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Month")
            .accessibilityValue("\(ArchiveFixture.months[month]), \(ArchiveFixture.counts[month]) receipts")
            .accessibilityAdjustableAction { direction in
                interacted = true
                month = min(11, max(0, month + (direction == .increment ? 1 : -1)))
                cursor = CGFloat(month)
            }
        }
        .background { ArchiveWindow.plaster.ignoresSafeArea() }
        .preferredColorScheme(.light)
        .task(id: interacted) {
            if !reduceMotion && !interacted { try? await Task.sleep(for: .milliseconds(620)) }
            if !Task.isCancelled { revealed = true }
        }
        .task {
            guard !reduceMotion, ProcessInfo.processInfo.arguments.contains("--archive-sweep") else { return }
            try? await Task.sleep(for: .seconds(3))
            let start = CACurrentMediaTime()
            while !Task.isCancelled && !interacted {
                let t = min(1, (CACurrentMediaTime() - start) / 6)
                scrub(5 + 5.5 * sin(2 * .pi * t) + 0.5 * pow(sin(2 * .pi * t), 2))
                if t == 1 { break }
                try? await Task.sleep(for: .milliseconds(8))
            }
        }
    }
    @State private var cursor: CGFloat = 5

    private func scrub(_ value: CGFloat) {
        cursor = min(11, max(0, value))
        month = Int(cursor.rounded())
    }
}

// Anchor the window to the raised tab, including when the header changes height.
private struct ArchiveWindow: View {
    static let slope: CGFloat = 0.82
    static let plaster = Color(red: 0.959, green: 0.953, blue: 0.94)

    var body: some View {
        Canvas(opaque: true) { context, size in
            let plane = Path(CGRect(origin: .zero, size: size))
            let unit = size.width / 393
            let tab = CGPoint(x: size.width / 2, y: size.height / 2 - 107 * unit)
            let shade = Color(red: 0.837, green: 0.835, blue: 0.829)
            let sun = Color(red: 1, green: 0.993, blue: 0.965)
            // The gradient crosses the light path at right angles. The window
            // projects down and right, matching the Metal surface and cast shadow.
            let dx = 125 * unit
            let dy = dx * Self.slope
            context.fill(plane, with: .linearGradient(
                Gradient(stops: [
                    .init(color: shade, location: 0),
                    .init(color: shade, location: 0.15),
                    .init(color: sun, location: 0.36),
                    .init(color: sun, location: 0.64),
                    .init(color: shade, location: 0.76),
                    .init(color: shade, location: 0.81),
                    .init(color: Color(white: 0.889), location: 0.86),
                    .init(color: shade, location: 0.94)
                ]),
                startPoint: CGPoint(x: tab.x - dx, y: tab.y + dy),
                endPoint: CGPoint(x: tab.x + dx, y: tab.y - dy)
            ))
            // Falloff into the floor and the neutral margins behind the controls.
            context.fill(plane, with: .linearGradient(
                Gradient(stops: [
                    .init(color: Self.plaster, location: 0.06),
                    .init(color: Self.plaster.opacity(0.25), location: 0.25),
                    .init(color: .clear, location: 0.38),
                    .init(color: Self.plaster.opacity(0.38), location: 0.57),
                    .init(color: Self.plaster, location: 0.81)
                ]), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)
            ))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct PaperSurface: UIViewRepresentable {
    let cursor: CGFloat
    let reduced: Bool
    let interacted: Bool

    func makeUIView(context: Context) -> ArchiveView { ArchiveView() }
    func updateUIView(_ view: ArchiveView, context: Context) {
        view.move(to: Float(cursor), reduced: reduced, interacted: interacted)
    }
}

private final class ArchiveView: MTKView {
    private var pipeline: MTLRenderPipelineState?
    private var queue: MTLCommandQueue?
    private var sheets: MTLBuffer?
    private var ink: MTLTexture?
    private var grain: MTLTexture?
    // Equal month spacing keeps drag speed independent of the number of receipts.
    private let layersPerMonth = 6
    private var count = 0
    private var target: Float = 5
    private var position: Float = 5
    private var entrance: Float = 0
    private var speed: Float = 1
    private var fastFinish = false
    private var lastFrame: CFTimeInterval?
    private var depth: MTLDepthStencilState?

    init() {
        super.init(frame: .zero, device: MTLCreateSystemDefaultDevice())
        isOpaque = false
        clearColor = MTLClearColorMake(0, 0, 0, 0)
        preferredFramesPerSecond = 120
        do { try prepare() } catch { showError(error) }
    }

    required init(coder: NSCoder) { fatalError() }

    private func showError(_ error: Error) {
        isPaused = true
        let label = UILabel(frame: bounds)
        label.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        label.numberOfLines = 0
        label.text = error.localizedDescription
        addSubview(label)
        print(error)
    }

    private func prepare() throws {
        guard let device, let commands = device.makeCommandQueue() else { throw CocoaError(.featureUnsupported) }
        queue = commands
        let library = try device.makeLibrary(source: Self.source, options: nil)
        let descriptor = MTLRenderPipelineDescriptor()
        depthStencilPixelFormat = .depth32Float
        descriptor.depthAttachmentPixelFormat = depthStencilPixelFormat
        let test = MTLDepthStencilDescriptor()
        test.depthCompareFunction = .less
        test.isDepthWriteEnabled = true
        depth = device.makeDepthStencilState(descriptor: test)
        descriptor.vertexFunction = library.makeFunction(name: "paperVertex")
        descriptor.fragmentFunction = library.makeFunction(name: "paperColor")
        let color = descriptor.colorAttachments[0]!
        color.pixelFormat = colorPixelFormat
        color.isBlendingEnabled = true
        color.sourceRGBBlendFactor = .one
        color.destinationRGBBlendFactor = .oneMinusSourceAlpha
        color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        pipeline = try device.makeRenderPipelineState(descriptor: descriptor)

        // Draw nearest first so depth testing can reject hidden paper fragments. The first sheet in each month is its divider.
        var data = [SIMD4<Float>]()
        let n = layersPerMonth
        for m in ArchiveFixture.counts.indices {
            for i in 0..<n {
                let phase = Float(i) / Float(n)
                data.append([Float(data.count), Float(m) + phase, i == 0 ? Float(m) : -1, Float(n)])
            }
        }
        count = data.count
        sheets = device.makeBuffer(bytes: data, length: count * MemoryLayout<SIMD4<Float>>.stride)
        guard sheets != nil else { throw CocoaError(.featureUnsupported) }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let atlas = UIGraphicsImageRenderer(size: CGSize(width: 640, height: 480), format: format).image { _ in
            for i in 0..<12 {
                let title = String(ArchiveFixture.months[i].prefix(3)).uppercased() + String(format: "   /   %02d", i + 1)
                // Rasterize the registration bars once so they filter with the label during motion.
                UIColor.black.setFill()
                var x = 464
                for width in [3, 6, 2, 4, 8, 3, 2, 5, 2, 7, 3, 5, 2, 4, 6, 3, 2, 5, 4] {
                    UIRectFill(CGRect(x: x, y: i * 40 + 6, width: width, height: 26))
                    x += width + 3
                }
                (title as NSString).draw(at: CGPoint(x: 24, y: i * 40), withAttributes: [
                    .font: UIFont.monospacedSystemFont(ofSize: 28, weight: .bold), .foregroundColor: UIColor.black
                ])
            }
        }
        guard let image = atlas.cgImage else { throw CocoaError(.featureUnsupported) }
        let width = image.width
        let height = image.height
        let texture = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .r8Unorm, width: width, height: height, mipmapped: true
        )
        guard let atlasTexture = device.makeTexture(descriptor: texture),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue),
              let pixels = context.data, let upload = commands.makeCommandBuffer(),
              let blit = upload.makeBlitCommandEncoder() else { throw CocoaError(.featureUnsupported) }
        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(rect)
        context.draw(image, in: rect)
        atlasTexture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0,
                             withBytes: pixels, bytesPerRow: width)
        blit.generateMipmaps(for: atlasTexture)
        blit.endEncoding()
        upload.commit()
        ink = atlasTexture

        // One small, repeatable fiber tile. It travels with the paper, never with the clock.
        let tile = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .r8Unorm, width: 128, height: 128, mipmapped: false
        )
        guard let grainTexture = device.makeTexture(descriptor: tile) else { throw CocoaError(.featureUnsupported) }
        var seed: UInt32 = 34
        let fibers: [UInt8] = (0..<(128 * 128)).map { _ in
            seed = seed &* 1664525 &+ 1013904223
            return UInt8(seed >> 24)
        }
        fibers.withUnsafeBytes { bytes in
            grainTexture.replace(region: MTLRegionMake2D(0, 0, 128, 128), mipmapLevel: 0,
                            withBytes: bytes.baseAddress!, bytesPerRow: 128)
        }
        grain = grainTexture
    }

    func move(to value: Float, reduced: Bool, interacted: Bool) {
        fastFinish = interacted
        if reduced {
            entrance = 1
            position = value.rounded()
        }
        target = reduced ? position : value
        isPaused = pipeline == nil
    }

    override func draw(_ rect: CGRect) {
        guard let pipeline, let sheets, let ink, let grain, let buffer = queue?.makeCommandBuffer(),
              let pass = currentRenderPassDescriptor, let drawable = currentDrawable,
              let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        let now = CACurrentMediaTime()
        let dt = Float(min(0.05, now - (lastFrame ?? (now - 1.0 / 120))))
        lastFrame = now
        // A touch can steer the stack immediately. Accelerate the same shot to
        // its resting pose without cancelling it or snapping the projection.
        if entrance < 1 {
            if fastFinish { speed += (6 - speed) * (1 - exp(-18 * dt)) }
            entrance = min(1, entrance + dt * speed / 1.65)
        }
        position += (target - position) * (1 - exp(-45 * dt))
        if entrance == 1 && abs(position - target) < 0.001 {
            position = target
            isPaused = true
            lastFrame = nil
        }
        var uniforms = SIMD4<Float>(position, Float(count), Float(ArchiveFixture.monthPitch), Float(layersPerMonth))
        encoder.setDepthStencilState(depth)
        encoder.setRenderPipelineState(pipeline)
        encoder.setVertexBuffer(sheets, offset: 0, index: 0)
        encoder.setVertexBytes(&uniforms, length: MemoryLayout.size(ofValue: uniforms), index: 1)
        // Smoothly decelerate in log magnification space.
        let remaining = 1 - entrance
        let close = remaining * remaining * remaining * (1 + 3 * entrance)
        var camera = SIMD2<Float>(close, pow(4.4, close))
        encoder.setVertexBytes(&camera, length: MemoryLayout.size(ofValue: camera), index: 2)
        encoder.setFragmentTexture(ink, index: 0)
        encoder.setFragmentTexture(grain, index: 1)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: count + 1)
        encoder.endEncoding()
        buffer.present(drawable)
        buffer.commit()
    }
    private static let source = """
    #include <metal_stdlib>
    using namespace metal;
    constant float2 windowRay = float2(\(ArchiveWindow.slope), 1.);

    struct Paper {
        float4 position [[position]];
        float2 uv;
        float4 info;
        float3 light;
        float beam;
        float2 framing;
    };

    float elevation(float4 s, float cursor) {
        float d = s.y-cursor;
        float lift = 59*exp(-.88*d*d) + (s.z >= 0 ? 17*exp(-.65*d*d) : 0);
        return lift + (s.z >= 0 ? 13 : 1.3*sin(s.x*1.71));
    }

    vertex Paper paperVertex(uint v [[vertex_id]], uint id [[instance_id]],
                             constant float4 *sheets [[buffer(0)]], constant float4 &u [[buffer(1)]],
                             constant float2 &camera [[buffer(2)]]) {
        float2 uv = float2(v & 1, v >> 1);
        float2 p = uv * float2(393,428);
        // Every sheet uses the same translation, including the end months.
        float first = (393.-154.)*.5 - u.x*u.z;
        float4 info = float4(-2,first,first+(u.y-1)*u.z/u.w,0);
        float3 light = 0;
        if (id < uint(u.y)) {
            float4 s = sheets[id];
            float x = first + s.x*u.z/u.w;
            float d = s.y-u.x;
            float hot = s.z >= 0 ? 1.-smoothstep(.34,.62,abs(d)) : 0;
            float rise = elevation(s,u.x);
            p = float2(x, 197-.26*x-rise) + float2(154*uv.x, 49*uv.x+126*uv.y);
            // Project the previous edge onto this sheet once per vertex, not per pixel.
            float exposed = id == 0 ? 150. : rise-elevation(sheets[id-1],u.x)+.578*u.z/u.w;
            light = float3(exposed, rise/89., smoothstep(1.2,5.,abs(d)));
            info = float4(s.z,hot,126,s.x);
        }
        // Signed distance from the skylight, interpolated across each rigid sheet.
        float beam = (p.x-196.5)-windowRay.x*(p.y-107.);
        // Follow the printed divider from an oblique close-up. Near layers
        // travel faster than far ones. At rest this is the original projection.
        float close = camera.x;
        float2 pivot = float2(157.,100.);
        float2 vPaper = p-pivot;
        float depth = id < uint(u.y) ? (float(id)/u.w-u.x) : 0.;
        float perspective = 1. + close * clamp(depth*.068,-.35,.45);
        float angle = -.20*close;
        float2 axis = float2(cos(angle),sin(angle));
        float2 rotated = vPaper.x*axis + vPaper.y*float2(-axis.y,axis.x);
        p = pivot + float2(72.,-3.)*close + rotated*camera.y/perspective;
        return {float4(p/float2(196.5,214)*float2(1,-1)+float2(-1,1),float(id)/(u.y+1),1), uv, info, light, beam, float2(p.y,close)};
    }

    float footprint(float2 p, float2 ends) {
        float along = p.y+.26*p.x;
        float front = p.y-324.-.318*p.x+.578*ends.x;
        return max(max(along-413.,317.-along),max(front,max(ends.x-p.x,p.x-ends.y-154.)));
    }

    fragment float4 paperColor(Paper f [[stage_in]], texture2d<float> ink [[texture(0)]],
                               texture2d<float> grain [[texture(1)]]) {
        float2 q = f.uv;
        if (f.info.x == -2) {
            float x = q.x*393;
            float y = q.y*428;
            // Sample the same footprint at the base and along the direction of light.
            float contact = smoothstep(15.,95.,abs(x-273.));
            float offset = mix(26.,15.,contact);
            float dist = footprint(float2(x,y), f.info.yz);
            float cast = footprint(float2(x,y)-windowRay*offset, f.info.yz);
            float shade = .17*(1.-smoothstep(-offset,offset,cast))
                        + .16*contact*(1.-smoothstep(-10.,10.,dist));
            shade *= (1.-smoothstep(.0,.19,f.framing.y))*(1.-smoothstep(385.,427.,f.framing.x));
            return float4(.32,.26,.20,1)*(shade*(1.-smoothstep(381.,428.,y)));
        }
        float y = q.y*f.info.z;
        float edge = (1.-q.x)*154.;
        float seam = smoothstep(f.light.x-6.,f.light.x+11.,y)*smoothstep(3.,13.,edge);
        // Paper visible below the preceding sheet receives warm reflected floor light.
        float bounce = smoothstep(f.light.x+114.,f.light.x+135.,y);
        seam *= 1.-bounce;
        float depth = smoothstep(0.,110.,y);
        float3 paper = mix(float3(1.,.989,.959), float3(.784,.708,.622),depth);
        paper -= float3(.135,.144,.143)*seam;
        paper += float3(.038,.032,.025)*f.light.y;
        paper += (.054+.079*bounce)*smoothstep(86.,126.,y);
        paper += .032*(1.-smoothstep(0.,1.7,y));
        paper -= .019*smoothstep(0.,7.,edge);
        paper -= .040*smoothstep(8.,38.,y)*(1.-smoothstep(0.,7.,edge));
        paper += .024*(1.-smoothstep(0.,.95,edge));
        // Light passes through the raised divider and warms the surrounding paper.
        float hot = f.info.y*(1.-smoothstep(18.,39.,y));
        paper = mix(paper,float3(1.,.791,.488)+float3(0.,.10,.20)*q.x,hot);
        paper = mix(paper,float3(.935,.392,.105),hot*(1.-smoothstep(2.,3.,y)));
        constexpr sampler fiberSampler(coord::normalized, filter::linear, address::repeat);
        float fiber = grain.sample(fiberSampler,q*float2(2.1,2.6)+f.info.w*.13).r;
        paper += (fiber-.5)*.028;
        if (f.info.x >= 0 && y < 18) {
            constexpr sampler samp(coord::normalized, filter::linear, mip_filter::linear, address::clamp_to_edge);
            float a = 1.-ink.sample(samp,float2(q.x,(f.info.x+clamp((y-3.)/11.,0.,.99))/12.)).r;
            paper *= 1.-mix(q.x>.65 ? .23 : .62,.91,f.info.y)*a;
        }
        if (f.info.w == 0 && y > 38) {
            float row = floor((y-38.)/9.);
            float width = .24+.43*fract(sin(row*18.7)*12.);
            float stripe = abs(fract((y-38.)/9.)-.16);
            if (q.x>.07 && (q.x<width || (q.x>.79 && q.x<.94)))
                paper *= .72+.28*smoothstep(.11,.21,stripe);
        }
        // A light veil at the limits of the stack keeps distant cut edges quiet.
        float pool = smoothstep(-146.,-59.,f.beam)*(1.-smoothstep(59.,109.,f.beam));
        paper *= mix(float3(.842,.853,.878),float3(1.03,1.023,1.005),pool);
        paper = mix(paper,float3(.935,.925,.903),.42*f.light.z);
        // Dissolve only the overscan into the plaster while the camera is close.
        float fadeStart = mix(406.,304.,smoothstep(0.,.08,f.framing.y));
        float coverage = 1.-smoothstep(fadeStart,427.,f.framing.x);
        return float4(paper,1)*coverage;
    }
    """
}
#endif
