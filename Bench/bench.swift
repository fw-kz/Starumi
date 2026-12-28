import Metal
import Foundation
struct Pass: Decodable { let desc: String; let ins: [String]; let out: String; let w: Int; let h: Int; let comp: Int; let msl: String }
struct Chain: Decodable { let w: Int; let h: Int; let passes: [Pass] }
let dev = MTLCreateSystemDefaultDevice()!
print("GPU: \(dev.name)")
let q = dev.makeCommandQueue()!
let vs = try dev.makeLibrary(source: """
#include <metal_stdlib>
using namespace metal;
struct O { float4 p [[position]]; float2 P [[user(locn0)]]; };
vertex O v(uint i [[vertex_id]]) { float2 a = float2((i << 1) & 2, i & 2); O o; o.p = float4(a * float2(2, -2) + float2(-1, 1), 0, 1); o.P = a; return o; }
""", options: nil).makeFunction(name: "v")!
let sd = MTLSamplerDescriptor(); sd.minFilter = .linear; sd.magFilter = .linear
let smp = dev.makeSamplerState(descriptor: sd)!
func tex(_ f: MTLPixelFormat, _ w: Int, _ h: Int, shared: Bool = false) -> MTLTexture {
  let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: w, height: h, mipmapped: false)
  d.usage = [.shaderRead, .renderTarget]; d.storageMode = shared ? .shared : .private
  return dev.makeTexture(descriptor: d)!
}
final class Run {
  let c: Chain; let name: String; var pipes: [MTLRenderPipelineState] = []; var t: [String: MTLTexture] = [:]; var ms: [Double] = []; var each: [Double]
  init(_ dir: String, _ name: String) throws {
    self.name = name
    c = try JSONDecoder().decode(Chain.self, from: Data(contentsOf: URL(fileURLWithPath: "\(dir)/\(name).json")))
    each = Array(repeating: 0, count: c.passes.count)
    for (n, f, w, h, b) in [("LUMA0", MTLPixelFormat.r8Unorm, c.w, c.h, 1), ("CHROMA0", .rg8Unorm, c.w / 2, c.h / 2, 2)] {
      let x = tex(f, w, h, shared: true)
      let d = try Data(contentsOf: URL(fileURLWithPath: "\(dir)/\(n)-\(name.split(separator: "-")[0]).raw"))
      d.withUnsafeBytes { x.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: w * b) }
      t[n] = x
    }
    for (i, p) in c.passes.enumerated() {
      let last = i == c.passes.count - 1
      let f: MTLPixelFormat = last ? .rgba8Unorm : p.comp == 1 ? .r16Float : p.comp == 2 ? .rg16Float : .rgba16Float
      let d = MTLRenderPipelineDescriptor(); d.vertexFunction = vs
      let o = MTLCompileOptions(); o.fastMathEnabled = true
      do { d.fragmentFunction = try dev.makeLibrary(source: p.msl, options: o).makeFunction(name: "fmain")! } catch { print(name, p.desc, error); throw error }
      d.colorAttachments[0].pixelFormat = f
      pipes.append(try dev.makeRenderPipelineState(descriptor: d))
      t[p.out] = tex(f, p.w, p.h, shared: last)
    }
  }
  func encode(_ i: Int, _ b: MTLCommandBuffer) {
    let p = c.passes[i], r = MTLRenderPassDescriptor()
    r.colorAttachments[0].texture = t[p.out]; r.colorAttachments[0].loadAction = .dontCare; r.colorAttachments[0].storeAction = .store
    let e = b.makeRenderCommandEncoder(descriptor: r)!
    e.setRenderPipelineState(pipes[i])
    for (k, n) in p.ins.enumerated() { e.setFragmentTexture(t[n]!, index: k); e.setFragmentSamplerState(smp, index: k) }
    e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3); e.endEncoding()
  }
  func frame(count: Bool) {
    let b = q.makeCommandBuffer()!; for i in c.passes.indices { encode(i, b) }
    b.commit(); b.waitUntilCompleted()
    if count { ms.append((b.gpuEndTime - b.gpuStartTime) * 1000) }
  }
  func parts() { for _ in 0..<8 { for i in c.passes.indices { let b = q.makeCommandBuffer()!; encode(i, b); b.commit(); b.waitUntilCompleted(); each[i] += (b.gpuEndTime - b.gpuStartTime) * 1000 / 8 } } }
  func save(_ out: String) {
    let x = t[c.passes.last!.out]!; var d = Data(count: x.width * x.height * 4)
    d.withUnsafeMutableBytes { x.getBytes($0.baseAddress!, bytesPerRow: x.width * 4, from: MTLRegionMake2D(0, 0, x.width, x.height), mipmapLevel: 0) }
    try! d.write(to: URL(fileURLWithPath: "\(out)/\(name).rgba"))
  }
}
let dir = CommandLine.arguments[1], out = CommandLine.arguments[2]
let names = try FileManager.default.contentsOfDirectory(atPath: dir).filter { $0.hasSuffix(".json") }.map { String($0.dropLast(5)) }
for g in Set(names.map { $0.split(separator: "-")[0] }).sorted() {
  let runs = try names.filter { $0.hasPrefix(g + "-") }.sorted().map { try Run(dir, $0) }
  for _ in 0..<5 { for r in runs { r.frame(count: false) } }
  for _ in 0..<60 { for r in runs { r.frame(count: true) } }
  for r in runs {
    r.save(out); let s = r.ms.sorted(); r.parts()
    print(String(format: "NOTE %@: median %.2f ms, fastest %.2f ms", r.name, s[s.count / 2], s[0]))
    var by: [(String, Double)] = []
    for (p, m) in zip(r.c.passes, r.each) { let k = p.desc; if let i = by.firstIndex(where: { $0.0 == k }) { by[i].1 += m } else { by.append((k, m)) } }
    for (k, m) in by.sorted(by: { $0.1 > $1.1 }).prefix(12) { print(String(format: "   %6.2f ms  %@", m, k)) }
  }
}
