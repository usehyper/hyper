import AppKit
import MetalKit
import SwiftUI

enum MetalSimulationKind: String, CaseIterable, Hashable {
    case reactionDiffusion
    case particleFlow

    var displayName: String {
        switch self {
        case .reactionDiffusion: "Reaction diffusion"
        case .particleFlow: "Compute particles"
        }
    }

    var sentence: String {
        switch self {
        case .reactionDiffusion: "A persistent chemical field grows, divides, and repairs itself across frames."
        case .particleFlow: "Thousands of GPU-updated particles follow a changing curl and attraction field."
        }
    }
}

/// Stateful Metal experiments for Motion Lab. Unlike the procedural field
/// shader, these modes retain GPU state between frames: reaction diffusion
/// ping-pongs textures and particles evolve in a compute buffer.
struct MetalSimulationNotchView: NSViewRepresentable {
    let kind: MetalSimulationKind
    let intensity: Double
    let replayID: Int

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero)
        view.device = MTLCreateSystemDefaultDevice()
        view.colorPixelFormat = .bgra8Unorm
        view.clearColor = MTLClearColorMake(0, 0, 0, 0)
        view.framebufferOnly = true
        view.preferredFramesPerSecond = 60
        view.enableSetNeedsDisplay = false
        view.isPaused = false
        context.coordinator.install(on: view)
        context.coordinator.update(kind: kind, intensity: intensity, replayID: replayID)
        return view
    }

    func updateNSView(_ view: MTKView, context: Context) {
        context.coordinator.update(kind: kind, intensity: intensity, replayID: replayID)
    }

    final class Coordinator: NSObject, MTKViewDelegate {
        private static let simulationWidth = 512
        private static let simulationHeight = 256
        private static let particleCount = 12_288

        private var queue: MTLCommandQueue?
        private var reactionPipeline: MTLComputePipelineState?
        private var particlePipeline: MTLComputePipelineState?
        private var fieldRenderPipeline: MTLRenderPipelineState?
        private var particleRenderPipeline: MTLRenderPipelineState?
        private var reactionTextures: [MTLTexture] = []
        private var reactionReadIndex = 0
        private var particleBuffer: MTLBuffer?
        private var startedAt = CACurrentMediaTime()
        private var lastFrameAt = CACurrentMediaTime()
        private var kind: MetalSimulationKind = .reactionDiffusion
        private var intensity: Float = 1
        private var replayID = 0
        private var needsReset = true

        @MainActor
        func install(on view: MTKView) {
            guard let device = view.device else { return }
            queue = device.makeCommandQueue()
            do {
                let library = try device.makeLibrary(source: Self.shaderSource, options: nil)
                reactionPipeline = try device.makeComputePipelineState(function: library.makeFunction(name: "reaction_step")!)
                particlePipeline = try device.makeComputePipelineState(function: library.makeFunction(name: "particle_step")!)

                let fieldDescriptor = MTLRenderPipelineDescriptor()
                fieldDescriptor.vertexFunction = library.makeFunction(name: "fullscreen_vertex")
                fieldDescriptor.fragmentFunction = library.makeFunction(name: "reaction_fragment")
                fieldDescriptor.colorAttachments[0].pixelFormat = view.colorPixelFormat
                Self.enableAlpha(on: fieldDescriptor)
                fieldRenderPipeline = try device.makeRenderPipelineState(descriptor: fieldDescriptor)

                let particleDescriptor = MTLRenderPipelineDescriptor()
                particleDescriptor.vertexFunction = library.makeFunction(name: "particle_vertex")
                particleDescriptor.fragmentFunction = library.makeFunction(name: "particle_fragment")
                particleDescriptor.colorAttachments[0].pixelFormat = view.colorPixelFormat
                Self.enableAdditiveAlpha(on: particleDescriptor)
                particleRenderPipeline = try device.makeRenderPipelineState(descriptor: particleDescriptor)

                allocateReactionTextures(device: device)
                allocateParticles(device: device)
                view.delegate = self
            } catch {
                NSLog("Core Motion Lab simulation pipeline failed: %@", String(describing: error))
            }
        }

        @MainActor
        func update(kind: MetalSimulationKind, intensity: Double, replayID: Int) {
            if kind != self.kind || replayID != self.replayID {
                self.kind = kind
                self.replayID = replayID
                needsReset = true
                startedAt = CACurrentMediaTime()
            }
            self.intensity = Float(max(0.45, min(1.55, intensity)))
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

        func draw(in view: MTKView) {
            guard
                let queue,
                let command = queue.makeCommandBuffer(),
                let pass = view.currentRenderPassDescriptor,
                let drawable = view.currentDrawable
            else { return }

            if needsReset {
                resetSimulation()
                needsReset = false
            }

            let now = CACurrentMediaTime()
            let delta = Float(min(1.0 / 24.0, max(1.0 / 240.0, now - lastFrameAt)))
            lastFrameAt = now
            var uniforms = SimulationUniforms(
                resolution: SIMD2(Float(view.drawableSize.width), Float(view.drawableSize.height)),
                simulationSize: SIMD2(Float(Self.simulationWidth), Float(Self.simulationHeight)),
                time: Float(now - startedAt),
                deltaTime: delta,
                intensity: intensity,
                particleCount: UInt32(Self.particleCount)
            )

            switch kind {
            case .reactionDiffusion:
                encodeReaction(on: command, uniforms: &uniforms)
                encodeReactionRender(on: command, pass: pass, uniforms: &uniforms)
            case .particleFlow:
                encodeParticles(on: command, uniforms: &uniforms)
                encodeParticleRender(on: command, pass: pass, uniforms: &uniforms)
            }

            command.present(drawable)
            command.commit()
        }

        private static func enableAlpha(on descriptor: MTLRenderPipelineDescriptor) {
            descriptor.colorAttachments[0].isBlendingEnabled = true
            descriptor.colorAttachments[0].sourceRGBBlendFactor = .sourceAlpha
            descriptor.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
        }

        private static func enableAdditiveAlpha(on descriptor: MTLRenderPipelineDescriptor) {
            descriptor.colorAttachments[0].isBlendingEnabled = true
            descriptor.colorAttachments[0].sourceRGBBlendFactor = .sourceAlpha
            descriptor.colorAttachments[0].destinationRGBBlendFactor = .one
            descriptor.colorAttachments[0].sourceAlphaBlendFactor = .one
            descriptor.colorAttachments[0].destinationAlphaBlendFactor = .one
        }

        private func allocateReactionTextures(device: MTLDevice) {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .rgba32Float,
                width: Self.simulationWidth,
                height: Self.simulationHeight,
                mipmapped: false
            )
            descriptor.usage = [.shaderRead, .shaderWrite]
            descriptor.storageMode = .shared
            reactionTextures = [device.makeTexture(descriptor: descriptor), device.makeTexture(descriptor: descriptor)].compactMap { $0 }
        }

        private func allocateParticles(device: MTLDevice) {
            var particles = [SIMD4<Float>]()
            particles.reserveCapacity(Self.particleCount)
            for index in 0..<Self.particleCount {
                let seed = Float(index) / Float(Self.particleCount)
                let angle = seed * Float.pi * 2 * 19
                let radius = 0.04 + 0.88 * sqrt(seed)
                particles.append(SIMD4(cos(angle) * radius, sin(angle) * radius * 0.46, seed, 0))
            }
            particleBuffer = device.makeBuffer(bytes: particles, length: MemoryLayout<SIMD4<Float>>.stride * particles.count)
        }

        private func resetSimulation() {
            resetReactionTextures()
            if let device = queue?.device { allocateParticles(device: device) }
            reactionReadIndex = 0
            lastFrameAt = CACurrentMediaTime()
        }

        private func resetReactionTextures() {
            guard reactionTextures.count == 2 else { return }
            var cells = Array(repeating: SIMD4<Float>(1, 0, 0, 1), count: Self.simulationWidth * Self.simulationHeight)
            let centers = [
                SIMD2(Self.simulationWidth / 2, Self.simulationHeight / 2),
                SIMD2(Self.simulationWidth / 3, Self.simulationHeight / 2),
                SIMD2(Self.simulationWidth * 2 / 3, Self.simulationHeight / 2)
            ]
            for center in centers {
                for y in max(0, center.y - 12)..<min(Self.simulationHeight, center.y + 12) {
                    for x in max(0, center.x - 12)..<min(Self.simulationWidth, center.x + 12) {
                        let dx = x - center.x
                        let dy = y - center.y
                        if dx * dx + dy * dy < 120 { cells[y * Self.simulationWidth + x] = SIMD4(0, 1, 0, 1) }
                    }
                }
            }
            cells.withUnsafeBytes { bytes in
                for texture in reactionTextures {
                    texture.replace(
                        region: MTLRegionMake2D(0, 0, Self.simulationWidth, Self.simulationHeight),
                        mipmapLevel: 0,
                        withBytes: bytes.baseAddress!,
                        bytesPerRow: Self.simulationWidth * MemoryLayout<SIMD4<Float>>.stride
                    )
                }
            }
        }

        private func encodeReaction(on command: MTLCommandBuffer, uniforms: inout SimulationUniforms) {
            guard let pipeline = reactionPipeline, reactionTextures.count == 2 else { return }
            for _ in 0..<5 {
                guard let encoder = command.makeComputeCommandEncoder() else { return }
                let writeIndex = 1 - reactionReadIndex
                encoder.setComputePipelineState(pipeline)
                encoder.setTexture(reactionTextures[reactionReadIndex], index: 0)
                encoder.setTexture(reactionTextures[writeIndex], index: 1)
                encoder.setBytes(&uniforms, length: MemoryLayout<SimulationUniforms>.stride, index: 0)
                dispatch2D(encoder: encoder, pipeline: pipeline, width: Self.simulationWidth, height: Self.simulationHeight)
                encoder.endEncoding()
                reactionReadIndex = writeIndex
            }
        }

        private func encodeReactionRender(on command: MTLCommandBuffer, pass: MTLRenderPassDescriptor, uniforms: inout SimulationUniforms) {
            guard let pipeline = fieldRenderPipeline, reactionTextures.count == 2, let encoder = command.makeRenderCommandEncoder(descriptor: pass) else { return }
            encoder.setRenderPipelineState(pipeline)
            encoder.setFragmentTexture(reactionTextures[reactionReadIndex], index: 0)
            encoder.setFragmentBytes(&uniforms, length: MemoryLayout<SimulationUniforms>.stride, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            encoder.endEncoding()
        }

        private func encodeParticles(on command: MTLCommandBuffer, uniforms: inout SimulationUniforms) {
            guard let pipeline = particlePipeline, let particleBuffer, let encoder = command.makeComputeCommandEncoder() else { return }
            encoder.setComputePipelineState(pipeline)
            encoder.setBuffer(particleBuffer, offset: 0, index: 0)
            encoder.setBytes(&uniforms, length: MemoryLayout<SimulationUniforms>.stride, index: 1)
            let width = pipeline.threadExecutionWidth
            encoder.dispatchThreads(MTLSize(width: Self.particleCount, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: width, height: 1, depth: 1))
            encoder.endEncoding()
        }

        private func encodeParticleRender(on command: MTLCommandBuffer, pass: MTLRenderPassDescriptor, uniforms: inout SimulationUniforms) {
            guard let pipeline = particleRenderPipeline, let particleBuffer, let encoder = command.makeRenderCommandEncoder(descriptor: pass) else { return }
            encoder.setRenderPipelineState(pipeline)
            encoder.setVertexBuffer(particleBuffer, offset: 0, index: 0)
            encoder.setVertexBytes(&uniforms, length: MemoryLayout<SimulationUniforms>.stride, index: 1)
            encoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: Self.particleCount)
            encoder.endEncoding()
        }

        private func dispatch2D(encoder: MTLComputeCommandEncoder, pipeline: MTLComputePipelineState, width: Int, height: Int) {
            let threadWidth = pipeline.threadExecutionWidth
            let threadHeight = max(1, pipeline.maxTotalThreadsPerThreadgroup / threadWidth)
            encoder.dispatchThreads(
                MTLSize(width: width, height: height, depth: 1),
                threadsPerThreadgroup: MTLSize(width: threadWidth, height: threadHeight, depth: 1)
            )
        }

        private struct SimulationUniforms {
            var resolution: SIMD2<Float>
            var simulationSize: SIMD2<Float>
            var time: Float
            var deltaTime: Float
            var intensity: Float
            var particleCount: UInt32
        }

        private static let shaderSource = #"""
        #include <metal_stdlib>
        using namespace metal;

        struct Uniforms {
            float2 resolution;
            float2 simulationSize;
            float time;
            float deltaTime;
            float intensity;
            uint particleCount;
        };
        struct Varying { float4 position [[position]]; float2 uv; };
        struct ParticleOut { float4 position [[position]]; float pointSize [[point_size]]; float energy; };

        vertex Varying fullscreen_vertex(uint id [[vertex_id]]) {
            float2 positions[3] = { float2(-1.0, -1.0), float2(3.0, -1.0), float2(-1.0, 3.0) };
            Varying out;
            out.position = float4(positions[id], 0.0, 1.0);
            out.uv = positions[id] * 0.5 + 0.5;
            return out;
        }

        kernel void reaction_step(
            texture2d<float, access::read> source [[texture(0)]],
            texture2d<float, access::write> target [[texture(1)]],
            constant Uniforms &u [[buffer(0)]],
            uint2 gid [[thread_position_in_grid]]
        ) {
            uint width = source.get_width();
            uint height = source.get_height();
            if (gid.x >= width || gid.y >= height) return;
            int2 p = int2(gid);
            auto sample = [&](int2 q) {
                q.x = (q.x + int(width)) % int(width);
                q.y = (q.y + int(height)) % int(height);
                return source.read(uint2(q)).xy;
            };
            float2 center = sample(p);
            float2 lap = sample(p + int2(1, 0)) + sample(p + int2(-1, 0)) + sample(p + int2(0, 1)) + sample(p + int2(0, -1));
            lap += 0.2 * (sample(p + int2(1, 1)) + sample(p + int2(-1, 1)) + sample(p + int2(1, -1)) + sample(p + int2(-1, -1)));
            lap -= center * 4.8;
            float a = center.x;
            float b = center.y;
            float feed = 0.034 + 0.004 * sin(u.time * 0.11);
            float kill = 0.061 + 0.002 * u.intensity;
            float reaction = a * b * b;
            a += (1.0 * lap.x - reaction + feed * (1.0 - a)) * 0.82;
            b += (0.48 * lap.y + reaction - (kill + feed) * b) * 0.82;
            target.write(float4(clamp(a, 0.0, 1.0), clamp(b, 0.0, 1.0), 0.0, 1.0), gid);
        }

        fragment float4 reaction_fragment(Varying in [[stage_in]], texture2d<float> field [[texture(0)]], constant Uniforms &u [[buffer(0)]]) {
            constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
            float2 chemistry = field.sample(s, float2(in.uv.x, 1.0 - in.uv.y)).xy;
            float edge = smoothstep(0.06, 0.22, abs(chemistry.x - chemistry.y));
            float veins = smoothstep(0.42, 0.78, chemistry.y) + smoothstep(0.055, 0.005, abs(chemistry.y - 0.34));
            float alpha = clamp(edge * 0.42 + veins, 0.0, 1.0);
            return float4(float3(alpha), alpha);
        }

        float hash11(float x) { return fract(sin(x * 91.3458) * 47453.5453); }

        kernel void particle_step(device float4 *particles [[buffer(0)]], constant Uniforms &u [[buffer(1)]], uint id [[thread_position_in_grid]]) {
            if (id >= u.particleCount) return;
            float4 particle = particles[id];
            float2 p = particle.xy;
            float seed = particle.z;
            float angle = sin(p.y * 5.1 + u.time * 0.46) + cos(p.x * 4.3 - u.time * 0.31) + seed * 6.28318;
            float2 curl = float2(cos(angle), sin(angle)) * (0.16 + 0.12 * u.intensity);
            float2 poleA = float2(-0.34 + 0.08 * sin(u.time * 0.37), 0.0);
            float2 poleB = float2(0.34 + 0.08 * cos(u.time * 0.29), 0.0);
            float2 attraction = normalize(poleA - p + 0.001) / (0.12 + dot(poleA - p, poleA - p));
            attraction -= normalize(poleB - p + 0.001) / (0.12 + dot(poleB - p, poleB - p));
            p += (curl + attraction * 0.018) * u.deltaTime;
            p.x += sin(p.y * 8.0 + u.time) * 0.018 * u.deltaTime;
            if (abs(p.x) > 1.05 || abs(p.y) > 0.52) {
                float a = seed * 91.0 + u.time * 0.07;
                p = float2(cos(a) * 0.12, sin(a) * 0.05);
            }
            particles[id] = float4(p, seed, length(curl));
        }

        vertex ParticleOut particle_vertex(const device float4 *particles [[buffer(0)]], constant Uniforms &u [[buffer(1)]], uint id [[vertex_id]]) {
            float4 particle = particles[id];
            ParticleOut out;
            out.position = float4(particle.x, particle.y * 1.65, 0.0, 1.0);
            out.pointSize = 1.4 + 2.4 * u.intensity * (0.3 + particle.z);
            out.energy = 0.25 + 0.75 * particle.w;
            return out;
        }

        fragment float4 particle_fragment(ParticleOut in [[stage_in]], float2 point [[point_coord]]) {
            float distance = length(point - 0.5);
            float alpha = smoothstep(0.5, 0.05, distance) * (0.28 + in.energy * 0.72);
            return float4(float3(alpha), alpha);
        }
        """#
    }
}
