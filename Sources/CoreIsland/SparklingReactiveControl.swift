import AppKit
import MetalKit
import MetalPerformanceShaders
import SwiftUI

/// Faithful macOS adaptation of Uladzislau Volchyk's three-part reactive
/// control: progressive angular-gradient glow, contact ripple, and a
/// 32-particle compute cloud. Motion Lab owns this experiment until it is
/// deliberately promoted to a production notch state.
struct SparklingReactiveControl: NSViewRepresentable {
    enum Presentation: UInt32 {
        case reactiveControl = 0
        case centeredCognition = 1
    }

    let intensity: Double
    let replayID: Int
    var presentation: Presentation = .reactiveControl

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> ReactiveMetalView {
        let view = ReactiveMetalView(frame: .zero)
        guard let device = MTLCreateSystemDefaultDevice() else { return view }

        view.device = device
        view.colorPixelFormat = .bgra8Unorm
        view.clearColor = MTLClearColorMake(0, 0, 0, 0)
        view.framebufferOnly = false
        view.preferredFramesPerSecond = 60
        view.enableSetNeedsDisplay = false
        view.isPaused = false

        context.coordinator.install(on: view)
        context.coordinator.update(intensity: intensity, replayID: replayID)
        return view
    }

    func updateNSView(_ view: ReactiveMetalView, context: Context) {
        context.coordinator.update(intensity: intensity, replayID: replayID)
    }

    enum PointerPhase {
        case began
        case dragged
        case ended
    }

    final class ReactiveMetalView: MTKView {
        var onPointer: ((CGPoint, PointerPhase) -> Void)?

        override var acceptsFirstResponder: Bool { true }

        override func mouseDown(with event: NSEvent) {
            onPointer?(localPoint(for: event), .began)
        }

        override func mouseDragged(with event: NSEvent) {
            onPointer?(localPoint(for: event), .dragged)
        }

        override func mouseUp(with event: NSEvent) {
            onPointer?(localPoint(for: event), .ended)
        }

        private func localPoint(for event: NSEvent) -> CGPoint {
            let point = convert(event.locationInWindow, from: nil)
            return CGPoint(
                x: min(max(point.x, 0), bounds.width),
                y: min(max(point.y, 0), bounds.height)
            )
        }
    }

    final class Coordinator: NSObject, MTKViewDelegate {
        private static let particleCount = 32
        private static let activationDuration: Float = 0.4
        private static let rippleAnimationDuration: Float = 2.0
        private static let rippleEnabledDuration: Float = 1.0

        private var queue: MTLCommandQueue?
        private var basePipeline: MTLRenderPipelineState?
        private var ripplePipeline: MTLRenderPipelineState?
        private var clearParticlesPipeline: MTLComputePipelineState?
        private var drawParticlesPipeline: MTLComputePipelineState?
        private var particleBuffer: MTLBuffer?
        private var particleTexture: MTLTexture?
        private var baseTexture: MTLTexture?
        private var nearBloomTexture: MTLTexture?
        private var wideBloomTexture: MTLTexture?
        private var nearBloomFilter: MPSImageGaussianBlur?
        private var wideBloomFilter: MPSImageGaussianBlur?

        private var lastFrameAt = CACurrentMediaTime()
        private var automaticMotionStartedAt = CACurrentMediaTime()
        private var rippleStartedAt = CACurrentMediaTime()
        private var pointer = SIMD2<Float>(0.5, 0.5)
        private var rippleOrigin = SIMD2<Float>(0.5, 0.5)
        private var progress: Float = 0
        private var progressTarget: Float = 1
        private var intensity: Float = 1
        private var replayID = 0

        @MainActor
        func install(on view: MTKView) {
            guard let device = view.device else { return }
            queue = device.makeCommandQueue()
            nearBloomFilter = MPSImageGaussianBlur(device: device, sigma: 6.0)
            wideBloomFilter = MPSImageGaussianBlur(device: device, sigma: 16.0)

            do {
                let library = try device.makeLibrary(source: Self.shaderSource, options: nil)

                let baseDescriptor = MTLRenderPipelineDescriptor()
                baseDescriptor.vertexFunction = library.makeFunction(name: "reactiveFullscreenVertex")
                baseDescriptor.fragmentFunction = library.makeFunction(name: "reactiveBaseFragment")
                baseDescriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
                basePipeline = try device.makeRenderPipelineState(descriptor: baseDescriptor)

                let rippleDescriptor = MTLRenderPipelineDescriptor()
                rippleDescriptor.vertexFunction = library.makeFunction(name: "reactiveFullscreenVertex")
                rippleDescriptor.fragmentFunction = library.makeFunction(name: "reactiveRippleComposite")
                rippleDescriptor.colorAttachments[0].pixelFormat = view.colorPixelFormat
                ripplePipeline = try device.makeRenderPipelineState(descriptor: rippleDescriptor)

                clearParticlesPipeline = try device.makeComputePipelineState(
                    function: library.makeFunction(name: "cleanScreen")!
                )
                drawParticlesPipeline = try device.makeComputePipelineState(
                    function: library.makeFunction(name: "drawParticles")!
                )

                allocateParticles(device: device)
                view.delegate = self
            } catch {
                NSLog("Core Motion Lab reactive-control pipeline failed: %@", String(describing: error))
            }
        }

        @MainActor
        func update(intensity: Double, replayID: Int) {
            self.intensity = Float(max(0.45, min(1.55, intensity)))
            guard replayID != self.replayID else { return }
            self.replayID = replayID
            pointer = SIMD2<Float>(0.5, 0.5)
            rippleOrigin = pointer
            progress = 0
            progressTarget = 1
            automaticMotionStartedAt = CACurrentMediaTime()
            rippleStartedAt = CACurrentMediaTime()
            lastFrameAt = CACurrentMediaTime()
            if let device = queue?.device { allocateParticles(device: device) }
        }

        @MainActor
        func pointer(_ point: CGPoint, phase: PointerPhase, in view: NSView) {
            guard view.bounds.width > 0, view.bounds.height > 0 else { return }
            pointer = SIMD2<Float>(
                Float(point.x / view.bounds.width),
                Float(1 - point.y / view.bounds.height)
            )

            switch phase {
            case .began:
                progressTarget = 1
                rippleStartedAt = CACurrentMediaTime()
            case .dragged:
                progressTarget = 1
            case .ended:
                // Motion Lab continuously presents the active tutorial effect.
                // Pointer input can redirect it, but releasing never turns it off.
                progressTarget = 1
            }
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
            guard let device = view.device, size.width > 0, size.height > 0 else { return }
            makeWorkingTextures(device: device, width: Int(size.width), height: Int(size.height))
        }

        func draw(in view: MTKView) {
            guard
                let queue,
                let commandBuffer = queue.makeCommandBuffer(),
                let drawable = view.currentDrawable,
                let drawablePass = view.currentRenderPassDescriptor
            else { return }

            let width = drawable.texture.width
            let height = drawable.texture.height
            if baseTexture?.width != width || baseTexture?.height != height {
                makeWorkingTextures(device: queue.device, width: width, height: height)
            }
            guard
                let baseTexture,
                let particleTexture,
                let nearBloomTexture,
                let wideBloomTexture
            else { return }

            let now = CACurrentMediaTime()

            // The tutorial's glow responds to a moving interaction origin. In
            // Motion Lab the interaction is autonomous: a smooth cosine sweep
            // continuously carries the glow and particle field across the
            // entire notch instead of requiring click-and-hold input.
            let sweepDuration = 5.2
            let sweepPhase = Float(
                ((now - automaticMotionStartedAt).truncatingRemainder(dividingBy: sweepDuration))
                    / sweepDuration
            )
            let sweep = 0.5 - 0.5 * cos(sweepPhase * 2.0 * .pi)
            pointer = SIMD2<Float>(0.10 + sweep * 0.80, 0.56)

            if now - rippleStartedAt >= Double(Self.rippleAnimationDuration) {
                rippleStartedAt = now
                rippleOrigin = pointer
            }
            let delta = Float(min(1.0 / 24.0, max(1.0 / 240.0, now - lastFrameAt)))
            lastFrameAt = now
            let step = delta / Self.activationDuration
            if progress < progressTarget {
                progress = min(progressTarget, progress + step)
            } else if progress > progressTarget {
                progress = max(progressTarget, progress - step)
            }

            let rippleElapsed = Float(now - rippleStartedAt)
            let rippleTimeline = max(0, min(1, rippleElapsed / Self.rippleAnimationDuration))
            var uniforms = Uniforms(
                resolution: SIMD2<Float>(Float(width), Float(height)),
                glowOrigin: pointer * SIMD2<Float>(Float(width), Float(height)),
                rippleOrigin: rippleOrigin * SIMD2<Float>(Float(width), Float(height)),
                progress: progress,
                amplitude: 2,
                rippleTime: rippleTimeline,
                rippleDuration: Self.rippleEnabledDuration,
                frequency: 4,
                decay: 10,
                speed: 800,
                intensity: intensity,
                time: Float(now - automaticMotionStartedAt)
            )

            encodeBase(commandBuffer: commandBuffer, texture: baseTexture, uniforms: &uniforms)
            nearBloomFilter?.encode(
                commandBuffer: commandBuffer,
                sourceTexture: baseTexture,
                destinationTexture: nearBloomTexture
            )
            wideBloomFilter?.encode(
                commandBuffer: commandBuffer,
                sourceTexture: baseTexture,
                destinationTexture: wideBloomTexture
            )
            encodeParticleCloud(
                commandBuffer: commandBuffer,
                texture: particleTexture,
                progress: progress
            )
            encodeComposite(
                commandBuffer: commandBuffer,
                pass: drawablePass,
                baseTexture: baseTexture,
                particleTexture: particleTexture,
                nearBloomTexture: nearBloomTexture,
                wideBloomTexture: wideBloomTexture,
                uniforms: &uniforms
            )

            commandBuffer.present(drawable)
            commandBuffer.commit()
        }

        private func makeWorkingTextures(device: MTLDevice, width: Int, height: Int) {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .bgra8Unorm,
                width: width,
                height: height,
                mipmapped: false
            )
            descriptor.usage = [.renderTarget, .shaderRead, .shaderWrite]
            descriptor.storageMode = .private
            baseTexture = device.makeTexture(descriptor: descriptor)
            particleTexture = device.makeTexture(descriptor: descriptor)
            nearBloomTexture = device.makeTexture(descriptor: descriptor)
            wideBloomTexture = device.makeTexture(descriptor: descriptor)
        }

        private func allocateParticles(device: MTLDevice) {
            let colors = (0..<3).map { _ in
                SIMD4<Float>(
                    Float.random(in: 0..<0.3),
                    Float.random(in: 0.3..<0.7),
                    Float.random(in: 0.7..<1),
                    1
                )
            }
            var particles = (0..<Self.particleCount).map { index in
                Particle(
                    color: colors[index % colors.count],
                    radius: Float.random(in: 4..<30),
                    lifespan: 0,
                    position: .zero,
                    velocity: SIMD2<Float>(5, 5)
                )
            }
            particleBuffer = device.makeBuffer(
                bytes: &particles,
                length: MemoryLayout<Particle>.stride * particles.count
            )
        }

        private func encodeBase(
            commandBuffer: MTLCommandBuffer,
            texture: MTLTexture,
            uniforms: inout Uniforms
        ) {
            guard let basePipeline else { return }
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = texture
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].storeAction = .store
            pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
            guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return }
            encoder.setRenderPipelineState(basePipeline)
            encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            encoder.endEncoding()
        }

        private func encodeParticleCloud(
            commandBuffer: MTLCommandBuffer,
            texture: MTLTexture,
            progress: Float
        ) {
            guard
                let clearParticlesPipeline,
                let drawParticlesPipeline,
                let particleBuffer,
                let encoder = commandBuffer.makeComputeCommandEncoder()
            else { return }

            encoder.setTexture(texture, index: 0)
            encoder.setComputePipelineState(clearParticlesPipeline)
            let clearWidth = clearParticlesPipeline.threadExecutionWidth
            let clearHeight = clearParticlesPipeline.maxTotalThreadsPerThreadgroup / clearWidth
            encoder.dispatchThreads(
                MTLSize(width: texture.width, height: texture.height, depth: 1),
                threadsPerThreadgroup: MTLSize(width: clearWidth, height: clearHeight, depth: 1)
            )

            var cloud = ParticleCloudInfo(center: pointer, progress: progress)
            encoder.setComputePipelineState(drawParticlesPipeline)
            encoder.setBuffer(particleBuffer, offset: 0, index: 0)
            encoder.setBytes(&cloud, length: MemoryLayout<ParticleCloudInfo>.stride, index: 1)
            encoder.dispatchThreads(
                MTLSize(width: Self.particleCount, height: 1, depth: 1),
                threadsPerThreadgroup: MTLSize(
                    width: min(drawParticlesPipeline.threadExecutionWidth, Self.particleCount),
                    height: 1,
                    depth: 1
                )
            )
            encoder.endEncoding()
        }

        private func encodeComposite(
            commandBuffer: MTLCommandBuffer,
            pass: MTLRenderPassDescriptor,
            baseTexture: MTLTexture,
            particleTexture: MTLTexture,
            nearBloomTexture: MTLTexture,
            wideBloomTexture: MTLTexture,
            uniforms: inout Uniforms
        ) {
            guard let ripplePipeline, let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return }
            encoder.setRenderPipelineState(ripplePipeline)
            encoder.setFragmentTexture(baseTexture, index: 0)
            encoder.setFragmentTexture(particleTexture, index: 1)
            encoder.setFragmentTexture(nearBloomTexture, index: 2)
            encoder.setFragmentTexture(wideBloomTexture, index: 3)
            encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            encoder.endEncoding()
        }

        private struct Particle {
            var color: SIMD4<Float>
            var radius: Float
            var lifespan: Float
            var position: SIMD2<Float>
            var velocity: SIMD2<Float>
        }

        private struct ParticleCloudInfo {
            var center: SIMD2<Float>
            var progress: Float
        }

        private struct Uniforms {
            var resolution: SIMD2<Float>
            var glowOrigin: SIMD2<Float>
            var rippleOrigin: SIMD2<Float>
            var progress: Float
            var amplitude: Float
            var rippleTime: Float
            var rippleDuration: Float
            var frequency: Float
            var decay: Float
            var speed: Float
            var intensity: Float
            var time: Float
        }

        private static let shaderSource = #"""
        #include <metal_stdlib>
        using namespace metal;

        struct Uniforms {
            float2 resolution;
            float2 glowOrigin;
            float2 rippleOrigin;
            float progress;
            float amplitude;
            float rippleTime;
            float rippleDuration;
            float frequency;
            float decay;
            float speed;
            float intensity;
            float time;
        };

        struct Particle {
            float4 color;
            float radius;
            float lifespan;
            float2 position;
            float2 velocity;
        };

        struct ParticleCloudInfo {
            float2 center;
            float progress;
        };

        struct Varying {
            float4 position [[position]];
            float2 uv;
        };

        vertex Varying reactiveFullscreenVertex(uint id [[vertex_id]]) {
            float2 positions[3] = {
                float2(-1.0, -1.0),
                float2( 3.0, -1.0),
                float2(-1.0,  3.0)
            };
            Varying out;
            out.position = float4(positions[id], 0.0, 1.0);
            out.uv = float2(positions[id].x * 0.5 + 0.5, 1.0 - (positions[id].y * 0.5 + 0.5));
            return out;
        }

        float unevenRoundedBoxDistance(float2 position, float2 size) {
            // Match Core's physical notch silhouette exactly: the surface is
            // flush and square along the display edge, with curvature only on
            // the two lower corners. This is the variable-corner rounded-box
            // SDF rather than a four-corner capsule approximation.
            float2 p = position - size * 0.5;
            // Keep the Metal boundary coincident with the SwiftUI notch.
            // The 0.75 px inset preserves antialiasing without creating a
            // visibly smaller nested shape. Radius scales to 42 px at the
            // 150 px Motion Lab notch and remains proportional in cards.
            float2 halfSize = size * 0.5 - 0.75;
            float bottomRadius = min(size.y * 0.28, halfSize.y);
            float4 radii = float4(bottomRadius, 0.0, bottomRadius, 0.0);
            radii.xy = (p.x > 0.0) ? radii.xy : radii.zw;
            radii.x = (p.y > 0.0) ? radii.x : radii.y;
            float2 q = abs(p) - halfSize + radii.x;
            return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - radii.x;
        }

        float3 palette(float t) {
            t = fract(t);
            const float stops[7] = { 0.0, 0.2, 0.4, 0.5, 0.7, 0.9, 1.0 };
            const float3 colors[7] = {
                float3(0.00, 0.48, 1.00),
                float3(0.69, 0.32, 0.87),
                float3(1.00, 0.23, 0.19),
                float3(0.39, 0.82, 0.78),
                float3(0.35, 0.34, 0.84),
                float3(1.00, 0.18, 0.33),
                float3(0.00, 0.48, 1.00)
            };
            for (uint i = 0; i < 6; ++i) {
                if (t <= stops[i + 1]) {
                    float local = smoothstep(stops[i], stops[i + 1], t);
                    return mix(colors[i], colors[i + 1], local);
                }
            }
            return colors[6];
        }

        float wrappedPhaseDistance(float a, float b) {
            return abs(fract(a - b + 0.5) - 0.5);
        }

        fragment half4 reactiveBaseFragment(
            Varying in [[stage_in]],
            constant Uniforms &u [[buffer(0)]]
        ) {
            float2 position = in.uv * u.resolution;
            float distanceToNotch = unevenRoundedBoxDistance(position, u.resolution);
            float inside = 1.0 - smoothstep(-1.0, 1.0, distanceToNotch);
            float contactLine = 1.0 - smoothstep(0.10, 1.10, abs(distanceToNotch));

            float2 uvPosition = position / u.resolution;
            float2 uvOrigin = u.glowOrigin / u.resolution;
            float touchDistance = length(uvPosition - uvOrigin);
            float safeProgress = max(u.progress, 0.0001);
            float glowIntensity = smoothstep(0.0, 1.0, u.progress)
                * exp(-touchDistance * touchDistance)
                * 3.0;
            glowIntensity *= smoothstep(0.0, 1.0, 1.0 - touchDistance / safeProgress);

            float perimeterPhase = atan2(position.y - u.resolution.y * 0.5,
                                         position.x - u.resolution.x * 0.5) / 6.2831853 + 0.5;
            float primaryHead = exp(-pow(wrappedPhaseDistance(perimeterPhase, fract(u.time * 0.055)) / 0.095, 2.0));
            float counterHead = exp(-pow(wrappedPhaseDistance(perimeterPhase, fract(1.0 - u.time * 0.034)) / 0.16, 2.0));
            float breathing = 0.5 + 0.5 * sin(u.time * 0.82 + perimeterPhase * 12.56637);
            float flow = 0.12 + primaryHead * 0.76 + counterHead * 0.30 + breathing * 0.10;
            float3 spectrum = palette(perimeterPhase - u.time * 0.028 + primaryHead * 0.08);

            // Keep the tutorial's crisp edge, 4px near bloom, and 8px wide
            // bloom, then add two restrained outer diffusion bands. The core
            // remains legible while the spectrum breathes farther into black.
            float glowCore = exp(-pow(abs(distanceToNotch) / 2.0, 2.0));
            float glowNear = exp(-pow(abs(distanceToNotch) / 4.0, 2.0));
            float glowWide = exp(-pow(abs(distanceToNotch) / 9.0, 2.0));
            float glowAura = exp(-pow(abs(distanceToNotch) / 16.0, 2.0));
            float glowHaze = exp(-pow(abs(distanceToNotch) / 26.0, 2.0));
            float3 glow = spectrum * glowIntensity * flow
                * (glowCore * 0.44
                    + glowNear * 0.38
                    + glowWide * 0.30
                    + glowAura * 0.18
                    + glowHaze * 0.08)
                * u.intensity;

            float3 color = glow;
            // A precise contact line anchors the effect to the physical
            // surface while two independently moving heads transform the
            // softer bloom around it.
            color += mix(float3(0.20), spectrum, 0.72)
                * contactLine
                * (0.24 + flow * 0.62)
                * u.intensity;
            color *= max(inside, saturate(glowIntensity));
            float alpha = max(
                inside,
                saturate((glowCore + glowNear + glowWide + glowAura * 0.6 + glowHaze * 0.3)
                    * glowIntensity)
            );
            return half4(half3(color), half(alpha));
        }

        constexpr sampler linearSampler(coord::pixel, address::clamp_to_zero, filter::linear);

        fragment half4 reactiveRippleComposite(
            Varying in [[stage_in]],
            texture2d<half, access::sample> base [[texture(0)]],
            texture2d<half, access::sample> particles [[texture(1)]],
            texture2d<half, access::sample> nearBloom [[texture(2)]],
            texture2d<half, access::sample> wideBloom [[texture(3)]],
            constant Uniforms &u [[buffer(0)]]
        ) {
            float2 position = in.uv * u.resolution;
            float distance = length(position - u.rippleOrigin);
            float delay = distance / u.speed;
            float time = max(0.0, u.rippleTime - delay);
            float rippleAmount = u.amplitude
                * sin(u.frequency * time)
                * exp(-u.decay * time);
            float2 delta = position - u.rippleOrigin;
            float2 direction = length(delta) > 0.001 ? normalize(delta) : float2(0.0);
            float2 newPosition = position + rippleAmount * direction;

            half4 color = base.sample(linearSampler, newPosition);
            if (u.rippleTime >= 0.0 && u.rippleTime <= u.rippleDuration) {
                color.rgb += half3((rippleAmount / u.amplitude) * color.a);
            }
            half4 particleColor = particles.sample(linearSampler, position);
            half4 nearBloomColor = nearBloom.sample(linearSampler, position);
            half4 wideBloomColor = wideBloom.sample(linearSampler, position);
            color.rgb += nearBloomColor.rgb * half(0.28);
            color.rgb += wideBloomColor.rgb * half(0.16);
            color.rgb += particleColor.rgb * particleColor.a;
            color.a = max(
                max(color.a, particleColor.a),
                max(nearBloomColor.a * half(0.55), wideBloomColor.a * half(0.32))
            );
            return color;
        }

        kernel void cleanScreen(
            texture2d<half, access::write> output [[texture(0)]],
            uint2 id [[thread_position_in_grid]]
        ) {
            if (id.x >= output.get_width() || id.y >= output.get_height()) return;
            output.write(half4(0), id);
        }

        float rand(int passSeed) {
            int seed = 57 + passSeed * 241;
            seed = (seed << 13) ^ seed;
            seed = (seed * (seed * seed * 15731 + 789221) + 1376312589) & 2147483647;
            seed = (seed * (seed * seed * 48271 + 39916801) + 2147483647) & 2147483647;
            return ((1.0 - (seed / 1073741824.0)) + 1.0) / 2.0;
        }

        kernel void drawParticles(
            texture2d<half, access::write> output [[texture(0)]],
            device Particle *particles [[buffer(0)]],
            constant ParticleCloudInfo &info [[buffer(1)]],
            uint id [[thread_position_in_grid]]
        ) {
            if (id >= 32) return;

            float width = output.get_width();
            float height = output.get_height();
            float2 center = float2(width * info.center.x, height * info.center.y);
            Particle particle = particles[id];
            float lifespan = particle.lifespan;
            float2 position = particle.position;
            float2 velocity = particle.velocity;

            if (length(center - position) < 20.0
                || (position.x == 0.0 && position.y == 0.0)
                || lifespan > 100.0) {
                position = float2(rand(id) * width, rand(id + 1) * height);
                lifespan = 0.0;
            } else {
                float2 direction = normalize(center - position);
                position += direction * length(velocity);
                lifespan += 1.0;
            }

            particle.lifespan = lifespan;
            particle.position = position;
            particles[id] = particle;

            half4 color = half4(particle.color) * half(lifespan / 100.0) * half(info.progress);
            int2 centerPixel = int2(position);
            int radius = int(ceil(particle.radius * info.progress));
            for (int y = -radius; y <= radius; ++y) {
                for (int x = -radius; x <= radius; ++x) {
                    if (sqrt(float(x * x + y * y)) > particle.radius * info.progress) continue;
                    int2 pixel = centerPixel + int2(x, y);
                    if (pixel.x < 0 || pixel.y < 0 || pixel.x >= int(width) || pixel.y >= int(height)) continue;
                    output.write(color, uint2(pixel));
                }
            }
        }
        """#
    }
}
