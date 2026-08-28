import AppKit
import CoreIslandKit
import MetalKit
import SwiftUI

enum MetalNotchMode: Hashable {
    case state(IslandState)
    case ripple
    case magnetic
    case ink
    case voronoi
    case liquidBranch
    case waveInterference
    case eventHorizon
    case filamentBraid
    case causticLens
    case crystalline
    case plasma
    case voiceMembrane
    case auroraBloom
    case spectralRibbon
    case chromaticShockwave
    case particleHalo
    case liquidNeon
    case glassVoiceOrb
    case nebulaCore
    case sonicAperture
    case planConstellation
    case repairSeam
    case decisionBifurcation
    case verificationLattice

    /// The single production motion vocabulary. Motion Lab may contain many
    /// experiments, but the live notch only promotes effects that have an
    /// explicit cognitive meaning here.
    static func productionMode(for state: IslandState) -> MetalNotchMode {
        switch state {
        case .idle:
            .state(.idle)
        case .listening:
            .voiceMembrane
        case .thinking:
            .auroraBloom
        case .proposing:
            .liquidNeon
        case .awaitingApproval, .executing:
            .spectralRibbon
        case .complete:
            .verificationLattice
        case .speaking:
            // Speaking is rendered by SparklingReactiveControl so its bloom
            // follows the real speech signal instead of an unrelated clock.
            .state(.speaking)
        case .failure:
            // Recomposition reads as repair without introducing the rejected
            // stitched-seam treatment into the production language.
            .liquidNeon
        }
    }

    /// The compact Motion Lab card is the approved visual footprint for the
    /// live notch. Its 3.2 scale fills the lane while preserving each effect's
    /// fine structure; the 4.6 focus-canvas scale is intentionally reserved
    /// for the much taller 150-point inspection surface.
    static func productionVisualScale(for state: IslandState) -> Double {
        state == .idle ? 1.0 : 3.2
    }

    var shaderCode: UInt32 {
        switch self {
        case .state(let state):
            switch state {
            case .idle: 0
            case .listening: 1
            case .thinking: 2
            case .proposing: 3
            case .awaitingApproval: 4
            case .executing: 5
            case .complete: 6
            case .speaking: 7
            case .failure: 8
            }
        case .ripple: 9
        case .magnetic: 10
        case .ink: 11
        case .voronoi: 12
        case .liquidBranch: 13
        case .waveInterference: 14
        case .eventHorizon: 15
        case .filamentBraid: 16
        case .causticLens: 17
        case .crystalline: 18
        case .plasma: 19
        case .voiceMembrane: 20
        case .auroraBloom: 21
        case .spectralRibbon: 22
        case .chromaticShockwave: 23
        case .particleHalo: 24
        case .liquidNeon: 25
        case .glassVoiceOrb: 26
        case .nebulaCore: 27
        case .sonicAperture: 28
        case .planConstellation: 29
        case .repairSeam: 30
        case .decisionBifurcation: 31
        case .verificationLattice: 32
        }
    }
}

/// The shared procedural Metal field used by both Motion Lab and the live
/// notch. It renders geometry from signed-distance fields instead of shipping
/// a stack of image assets, so every state can deform continuously.
struct MetalNotchSignalView: NSViewRepresentable {
    let mode: MetalNotchMode
    let intensity: Double
    let replayID: Int
    var visualScale: Double = 1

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
        context.coordinator.update(mode: mode, intensity: intensity, replayID: replayID, visualScale: visualScale)
        return view
    }

    func updateNSView(_ view: MTKView, context: Context) {
        context.coordinator.update(mode: mode, intensity: intensity, replayID: replayID, visualScale: visualScale)
    }

    final class Coordinator: NSObject, MTKViewDelegate {
        private var queue: MTLCommandQueue?
        private var pipeline: MTLRenderPipelineState?
        private var startedAt = CACurrentMediaTime()
        private var mode: UInt32 = 1
        private var intensity: Float = 1
        private var visualScale: Float = 1
        private var replayID = 0

        @MainActor
        func install(on view: MTKView) {
            guard let device = view.device else { return }
            queue = device.makeCommandQueue()
            do {
                let library = try device.makeLibrary(source: Self.shaderSource, options: nil)
                let descriptor = MTLRenderPipelineDescriptor()
                descriptor.vertexFunction = library.makeFunction(name: "notch_vertex")
                descriptor.fragmentFunction = library.makeFunction(name: "notch_fragment")
                descriptor.colorAttachments[0].pixelFormat = view.colorPixelFormat
                descriptor.colorAttachments[0].isBlendingEnabled = true
                descriptor.colorAttachments[0].sourceRGBBlendFactor = .sourceAlpha
                descriptor.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
                pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
                view.delegate = self
            } catch {
                NSLog("Core Motion Lab Metal pipeline failed: %@", String(describing: error))
            }
        }

        @MainActor
        func update(mode: MetalNotchMode, intensity: Double, replayID: Int, visualScale: Double) {
            let nextMode = mode.shaderCode
            if nextMode != self.mode || replayID != self.replayID {
                startedAt = CACurrentMediaTime()
            }
            self.mode = nextMode
            self.intensity = Float(max(0.2, min(1.8, intensity)))
            self.visualScale = Float(max(0.5, min(5.5, visualScale)))
            self.replayID = replayID
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

        func draw(in view: MTKView) {
            guard
                let pipeline,
                let queue,
                let pass = view.currentRenderPassDescriptor,
                let drawable = view.currentDrawable,
                let command = queue.makeCommandBuffer(),
                let encoder = command.makeRenderCommandEncoder(descriptor: pass)
            else { return }

            var uniforms = NotchUniforms(
                resolution: SIMD2(Float(view.drawableSize.width), Float(view.drawableSize.height)),
                time: Float(CACurrentMediaTime()),
                intensity: intensity,
                mode: mode,
                phase: Float(min(1, (CACurrentMediaTime() - startedAt) / 0.72)),
                visualScale: visualScale,
                padding: SIMD2.zero
            )
            encoder.setRenderPipelineState(pipeline)
            encoder.setFragmentBytes(&uniforms, length: MemoryLayout<NotchUniforms>.stride, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            encoder.endEncoding()
            command.present(drawable)
            command.commit()
        }

        private struct NotchUniforms {
            var resolution: SIMD2<Float>
            var time: Float
            var intensity: Float
            var mode: UInt32
            var phase: Float
            var visualScale: Float
            var padding: SIMD2<Float>
        }

        private static let shaderSource = #"""
        #include <metal_stdlib>
        using namespace metal;

        struct Varying { float4 position [[position]]; float2 uv; };
        struct Uniforms {
            float2 resolution;
            float time;
            float intensity;
            uint mode;
            float phase;
            float visualScale;
            float2 padding;
        };

        vertex Varying notch_vertex(uint id [[vertex_id]]) {
            float2 positions[3] = { float2(-1.0, -1.0), float2(3.0, -1.0), float2(-1.0, 3.0) };
            Varying out;
            out.position = float4(positions[id], 0.0, 1.0);
            out.uv = positions[id] * 0.5 + 0.5;
            return out;
        }

        float hash21(float2 p) {
            p = fract(p * float2(123.34, 456.21));
            p += dot(p, p + 45.32);
            return fract(p.x * p.y);
        }

        float noise21(float2 p) {
            float2 i = floor(p);
            float2 f = fract(p);
            f = f * f * (3.0 - 2.0 * f);
            return mix(mix(hash21(i), hash21(i + float2(1.0, 0.0)), f.x),
                       mix(hash21(i + float2(0.0, 1.0)), hash21(i + float2(1.0, 1.0)), f.x), f.y);
        }

        float fbm(float2 p) {
            float value = 0.0;
            float amplitude = 0.5;
            for (uint i = 0; i < 5; ++i) {
                value += amplitude * noise21(p);
                p = float2(1.62 * p.x - 1.17 * p.y, 1.17 * p.x + 1.62 * p.y) + 0.13;
                amplitude *= 0.5;
            }
            return value;
        }

        float sdCircle(float2 p, float r) { return length(p) - r; }
        float sdSegment(float2 p, float2 a, float2 b) {
            float2 pa = p - a;
            float2 ba = b - a;
            float h = clamp(dot(pa, ba) / max(dot(ba, ba), 0.00001), 0.0, 1.0);
            return length(pa - ba * h);
        }
        float sdBox(float2 p, float2 b) {
            float2 d = abs(p) - b;
            return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0);
        }
        float sdDiamond(float2 p, float r) { return (abs(p.x) + abs(p.y) - r) * 0.7071; }
        float sdHex(float2 p, float r) {
            p = abs(p);
            return max(p.x * 0.866025 + p.y * 0.5, p.y) - r;
        }
        float ring(float d, float width) { return 1.0 - smoothstep(width, width + 0.012, abs(d)); }
        float glow(float d, float gain) { return gain / (0.025 + abs(d) * 8.0); }

        float particle(float2 p, float2 center, float radius) {
            return 1.0 - smoothstep(radius, radius + 0.012, length(p - center));
        }

        float3 spectralPalette(float phase) {
            phase = fract(phase);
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
                if (phase <= stops[i + 1]) {
                    float local = smoothstep(stops[i], stops[i + 1], phase);
                    return mix(colors[i], colors[i + 1], local);
                }
            }
            return colors[6];
        }

        fragment float4 notch_fragment(Varying in [[stage_in]], constant Uniforms &u [[buffer(0)]]) {
            float2 p = in.uv * 2.0 - 1.0;
            p.x *= u.resolution.x / max(1.0, u.resolution.y);
            // Presentation scale changes the physical footprint of the same
            // state choreography. Motion Lab can examine a full-notch signal
            // without forking the state language used by the shipping client.
            p /= max(0.5, u.visualScale);
            // Motion Lab has room for fine geometry; the production notch is
            // only 32–38 px tall. Enlarge the same semantic field at compact
            // heights so it remains readable without creating a second set of
            // state animations.
            float compactness = 1.0 - smoothstep(44.0, 104.0, u.resolution.y);
            p *= mix(1.0, 0.62, compactness);
            // A few compositions carry a larger semantic perimeter than the
            // orbital states. Normalize those fields again at notch height so
            // their complete silhouette remains inside both a narrow hardware
            // wing and a continuous external-display notch.
            float compactStateScale = 1.0;
            if (u.mode == 3) compactStateScale = mix(1.0, 1.42, compactness);
            if (u.mode == 4) compactStateScale = mix(1.0, 1.34, compactness);
            if (u.mode == 8) compactStateScale = mix(1.0, 1.30, compactness);
            p *= compactStateScale;
            float t = u.time;
            float reveal = smoothstep(0.0, 1.0, u.phase);
            float ink = 0.0;

            if (u.mode == 0) {
                // IDLE — a quiet persistent particle clock. One slow phase
                // passes through the orbit without introducing a separate
                // readiness dot or legacy icon language.
                for (uint i = 0; i < 12; ++i) {
                    float q = float(i) / 12.0;
                    float angle = q * 6.28318 + t * 0.34;
                    float radius = 0.22 + 0.012 * sin(t * 0.55 + q * 6.28318);
                    float pulse = 0.36 + 0.64 * pow(0.5 + 0.5 * cos(angle - t * 0.82), 4.0);
                    float2 c = float2(cos(angle), sin(angle)) * radius;
                    ink += particle(p, c, 0.013 + pulse * 0.007) * (0.34 + pulse * 0.54);
                }
                float core = sdDiamond(p, 0.055 + 0.004 * sin(t * 0.52));
                ink += ring(core, 0.010) * 0.46;
            } else if (u.mode == 1) {
                // LISTENING — the idle nucleus opens and breathes with input.
                // The independent spectrum layer supplies the real microphone
                // amplitude and color; this field only establishes continuity.
                for (uint i = 0; i < 14; ++i) {
                    float q = float(i) / 14.0;
                    float angle = q * 6.28318 + t * 0.22;
                    float breath = 0.245 + 0.026 * sin(t * 1.45 + q * 6.28318);
                    float2 c = float2(cos(angle), sin(angle)) * breath;
                    ink += particle(p, c, 0.014 + 0.006 * u.intensity) * 0.78;
                }
                float core = sdCircle(p, 0.065 + 0.010 * sin(t * 1.45));
                ink += ring(core, 0.012) * 0.70;
            } else if (u.mode == 2) {
                // THINKING — the same clock accelerates and folds inward.
                for (uint i = 0; i < 16; ++i) {
                    float q = float(i) / 16.0;
                    float direction = (i % 2 == 0) ? 1.0 : -1.0;
                    float angle = q * 6.28318 + t * (0.72 + q * 0.24) * direction;
                    float radius = 0.245 - 0.055 * sin(t * 0.72 + q * 12.566);
                    float2 c = float2(cos(angle), sin(angle)) * radius;
                    ink += particle(p, c, 0.014 + 0.005 * sin(q * 9.0 + t)) * 0.82;
                }
                float core = sdDiamond(p, 0.072 + 0.008 * sin(t * 1.10));
                ink += ring(core, 0.011) * 0.68;
            } else if (u.mode == 3) {
                // PROPOSING — two quiet particle groups converge into one.
                float approach = 0.31 - 0.19 * (0.5 + 0.5 * sin(t * 0.72));
                for (uint i = 0; i < 7; ++i) {
                    float q = float(i) / 7.0;
                    float a = q * 6.28318 + t * 0.25;
                    float2 orbit = float2(cos(a), sin(a)) * 0.085;
                    ink += particle(p, float2(-approach, 0.0) + orbit, 0.017) * 0.76;
                    ink += particle(p, float2( approach, 0.0) - orbit, 0.017) * 0.76;
                }
                float candidate = sdDiamond(p, 0.070);
                ink += ring(candidate, 0.011) * smoothstep(0.24, 0.10, approach);
            } else if (u.mode == 4) {
                // AWAITING — motion settles into a measured breathing boundary.
                float boundary = sdCircle(p, 0.245 + 0.008 * sin(t * 0.72));
                ink += ring(boundary, 0.011) * 0.52;
                for (uint i = 0; i < 4; ++i) {
                    float a = float(i) * 1.570795 + t * 0.10;
                    ink += particle(p, float2(cos(a), sin(a)) * 0.245, 0.022) * 0.92;
                }
                ink += ring(sdDiamond(p, 0.068), 0.010) * 0.68;
            } else if (u.mode == 5) {
                // EXECUTING — one directional pulse advances through the
                // familiar particle clock instead of becoming a data grid.
                for (uint i = 0; i < 14; ++i) {
                    float q = float(i) / 14.0;
                    float angle = q * 6.28318 + t * 0.38;
                    float leading = pow(0.5 + 0.5 * cos(angle - t * 1.55), 8.0);
                    float2 c = float2(cos(angle), sin(angle)) * 0.245;
                    ink += particle(p, c, 0.014 + leading * 0.015) * (0.34 + leading * 0.78);
                }
                ink += ring(sdDiamond(p, 0.066), 0.010) * 0.62;
            } else if (u.mode == 6) {
                // COMPLETE — one restrained outward confirmation, then calm.
                float settle = 1.0 - exp(-u.phase * 5.0);
                float radius = mix(0.07, 0.255, settle);
                for (uint i = 0; i < 12; ++i) {
                    float a = float(i) / 12.0 * 6.28318;
                    ink += particle(p, float2(cos(a), sin(a)) * radius, 0.017) * 0.82;
                }
                ink += ring(sdCircle(p, 0.058), 0.011) * 0.72;
            } else if (u.mode == 7) {
                // SPEAKING — retain the nucleus while the phoneme-driven
                // spectrum layer performs the expressive audio animation.
                for (uint i = 0; i < 14; ++i) {
                    float q = float(i) / 14.0;
                    float angle = q * 6.28318 + t * 0.30;
                    float radius = 0.23 + 0.018 * sin(t * 1.8 + q * 9.0);
                    ink += particle(p, float2(cos(angle), sin(angle)) * radius, 0.017) * 0.70;
                }
                ink += ring(sdCircle(p, 0.062 + 0.008 * sin(t * 1.8)), 0.011) * 0.72;
            } else if (u.mode == 8) {
                // FAILURE / REPAIR — a single missing beat in the orbit,
                // pulsing slowly until the system restores continuity.
                for (uint i = 0; i < 12; ++i) {
                    if (i == 2 || i == 3) continue;
                    float q = float(i) / 12.0;
                    float angle = q * 6.28318 + t * 0.12;
                    float2 c = float2(cos(angle), sin(angle)) * 0.245;
                    ink += particle(p, c, 0.016) * (0.48 + 0.28 * sin(t * 1.1 + q * 6.28318));
                }
                float core = sdDiamond(p, 0.068 + 0.007 * sin(t * 1.1));
                ink += ring(core, 0.011) * 0.68;
            } else if (u.mode == 9) {
                // RIPPLE — several impulses propagate, interfere, and decay.
                float2 origins[3] = {
                    float2(-0.52, 0.05),
                    float2(0.34, -0.18),
                    float2(0.12, 0.30)
                };
                for (uint i = 0; i < 3; ++i) {
                    float distance = length(p - origins[i]);
                    float wave = sin(distance * 34.0 - t * (3.2 + float(i) * 0.45));
                    float envelope = exp(-distance * 2.4) * (0.5 + 0.5 * sin(t * 0.24 + float(i)));
                    ink += smoothstep(0.78, 0.98, wave) * envelope * 0.82;
                }
                ink += glow(sdCircle(p, 0.08 + 0.012 * sin(t * 1.7)), 0.004) * 0.08;
            } else if (u.mode == 10) {
                // MAGNETIC — dipole flux lines bend around two moving poles.
                float drift = sin(t * 0.48) * 0.08;
                float2 leftPole = float2(-0.36 - drift, 0.0);
                float2 rightPole = float2(0.36 + drift, 0.0);
                float2 a = p - leftPole;
                float2 b = p - rightPole;
                float angle = atan2(a.y, a.x) - atan2(b.y, b.x);
                float radius = length(a) + length(b);
                float flux = abs(sin(angle * 5.0 + radius * 4.0 - t * 0.35));
                float mask = smoothstep(1.45, 0.18, radius);
                ink += smoothstep(0.90, 0.985, flux) * mask;
                ink += particle(p, leftPole, 0.035) + particle(p, rightPole, 0.035);
            } else if (u.mode == 11) {
                // INK — domain-warped fluid folds moving through a narrow field.
                float2 q = p * 1.55;
                float n1 = fbm(q + float2(t * 0.10, -t * 0.07));
                float n2 = fbm(q * 1.7 + float2(-t * 0.08, t * 0.06) + n1 * 1.8);
                float ribbon = abs(q.y + (n1 - 0.5) * 0.72 + sin(q.x * 2.2 + t * 0.55) * 0.10);
                float folds = abs(sin((n2 + q.x * 0.24) * 15.0 - t * 0.8));
                ink += smoothstep(0.22, 0.025, ribbon) * (0.34 + smoothstep(0.72, 0.98, folds));
                ink += smoothstep(0.055, 0.0, abs(ribbon - 0.15)) * 0.48;
            } else if (u.mode == 12) {
                // VORONOI — moving nuclei continuously re-partition the field.
                float2 grid = p * 3.2;
                float2 cell = floor(grid);
                float2 local = fract(grid) - 0.5;
                float nearest = 10.0;
                float second = 10.0;
                for (int y = -1; y <= 1; ++y) {
                    for (int x = -1; x <= 1; ++x) {
                        float2 offset = float2(float(x), float(y));
                        float seed = hash21(cell + offset);
                        float2 jitter = float2(sin(t * 0.42 + seed * 6.283), cos(t * 0.37 + seed * 5.13)) * 0.28;
                        float distance = length(local - offset - jitter);
                        if (distance < nearest) { second = nearest; nearest = distance; }
                        else if (distance < second) { second = distance; }
                    }
                }
                float edge = second - nearest;
                ink += smoothstep(0.075, 0.012, edge) * 0.84;
                ink += smoothstep(0.10, 0.0, nearest) * 0.64;
            } else if (u.mode == 13) {
                // BRANCH — a child surface pinches away from the parent field.
                float cycle = 0.5 - 0.5 * cos(t * 0.62);
                float split = smoothstep(0.18, 0.82, cycle);
                float parent = sdBox(p - float2(-0.22 * split, 0.0), float2(0.45, 0.20));
                float child = sdCircle(p - float2(0.52 * split, 0.0), mix(0.20, 0.14, split));
                float unionDistance = -log(exp(-11.0 * parent) + exp(-11.0 * child)) / 11.0;
                ink += ring(unionDistance, 0.014) * 0.86 + glow(unionDistance, 0.004) * 0.10;
                for (uint i = 0; i < 7; ++i) {
                    float q = float(i) / 6.0;
                    float2 c = mix(float2(0.06, 0.0), float2(0.52, 0.0), q * split);
                    ink += particle(p, c, 0.010 + 0.006 * sin(q * 3.14)) * (0.2 + split * 0.5);
                }
            } else if (u.mode == 14) {
                // INTERFERENCE — several coherent emitters build and erase a
                // living lattice. The pattern never translates as one sheet;
                // phase relationships continuously rewrite the whole field.
                float2 sources[4] = {
                    float2(-0.58, -0.18), float2(-0.20, 0.24),
                    float2(0.24, -0.22), float2(0.60, 0.16)
                };
                float field = 0.0;
                for (uint i = 0; i < 4; ++i) {
                    float distance = length(p - sources[i]);
                    field += sin(distance * (29.0 + float(i) * 2.4) - t * (2.1 + float(i) * 0.16));
                }
                float nodes = abs(field / 4.0);
                float envelope = exp(-abs(p.y) * 2.2) * smoothstep(1.28, 0.18, abs(p.x));
                ink += smoothstep(0.76, 0.98, nodes) * envelope;
                ink += smoothstep(0.035, 0.0, abs(nodes - 0.08)) * envelope * 0.34;
            } else if (u.mode == 15) {
                // EVENT HORIZON — matter bends around an offset singularity,
                // forming a precessing accretion disk and gravitational arcs.
                float2 center = float2(0.08 * sin(t * 0.31), 0.025 * cos(t * 0.27));
                float2 q = p - center;
                float radius = length(q);
                float angle = atan2(q.y, q.x);
                float disk = abs(q.y * 3.4 + 0.07 * sin(angle * 3.0 - t * 0.8));
                float accretion = smoothstep(0.095, 0.012, disk) * smoothstep(0.72, 0.16, radius);
                float lens = smoothstep(0.018, 0.0, abs(radius - 0.24 - 0.018 * sin(angle * 2.0 + t * 0.5)));
                float photon = smoothstep(0.012, 0.0, abs(radius - 0.115));
                ink += accretion * 0.78 + lens * 0.72 + photon;
            } else if (u.mode == 16) {
                // FILAMENT BRAID — three luminous strings exchange depth while
                // smaller sparks transfer energy between them.
                for (uint i = 0; i < 3; ++i) {
                    float phase = float(i) * 2.09439;
                    float y = 0.16 * sin(p.x * 4.5 + t * 0.9 + phase)
                            + 0.045 * sin(p.x * 11.0 - t * 1.3 + phase);
                    float width = 0.012 + 0.006 * (0.5 + 0.5 * sin(p.x * 3.0 + phase));
                    ink += smoothstep(width * 2.2, width, abs(p.y - y)) * (0.46 + float(i) * 0.18);
                }
                for (uint i = 0; i < 9; ++i) {
                    float q = float(i) / 9.0;
                    float x = -0.82 + fract(q + t * 0.075) * 1.64;
                    float y = 0.16 * sin(x * 4.5 + t * 0.9 + q * 6.28318);
                    ink += particle(p, float2(x, y), 0.016) * 0.72;
                }
            } else if (u.mode == 17) {
                // CAUSTIC LENS — refracted wave fronts fold into bright cusps,
                // like light moving through a slowly rotating glass volume.
                float2 q = p;
                float warp = fbm(q * 2.1 + float2(t * 0.08, -t * 0.06));
                q += float2(sin(q.y * 5.0 + t * 0.42), cos(q.x * 4.2 - t * 0.38)) * 0.09;
                float c1 = abs(sin((length(q - float2(-0.32, 0.0)) + warp * 0.16) * 24.0 - t * 1.25));
                float c2 = abs(sin((length(q - float2(0.38, 0.04)) - warp * 0.12) * 27.0 - t * 1.08));
                float cusp = min(c1, c2);
                ink += smoothstep(0.085, 0.008, cusp) * exp(-abs(p.y) * 1.8);
            } else if (u.mode == 18) {
                // CRYSTALLINE — a rotating polar crystal fractures and heals;
                // radial facets catch energy at different phases.
                float2 q = p;
                float angle = atan2(q.y, q.x) + t * 0.12;
                float radius = length(q);
                float sectors = 9.0;
                float folded = abs(fract(angle / 6.28318 * sectors + 0.5) - 0.5);
                float facet = abs(radius - (0.19 + folded * 0.24 + 0.025 * sin(t + angle * 3.0)));
                float spokes = abs(sin(angle * sectors * 0.5));
                ink += smoothstep(0.026, 0.004, facet) * 0.86;
                ink += smoothstep(0.035, 0.004, spokes) * smoothstep(0.54, 0.08, radius) * 0.32;
                ink += ring(sdHex(q, 0.095 + 0.01 * sin(t * 0.8)), 0.009) * 0.72;
            } else if (u.mode == 19) {
                // PLASMA — multi-octave turbulent energy condenses into hot
                // filaments and then dissolves back into a continuous field.
                float2 q = p * 1.35;
                float n = fbm(q * 2.2 + float2(t * 0.11, -t * 0.07));
                float m = fbm(q * 3.7 + float2(-t * 0.09, t * 0.13) + n * 1.6);
                float electric = abs(sin((n * 0.65 + m * 0.72 + q.x * 0.18) * 17.0 - t * 1.1));
                float envelope = exp(-abs(p.y) * 1.18) * smoothstep(1.22, 0.20, abs(p.x));
                float body = smoothstep(0.34, 0.74, n + m * 0.52) * envelope;
                float filaments = smoothstep(0.16, 0.018, electric) * smoothstep(0.18, 0.72, m);
                float corona = smoothstep(0.24, 0.68, n * 0.62 + m * 0.58) * envelope;
                ink += body * 0.72 + filaments * envelope * 1.18 + corona * 0.24;
            } else if (u.mode == 20) {
                // VOICE MEMBRANE — the full notch becomes a resonant surface.
                // Signal level changes displacement, harmonic complexity, and
                // the radius of the surrounding corona.
                float voice = saturate((u.intensity - 0.20) / 1.60);
                float x = p.x;
                float carrier = sin(x * 8.0 - t * 3.0);
                float harmonic = sin(x * 17.0 + t * 4.4) * 0.42;
                float breath = sin(x * 3.2 - t * 1.1) * 0.34;
                float y = (carrier + harmonic + breath) * (0.018 + voice * 0.105);
                float distance = abs(p.y - y);
                float core = smoothstep(0.018, 0.002, distance);
                float nearGlow = 0.020 / (0.018 + distance * 4.2);
                float farGlow = 0.010 / (0.028 + distance * 1.4);
                float envelope = smoothstep(1.32, 0.24, abs(x));
                ink += (core * 1.25 + nearGlow + farGlow * voice) * envelope;
            } else if (u.mode == 21) {
                // AURORA BLOOM — layered, domain-warped light curtains breathe
                // through the entire surface instead of tracing one line.
                float voice = saturate((u.intensity - 0.20) / 1.60);
                float2 q = p;
                float warp = fbm(float2(q.x * 1.8 + t * 0.10, q.y * 3.0 - t * 0.06));
                for (uint i = 0; i < 4; ++i) {
                    float fi = float(i);
                    float y = -0.18 + fi * 0.12
                        + sin(q.x * (2.4 + fi * 0.42) + t * (0.52 + fi * 0.12)) * (0.07 + voice * 0.045)
                        + (warp - 0.5) * 0.15;
                    float d = abs(q.y - y);
                    ink += (0.012 / (0.018 + d * 2.8)) * (0.72 + voice * 0.72);
                }
                ink *= smoothstep(1.34, 0.20, abs(q.x));
            } else if (u.mode == 22) {
                // SPECTRAL RIBBON — three voices cross, align, and separate.
                float voice = saturate((u.intensity - 0.20) / 1.60);
                for (uint i = 0; i < 3; ++i) {
                    float fi = float(i);
                    float phase = fi * 2.09439;
                    float y = sin(p.x * (4.2 + fi) - t * (1.1 + fi * 0.18) + phase)
                        * (0.075 + voice * 0.055);
                    y += sin(p.x * 11.0 + t * 1.7 - phase) * 0.022 * voice;
                    float d = abs(p.y - y);
                    ink += smoothstep(0.026, 0.004, d) * 0.82;
                    ink += 0.012 / (0.025 + d * 4.0);
                }
                ink *= smoothstep(1.30, 0.22, abs(p.x));
            } else if (u.mode == 23) {
                // CHROMATIC SHOCKWAVE — a spoken onset launches multiple
                // elastic rings which overtake and interfere with one another.
                float voice = saturate((u.intensity - 0.20) / 1.60);
                float2 q = p * float2(0.66, 1.0);
                float radius = length(q);
                for (uint i = 0; i < 5; ++i) {
                    float cycle = fract(t * (0.20 + voice * 0.09) - float(i) * 0.19);
                    float target = mix(0.04, 0.72, cycle);
                    float d = abs(radius - target);
                    ink += smoothstep(0.028, 0.004, d) * pow(1.0 - cycle, 1.4);
                    ink += 0.006 * (1.0 - cycle) / (0.025 + d * 3.0);
                }
            } else if (u.mode == 24) {
                // PARTICLE HALO — signal energy recruits more particles into a
                // breathing orbital field while bright packets travel outward.
                float voice = saturate((u.intensity - 0.20) / 1.60);
                for (uint i = 0; i < 48; ++i) {
                    float fi = float(i);
                    float q = fi / 48.0;
                    float angle = q * 6.28318 + t * (0.24 + hash21(float2(fi, 2.0)) * 0.36);
                    float radius = 0.12 + q * (0.28 + voice * 0.17)
                        + sin(t * 0.9 + fi * 1.7) * 0.018;
                    float2 center = float2(cos(angle), sin(angle)) * radius;
                    center.x *= 1.65;
                    float size = 0.006 + hash21(float2(fi, 8.0)) * 0.012 + voice * 0.004;
                    ink += particle(p, center, size) * (0.35 + voice * 0.75);
                    ink += 0.0025 / (0.016 + length(p - center) * 5.0);
                }
            } else if (u.mode == 25) {
                // LIQUID NEON — several soft bodies repeatedly merge into one
                // luminous thought and divide back into independent agents.
                float voice = saturate((u.intensity - 0.20) / 1.60);
                float merge = 0.5 - 0.5 * cos(t * (0.72 + voice * 0.32));
                float separation = mix(0.48, 0.04, smoothstep(0.08, 0.92, merge));
                float d1 = sdCircle(p - float2(-separation, 0.035 * sin(t)), 0.105 + voice * 0.018);
                float d2 = sdCircle(p - float2(separation, -0.035 * sin(t)), 0.105 + voice * 0.018);
                float d3 = sdCircle(p - float2(0.0, 0.16 * cos(t * 0.7) * (1.0 - merge)), 0.072);
                float liquid = -log(exp(-13.0 * d1) + exp(-13.0 * d2) + exp(-13.0 * d3)) / 13.0;
                ink += ring(liquid, 0.012) * 1.15;
                ink += 0.018 / (0.028 + abs(liquid) * 5.4);
                ink += smoothstep(0.018, -0.08, liquid) * 0.16;
            } else if (u.mode == 26) {
                // GLASS VOICE ORB — a volumetric vocal presence. Quiet signal
                // breathes at the center; speech drives refraction, internal
                // filaments, a chromatic rim, and a soft atmospheric corona.
                float voice = saturate((u.intensity - 0.20) / 1.60);
                float2 q = p * float2(0.78, 1.0);
                float radius = length(q);
                float angle = atan2(q.y, q.x);
                float sphere = radius - (0.205 + voice * 0.028 + sin(t * 1.35) * 0.006);
                float refract = fbm(q * 5.2 + float2(t * 0.16, -t * 0.11));
                float innerWave = sin(angle * 5.0 + refract * 7.0 - t * 2.1);
                float inner = smoothstep(0.62, 0.04, radius)
                    * smoothstep(0.82, 0.98, abs(innerWave)) * (0.24 + voice * 0.86);
                float rim = smoothstep(0.030, 0.002, abs(sphere));
                float glass = 0.018 / (0.030 + abs(sphere) * 4.4);
                float caustic = smoothstep(0.055, 0.006,
                    abs(q.y + sin(q.x * 12.0 + t * 2.7 + refract * 3.0) * 0.045))
                    * smoothstep(0.22, 0.03, radius);
                float corona = 0.009 * (0.45 + voice) / (0.035 + abs(sphere) * 1.25);
                ink += rim * 1.2 + glass + inner + caustic * voice + corona;
            } else if (u.mode == 27) {
                // NEBULA CORE — voice condenses a gaseous field into a bright
                // nucleus. The field remains alive while idle and develops
                // turbulent petals and orbiting sparks as amplitude rises.
                float voice = saturate((u.intensity - 0.20) / 1.60);
                float2 q = p * float2(0.78, 1.0);
                float radius = length(q);
                float angle = atan2(q.y, q.x);
                float warpA = fbm(q * (3.1 + voice) + float2(t * 0.10, -t * 0.08));
                float warpB = fbm(q * 6.0 + float2(-t * 0.14, t * 0.12) + warpA * 2.0);
                float petals = sin(angle * (4.0 + floor(voice * 3.0)) + warpB * 5.0 - t * 0.9);
                float cloud = smoothstep(0.48 + voice * 0.09,
                                         0.07,
                                         radius + (warpA - 0.5) * 0.20 + petals * 0.028);
                float nucleus = 0.020 / (0.020 + radius * radius * 22.0);
                float filaments = smoothstep(0.90, 0.995, abs(sin((warpA + warpB) * 16.0 - t)))
                    * smoothstep(0.48, 0.08, radius) * (0.25 + voice);
                ink += cloud * (0.22 + voice * 0.48) + nucleus + filaments;
                for (uint i = 0; i < 18; ++i) {
                    float fi = float(i);
                    float orbit = fi / 18.0 * 6.28318 + t * (0.16 + voice * 0.22);
                    float orbitRadius = 0.16 + hash21(float2(fi, 3.0)) * (0.18 + voice * 0.10);
                    float2 spark = float2(cos(orbit), sin(orbit)) * orbitRadius;
                    spark.x *= 1.28;
                    ink += particle(q, spark, 0.004 + voice * 0.004) * (0.16 + voice * 0.62);
                }
            } else if (u.mode == 28) {
                // SONIC APERTURE — a living iris turns speech into geometry.
                // Calm input is a nearly closed lens; stronger signal opens
                // the blades and emits short-lived harmonics through the notch.
                float voice = saturate((u.intensity - 0.20) / 1.60);
                float2 q = p * float2(0.78, 1.0);
                float radius = length(q);
                float angle = atan2(q.y, q.x);
                float blades = 7.0;
                float folded = abs(fract(angle / 6.28318 * blades + t * 0.035) - 0.5);
                float apertureRadius = 0.055 + voice * 0.105;
                float bladeEdge = abs(radius - apertureRadius - folded * (0.20 - voice * 0.055));
                float iris = smoothstep(0.025, 0.003, bladeEdge) * smoothstep(0.42, 0.05, radius);
                float pupil = smoothstep(apertureRadius + 0.018, apertureRadius - 0.012, radius);
                float diffraction = abs(sin(radius * (48.0 + voice * 24.0) - t * 2.8));
                float rings = smoothstep(0.93, 0.995, diffraction)
                    * smoothstep(0.58, apertureRadius, radius) * voice;
                float beam = smoothstep(0.024, 0.002,
                    abs(q.y + sin(q.x * 8.0 - t * 2.2) * 0.018 * voice))
                    * smoothstep(0.78, 0.18, abs(q.x)) * voice;
                ink += iris * 0.95 + pupil * 0.18 + rings * 0.54 + beam * 0.46;
            } else if (u.mode == 29) {
                // PLAN CONSTELLATION — candidate steps appear as independent
                // observations, connect into possible routes, then a coherent
                // executable path gains energy and becomes dominant.
                float voice = saturate((u.intensity - 0.20) / 1.60);
                float cycle = fract(t * 0.105);
                float routeReveal = smoothstep(0.16, 0.70, cycle);
                float2 nodes[9] = {
                    float2(-0.72, 0.02), float2(-0.49, -0.16), float2(-0.45, 0.17),
                    float2(-0.18, -0.06), float2(0.02, 0.17), float2(0.18, -0.16),
                    float2(0.42, 0.04), float2(0.64, -0.13), float2(0.72, 0.15)
                };
                for (uint i = 0; i < 9; ++i) {
                    float arrival = smoothstep(float(i) * 0.055, float(i) * 0.055 + 0.16, cycle);
                    float pulse = 0.72 + 0.28 * sin(t * 1.7 + float(i));
                    ink += particle(p, nodes[i], 0.010 + voice * 0.003) * arrival * pulse;
                }
                uint route[6] = { 0, 2, 3, 4, 6, 8 };
                for (uint i = 0; i < 5; ++i) {
                    float edgePhase = smoothstep(float(i) * 0.13, float(i) * 0.13 + 0.25, routeReveal);
                    float d = sdSegment(p, nodes[route[i]], nodes[route[i + 1]]);
                    ink += smoothstep(0.012, 0.002, d) * edgePhase * (0.48 + voice * 0.40);
                    float travel = fract(t * 0.32 - float(i) * 0.12);
                    float2 packet = mix(nodes[route[i]], nodes[route[i + 1]], travel);
                    ink += particle(p, packet, 0.008) * edgePhase;
                }
                // Subdued alternate routes remain visible as real options.
                ink += smoothstep(0.008, 0.002, sdSegment(p, nodes[0], nodes[1])) * 0.16;
                ink += smoothstep(0.008, 0.002, sdSegment(p, nodes[3], nodes[5])) * 0.16;
                ink += smoothstep(0.008, 0.002, sdSegment(p, nodes[6], nodes[7])) * 0.16;
            } else if (u.mode == 30) {
                // REPAIR SEAM — a broken signal is explicit. A diagnostic head
                // crosses the fracture, pulls particles into the missing span,
                // and leaves one stronger continuous line behind it.
                float voice = saturate((u.intensity - 0.20) / 1.60);
                float cycle = fract(t * 0.14);
                float head = mix(-0.86, 0.86, smoothstep(0.06, 0.94, cycle));
                float fracture = sin(p.x * 9.0 + sin(p.x * 23.0) * 0.36) * 0.046;
                float lineDistance = abs(p.y - fracture);
                float gapMask = step(-0.17, p.x) * (1.0 - step(0.28, p.x));
                float brokenMask = 1.0 - gapMask;
                float repaired = step(p.x, head);
                float seam = smoothstep(0.014, 0.002, lineDistance);
                ink += seam * max(brokenMask, repaired) * (0.55 + repaired * 0.55);
                float2 repairHead = float2(head, sin(head * 9.0 + sin(head * 23.0) * 0.36) * 0.046);
                ink += particle(p, repairHead, 0.024 + voice * 0.006) * 1.30;
                ink += 0.012 / (0.026 + length(p - repairHead) * 2.8);
                for (uint i = 0; i < 22; ++i) {
                    float fi = float(i);
                    float lag = hash21(float2(fi, 4.0)) * 0.22;
                    float x = head + lag + hash21(float2(fi, 9.0)) * 0.20;
                    float targetY = sin(x * 9.0 + sin(x * 23.0) * 0.36) * 0.046;
                    float y = targetY + sin(t * 2.2 + fi) * (0.025 + lag * 0.45);
                    ink += particle(p, float2(x, y), 0.004 + voice * 0.003)
                        * smoothstep(0.30, 0.0, x - head) * 0.74;
                }
            } else if (u.mode == 31) {
                // DECISION BIFURCATION — one intent opens into three viable
                // routes. Evidence accumulates visibly; one path strengthens
                // while the alternatives remain legible but subordinate.
                float voice = saturate((u.intensity - 0.20) / 1.60);
                float choose = smoothstep(0.10, 0.90, 0.5 - 0.5 * cos(t * 0.38));
                float trunk = sdSegment(p, float2(-0.82, 0.0), float2(-0.18, 0.0));
                ink += smoothstep(0.016, 0.002, trunk);
                float2 fork = float2(-0.18, 0.0);
                float2 ends[3] = { float2(0.78, -0.22), float2(0.78, 0.0), float2(0.78, 0.22) };
                for (uint i = 0; i < 3; ++i) {
                    float d = sdSegment(p, fork, ends[i]);
                    float weight = i == 1 ? (0.62 + choose * 0.62) : (0.42 - choose * 0.18);
                    ink += smoothstep(0.014 + (i == 1 ? voice * 0.004 : 0.0), 0.002, d) * weight;
                    float packet = fract(t * (0.20 + float(i) * 0.025) - float(i) * 0.21);
                    ink += particle(p, mix(fork, ends[i], packet), 0.007 + (i == 1 ? choose * 0.007 : 0.0)) * weight;
                }
                ink += particle(p, fork, 0.018) * (0.72 + voice * 0.34);
                ink += particle(p, ends[1], 0.018 + choose * 0.009) * choose;
            } else if (u.mode == 32) {
                // VERIFICATION LATTICE — noisy evidence fragments progressively
                // quantize into a stable proof structure, then receive a final
                // scanning lock before the cycle releases.
                float voice = saturate((u.intensity - 0.20) / 1.60);
                float cycle = fract(t * 0.115);
                float order = smoothstep(0.12, 0.72, cycle);
                float scanX = mix(-0.84, 0.84, smoothstep(0.62, 0.92, cycle));
                for (uint i = 0; i < 35; ++i) {
                    float fi = float(i);
                    float row = floor(fi / 7.0);
                    float col = fmod(fi, 7.0);
                    float2 target = float2(-0.66 + col * 0.22, -0.22 + row * 0.11);
                    float2 chaos = float2(hash21(float2(fi, 1.0)), hash21(float2(fi, 7.0))) * 2.0 - 1.0;
                    chaos *= float2(0.82, 0.34);
                    float2 center = mix(chaos, target, order);
                    float confirmed = smoothstep(center.x - 0.12, center.x + 0.02, scanX);
                    ink += particle(p, center, 0.005 + confirmed * 0.004 + voice * 0.002)
                        * (0.34 + confirmed * 0.72);
                }
                float scanner = smoothstep(0.018, 0.002, abs(p.x - scanX))
                    * smoothstep(0.34, 0.0, abs(p.y));
                ink += scanner * smoothstep(0.56, 0.72, cycle);
                float boundary = sdBox(p, float2(0.76, 0.29));
                ink += ring(boundary, 0.009) * smoothstep(0.74, 0.94, cycle) * 0.82;
            }

            ink *= reveal;
            ink = 1.0 - exp(-ink * mix(1.35, 1.72, compactness));
            float3 color = float3(ink);
            if (u.mode >= 20 && u.mode <= 32) {
                float chromaPhase = p.x * 0.16 + p.y * 0.22 + t * 0.055;
                if (u.mode == 21) chromaPhase += fbm(p * 1.8 + t * 0.03) * 0.34;
                if (u.mode == 23) chromaPhase += length(p) * 0.28;
                if (u.mode == 24) chromaPhase += atan2(p.y, p.x) / 6.28318;
                if (u.mode == 26) chromaPhase += atan2(p.y, p.x) / 6.28318 + length(p) * 0.24;
                if (u.mode == 27) chromaPhase += fbm(p * 2.4 + t * 0.04) * 0.52;
                if (u.mode == 28) chromaPhase += atan2(p.y, p.x) / 6.28318 * 0.72;
                if (u.mode == 29) chromaPhase += p.x * 0.18;
                if (u.mode == 30) chromaPhase += p.x * 0.42;
                if (u.mode == 31) chromaPhase += p.y * 0.44;
                if (u.mode == 32) chromaPhase += p.x * 0.22 + p.y * 0.18;
                color = spectralPalette(chromaPhase) * ink;
                color += spectralPalette(chromaPhase + 0.12) * pow(ink, 3.0) * 0.36;
            }
            return float4(color, ink);
        }
        """#
    }
}
