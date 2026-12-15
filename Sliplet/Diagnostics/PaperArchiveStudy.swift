#if DEBUG
import MetalKit
import SwiftUI

private enum ArchiveFixture {
    static let counts = [16, 20, 26, 15, 29, 21, 32, 14, 20, 41, 31, 19]
    static let months = Calendar.current.monthSymbols
}

struct PaperArchiveStudy: View {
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
                    .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                        scrub(value.location.x / geo.size.width * 11)
                    }.onEnded { _ in cursor = CGFloat(month) })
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
        .background(Color(red: 0.965, green: 0.955, blue: 0.932).ignoresSafeArea())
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
        for (m, n) in ArchiveFixture.counts.enumerated() {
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
    }

    func move(to value: Float, reduced: Bool) {
        if reduced { position = value.rounded() }
        target = reduced ? position : value
        isPaused = pipeline == nil
    }

    override func draw(_ rect: CGRect) {
        guard let pipeline, let sheets, let ink, let buffer = queue?.makeCommandBuffer(),
              let pass = currentRenderPassDescriptor, let drawable = currentDrawable,
              let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        let now = CACurrentMediaTime()
        let dt = Float(min(0.05, now - (lastFrame ?? now)))
        lastFrame = now
        position += (target - position) * (1 - exp(-45 * dt))
        if abs(position - target) < 0.001 {
            position = target
            isPaused = true
            lastFrame = nil
        }
        // Fractional sheet index keeps the spacing lens attached to the moving crest.
        let m = Int(position)
        let counts = ArchiveFixture.counts
        let center = Float(counts.prefix(m).reduce(0, +)) + (position - Float(m)) * Float(counts[m])
        var uniforms = SIMD4<Float>(position, Float(count), center, Float(count - counts[11]))
        encoder.setDepthStencilState(depth)
        encoder.setRenderPipelineState(pipeline)
        encoder.setVertexBuffer(sheets, offset: 0, index: 0)
        encoder.setVertexBytes(&uniforms, length: MemoryLayout.size(ofValue: uniforms), index: 1)
        encoder.setFragmentTexture(ink, index: 0)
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
        float contrast;
    };

    vertex Paper paperVertex(uint v [[vertex_id]], uint id [[instance_id]],
                             constant float4 *sheets [[buffer(0)]], constant float4 &u [[buffer(1)]]) {
        float2 uv = float2(v & 1, v >> 1);
        // Open the gaps near the selected sheet while keeping distant months compressed.
        float pan = 48 - 333*smoothstep(-1., 12., u.z*11./u.w);
        float2 p = uv * float2(393,428);
        float contrast = 0;
        float4 info = float4(-2,pan-74*tanh(u.z/19.),pan+1.65*(u.y-1)+74*tanh((u.y-1-u.z)/19.),0);
        if (id < uint(u.y)) {
            float4 s = sheets[id];
            float delta = s.x-u.z;
            contrast = .14+.86*smoothstep(0.,.68,exp(-.0015*delta*delta));
            float x = pan + 1.65*s.x + 74*tanh(delta/19.);
            float d = s.y-u.x;
            float peak = exp(-.004*delta*delta);
            float hot = s.z >= 0 ? exp(-4*d*d) : 0;
            float lift = 79*peak + (s.z >= 0 ? 19+21*hot : 3*sin(s.x*1.71));
            // Let the bottom edges follow part of the lift instead of stretching to a flat base.
            float height = 105+.78*lift+2.2*sin(s.x*2.37);
            p = float2(x, 216-.24*x-lift)
              + float2(170*uv.x, 55*uv.x+height*uv.y);
            info = float4(s.z,hot,height,s.x);
        }
        return {float4(p/float2(196.5,214)*float2(1,-1)+float2(-1,1),float(id)/(u.y+1),1), uv, info, contrast};
    }

    fragment float4 paperColor(Paper f [[stage_in]], texture2d<float> ink [[texture(0)]]) {
        float2 q = f.uv;
        if (f.info.x == -2) {
            float x = q.x*393;
            float y = q.y*428;
            float dist = max(max(y-417+.24*x, y-329-.324*x+.564*f.info.y),
                             max(312-.24*x-y, max(f.info.y-5-x,x-f.info.z-167)));
            return float4(.21,.125,.05,1)*(.34*(1-smoothstep(-15.,34.,dist)));
        }
        float y = q.y*f.info.z;
        float hot = f.info.y;
        float3 paper = mix(float3(1,.987,.94),float3(.64,.54,.43),smoothstep(0.,115.,y));
        paper *= 1.-.12*smoothstep(0.,7.,y);
        paper += .026*sin(f.info.w*11.);
        paper += .095*exp(-y*1.9);
        paper = mix(paper,float3(1,.36,.095)*(1.-.46*smoothstep(0.,55.,y)),hot);
        // A narrow lit cut edge and a recessed contact shadow separate adjacent sheets.
        float edge = (1.-q.x)*170.;
        paper *= 1.-f.contrast*.23*smoothstep(.4,1.6,edge)*exp(-edge*.30);
        paper = mix(paper, mix(float3(1,.98,.90),float3(1,.54,.25),hot),
                    .75*f.contrast*(1.-smoothstep(.10,1.45,edge)));
        if (f.info.x >= 0 && y < 18) {
            constexpr sampler samp(coord::normalized, filter::linear, address::clamp_to_edge);
            float a = 1.-ink.sample(samp,float2(q.x,(f.info.x+clamp((y-3.)/11.,0.,.99))/12.)).r;
            if (q.x>.72 && q.x<.94 && y>5 && y<13)
                a = step(.45,fract(sin(floor(q.x*360.))*38.));
            paper *= 1.-.8*a;
        }
        if (f.info.w == 0 && y > 25) {
            float row = floor((y-25.)/9.);
            float width = .24+.43*fract(sin(row*18.7)*12.);
            if (fract((y-25.)/9.)<.32 && q.x>.07 && (q.x<width || (q.x>.79 && q.x<.94))) paper *= .72;
        }
        return float4(paper,1);
    }
    """
}
#endif
