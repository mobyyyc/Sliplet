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
                Text("Across 58 merchants").foregroundStyle(.secondary)
            }
            .padding(.horizontal, 24)
            .padding(.top, 12)
            Spacer(minLength: 0)
            GeometryReader { geo in
                PaperSurface(cursor: cursor, reduced: reduceMotion)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 1).onChanged { value in
                        // Anchor to the touch-down month, regardless of where the finger lands.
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
                    scrub(value.location.x / geo.size.width * 12 - 0.5)
                }.onEnded { _ in cursor = CGFloat(month) })
            }
            .frame(height: 72)
            .padding(.horizontal, 14)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Month")
            .accessibilityValue("\(ArchiveFixture.months[month]), \(ArchiveFixture.counts[month]) receipts")
            .accessibilityAdjustableAction { direction in
                month = min(11, max(0, month + (direction == .increment ? 1 : -1)))
                cursor = CGFloat(month)
            }
        }
        .background { ArchiveSkylight().ignoresSafeArea() }
        .preferredColorScheme(.light)
        .task {
            guard !reduceMotion, ProcessInfo.processInfo.arguments.contains("--archive-sweep") else { return }
            try? await Task.sleep(for: .seconds(3))
            let start = CACurrentMediaTime()
            while !Task.isCancelled {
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

// Static relief behind the moving Metal surface. It has no frame or gesture state.
private struct ArchiveSkylight: View {
    var body: some View {
        Canvas(opaque: true) { context, size in
            let w = size.width
            let h = size.height
            let bounds = Path(CGRect(origin: .zero, size: size))
            let chalk = Color(red: 0.965, green: 0.959, blue: 0.945)
            let stone = Color(red: 0.818, green: 0.813, blue: 0.80)
            context.fill(bounds, with: .linearGradient(
                Gradient(colors: [chalk, stone, chalk]), startPoint: .zero, endPoint: CGPoint(x: 0, y: h)
            ))

            // Stepped planes recede to the right along the archive's axis.
            for i in 0..<4 {
                let x = w * (0.59 + CGFloat(i) * 0.132)
                let y = h * 0.383 - (x - w * 0.59) * 0.26
                let corner = CGPoint(x: x, y: y)
                let foot = CGPoint(x: x - w * 0.045, y: y - w * 0.015)
                var shade = Path()
                shade.move(to: corner)
                shade.addLine(to: foot)
                shade.addLine(to: CGPoint(x: foot.x - w * 0.47, y: foot.y + w * 0.25))
                shade.addLine(to: CGPoint(x: x - w * 0.38, y: y + w * 0.28))
                shade.closeSubpath()
                context.fill(shade, with: .linearGradient(
                    Gradient(colors: [.black.opacity(0.095), .clear]),
                    startPoint: corner, endPoint: CGPoint(x: x - w * 0.28, y: y + w * 0.20)
                ))
                var facet = Path()
                facet.move(to: corner)
                facet.addLine(to: CGPoint(x: x, y: 0))
                facet.addLine(to: CGPoint(x: w, y: 0))
                facet.addLine(to: CGPoint(x: w, y: y - (w - x) * 0.26))
                facet.closeSubpath()
                context.fill(facet, with: .linearGradient(
                    Gradient(colors: [.white.opacity(0.69), .clear]),
                    startPoint: corner, endPoint: CGPoint(x: x + w * 0.16, y: y)
                ))
                var reveal = Path()
                reveal.move(to: corner)
                reveal.addLine(to: CGPoint(x: x, y: 0))
                reveal.addLine(to: CGPoint(x: x - w * 0.045, y: 0))
                reveal.addLine(to: foot)
                reveal.closeSubpath()
                context.fill(reveal, with: .linearGradient(
                    Gradient(colors: [.black.opacity(0.086), .clear]),
                    startPoint: corner, endPoint: CGPoint(x: x, y: h * 0.12)
                ))
            }

            // A diffuse diagonal opening lights the crest. Keep the controls on plain paper.
            let center = CGPoint(x: w * 0.5, y: h * 0.46)
            context.fill(bounds, with: .linearGradient(
                Gradient(stops: [.init(color: .clear, location: 0.05),
                                 .init(color: .white.opacity(0.16), location: 0.29),
                                 .init(color: .white.opacity(0.60), location: 0.33),
                                 .init(color: .white.opacity(0.76), location: 0.53),
                                 .init(color: .white.opacity(0.32), location: 0.77),
                                 .init(color: .clear, location: 0.91)]),
                startPoint: CGPoint(x: center.x - w * 0.44, y: center.y - w * 0.22),
                endPoint: CGPoint(x: center.x + w * 0.44, y: center.y + w * 0.22)
            ))
            context.fill(bounds, with: .radialGradient(
                Gradient(colors: [.white.opacity(0.74), .clear]), center: center,
                startRadius: 0, endRadius: w * 0.41
            ))
            context.fill(bounds, with: .linearGradient(
                Gradient(stops: [.init(color: chalk, location: 0.10), .init(color: .clear, location: 0.36),
                                 .init(color: .clear, location: 0.59), .init(color: chalk, location: 0.87)]),
                startPoint: .zero, endPoint: CGPoint(x: 0, y: h)
            ))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct PaperSurface: UIViewRepresentable {
    let cursor: CGFloat
    let reduced: Bool

    func makeUIView(context: Context) -> ArchiveView { ArchiveView() }
    func updateUIView(_ view: ArchiveView, context: Context) {
        view.move(to: Float(cursor), reduced: reduced)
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
        format.scale = 1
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
        let texture = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: 640, height: 480, mipmapped: false)
        guard let image = atlas.cgImage, let atlasTexture = device.makeTexture(descriptor: texture),
              let context = CGContext(data: nil, width: 640, height: 480, bitsPerComponent: 8,
                                      bytesPerRow: 640, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue),
              let pixels = context.data else { throw CocoaError(.featureUnsupported) }
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 640, height: 480))
        context.draw(image, in: CGRect(x: 0, y: 0, width: 640, height: 480))
        atlasTexture.replace(region: MTLRegionMake2D(0, 0, 640, 480), mipmapLevel: 0, withBytes: pixels, bytesPerRow: 640)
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

    func move(to value: Float, reduced: Bool) {
        if reduced { position = value.rounded() }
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
        position += (target - position) * (1 - exp(-45 * dt))
        if abs(position - target) < 0.001 {
            position = target
            isPaused = true
            lastFrame = nil
        }
        var uniforms = SIMD4<Float>(position, Float(count), Float(ArchiveFixture.monthPitch), Float(layersPerMonth))
        encoder.setDepthStencilState(depth)
        encoder.setRenderPipelineState(pipeline)
        encoder.setVertexBuffer(sheets, offset: 0, index: 0)
        encoder.setVertexBytes(&uniforms, length: MemoryLayout.size(ofValue: uniforms), index: 1)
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
    struct Paper {
        float4 position [[position]];
        float2 uv;
        float4 info;
        float3 light;
        float beam;
    };

    float elevation(float4 s, float cursor) {
        float d = s.y-cursor;
        float lift = 59*exp(-.88*d*d) + (s.z >= 0 ? 17*exp(-.65*d*d) : 0);
        return lift + (s.z >= 0 ? 13 : 1.3*sin(s.x*1.71));
    }

    vertex Paper paperVertex(uint v [[vertex_id]], uint id [[instance_id]],
                             constant float4 *sheets [[buffer(0)]], constant float4 &u [[buffer(1)]]) {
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
        float beam = (p.x-196.5)+.5*(p.y-107.);
        return {float4(p/float2(196.5,214)*float2(1,-1)+float2(-1,1),float(id)/(u.y+1),1), uv, info, light, beam};
    }

    fragment float4 paperColor(Paper f [[stage_in]], texture2d<float> ink [[texture(0)]],
                               texture2d<float> grain [[texture(1)]]) {
        float2 q = f.uv;
        if (f.info.x == -2) {
            float x = q.x*393;
            float y = q.y*428;
            float dist = max(max(y-413+.26*x, y-324-.318*x+.578*f.info.y),
                             max(317-.26*x-y, max(f.info.y-x,x-f.info.z-154.)));
            // Broad skylight shadow plus a tighter contact band under resting paper.
            float contact = smoothstep(15.,95.,abs(x-273.));
            float shade = .16*(1.-smoothstep(-42.,36.,dist))
                        + .15*contact*(1.-smoothstep(-11.,11.,dist));
            return float4(.40,.27,.14,1)*(shade*(1.-smoothstep(382.,428.,y)));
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
            constexpr sampler samp(coord::normalized, filter::linear, address::clamp_to_edge);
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
        float pool = 1.-smoothstep(26.,165.,abs(f.beam));
        paper *= mix(float3(.866,.871,.884),float3(1.03,1.023,1.005),pool);
        paper = mix(paper,float3(.935,.925,.903),.53*f.light.z);
        return float4(paper,1);
    }
    """
}
#endif
