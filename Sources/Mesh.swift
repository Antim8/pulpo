import simd

typealias V2 = SIMD2<Float>
typealias V3 = SIMD3<Float>
typealias V4 = SIMD4<Float>

func mix(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }
/// 0 below `a`, 1 above `b`, smooth in between.
func ramp(_ a: Float, _ b: Float, _ x: Float) -> Float { simd_smoothstep(a, b, x) }

/// Moves `x` towards `target` like a weight on a spring. Starts gently, and overshoots if `damping` is below 1.
/// Stable at any frame rate, because it solves for the end of the step.
func spring<T: SIMD>(_ x: inout T, _ speed: inout T, to target: T, _ stiffness: Float, _ damping: Float, _ dt: Float) where T.Scalar == Float {
    let friction = 1 + 2 * dt * damping * stiffness, pull = dt * stiffness * stiffness, whole = 1 / (friction + dt * pull)
    let next = (friction * x + dt * speed + dt * pull * target) * whole
    speed = (speed + pull * (target - x)) * whole
    x = next
}

/// Same memory layout as `V` in the shader.
struct Vertex {
    var position: V4   // w: 0 = flat colour, 1...2 = skin (lit, tinted, patterned), 3...4 = lit only; the fraction runs around the tube
    var normal: V4     // w: 0...1 along the tube, 1...2 along an arm
    var color: V4
}

/// Everything on screen is built from tubes, balls and stars.
struct Mesh {
    var vertices: [Vertex] = []
    var indices: [UInt32] = []

    mutating func clear() {
        vertices.removeAll(keepingCapacity: true)
        indices.removeAll(keepingCapacity: true)
    }

    mutating func addTube(_ points: [V3], _ radii: [Float], sides: Int, color: V4 = V4(repeating: 1), skin: Bool = false, lit: Bool = false, under: V3? = nil) {
        let start = UInt32(vertices.count), last = points.count - 1
        var side = V3.zero
        for k in 0...last {
            let a = max(k - 1, 0), b = min(k + 1, last)
            let span = points[b] - points[a]
            let length = max(simd_length(span), 1e-4)
            let tangent = length > 1e-4 ? span / length : V3(0, 1, 0)
            if k == 0 { side = under ?? simd_cross(tangent, abs(tangent.z) < 0.9 ? V3(0, 0, 1) : V3(0, 1, 0)) }
            // Carry the previous ring's frame along, so the tube never twists.
            side = simd_normalize(side - tangent * simd_dot(side, tangent) + V3(1e-6, 0, 0))
            let up = simd_cross(tangent, side)
            let slope = (radii[b] - radii[a]) / length
            for j in 0...sides {
                let angle = Float(j) / Float(sides) * 2 * .pi
                let radial = side * cos(angle) + up * sin(angle)
                vertices.append(Vertex(position: V4(points[k] + radial * radii[k], skin || lit ? (skin ? 1 : 3) + 0.999 * Float(j) / Float(sides) : 0),
                                       normal: V4(simd_normalize(radial - tangent * slope), Float(k) / Float(last)), color: color))
            }
        }
        let row = UInt32(sides + 1)
        for k in 0..<UInt32(last) {
            for j in 0..<UInt32(sides) {
                let a = start + k * row + j
                indices += [a, a + 1, a + row, a + 1, a + row + 1, a + row]
            }
        }
    }

    /// A skin tube with a round tip, which reaches one end radius past the last point. The suckers sit on the side `under`.
    mutating func addArm(_ points: [V3], from r0: Float, to r1: Float, under: V3) {
        var p = points
        var r = points.indices.map { mix(r0, r1, pow(Float($0) / Float(points.count - 1), 0.8)) }
        r[0] *= 0.55; r[1] *= 0.85   // starts slim inside the head, so no edge sticks out
        let end = points[points.count - 1]
        let direction = simd_normalize(end - points[points.count - 2] + V3(0, 0, 1e-4))
        for u: Float in [0.45, 0.75, 0.93, 1] {
            p.append(end + direction * r1 * u)
            r.append(r1 * (1 - u * u).squareRoot())
        }
        let start = vertices.count
        addTube(p, r, sides: 12, skin: true, under: under)
        for i in start..<vertices.count { vertices[i].normal.w += 1 }   // tells the shader it is an arm
    }

    /// Adds a transformed copy of another mesh. `tint` multiplies its colours.
    mutating func add(_ other: Mesh, at offset: V3, turn: simd_quatf = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1),
                      scale: V3 = V3(repeating: 1), tint: V4 = V4(repeating: 1)) {
        let start = UInt32(vertices.count)
        let m = simd_float3x3(turn)
        for v in other.vertices {
            let p = V3(v.position.x, v.position.y, v.position.z), n = V3(v.normal.x, v.normal.y, v.normal.z)
            vertices.append(Vertex(position: V4(offset + m * (p * scale), v.position.w),
                                   normal: V4(simd_normalize(m * (n / scale)), v.normal.w), color: v.color * tint))
        }
        for i in other.indices { indices.append(start + i) }
    }

    static func tube(_ points: [V3], _ radius: Float, _ color: V4) -> Mesh {
        var mesh = Mesh()
        mesh.addTube(points, points.map { _ in radius }, sides: 8, color: color)
        return mesh
    }

    /// Unit ball, a tube whose radius follows a half circle.
    static func ball(sides: Int = 16, skin: Bool = false, lit: Bool = false) -> Mesh {
        var mesh = Mesh()
        let angles = (0...sides / 2).map { Float($0) / Float(sides / 2) * .pi }
        mesh.addTube(angles.map { V3(0, -cos($0), 0) }, angles.map { sin($0) }, sides: sides, skin: skin, lit: lit)
        return mesh
    }

    static let ring = tube((0...28).map { let a = Float($0) / 28 * 2 * .pi; return V3(cos(a), sin(a), 0) }, 0.12, V4(repeating: 1))

    /// A flat shape seen from the front, as a fan around its middle.
    static func plate(_ outline: [V2]) -> Mesh {
        var mesh = Mesh()
        mesh.vertices = ([V2.zero] + outline).map { Vertex(position: V4($0.x, $0.y, 0, 0), normal: V4(0, 0, 1, 0), color: V4(repeating: 1)) }
        let count = UInt32(outline.count)
        for k in 0..<count { mesh.indices += [0, k + 1, (k + 1) % count + 1] }
        return mesh
    }

    /// A rectangle from -1 to 1 with round corners.
    static let key = plate((0..<24).map {
        let a = Float($0) / 24 * 2 * .pi, c = cos(a), s = sin(a)
        return V2(copysign(pow(abs(c), 0.4), c), copysign(pow(abs(s), 0.4), s))
    })
    static let heart = plate((0..<28).map {
        let a = Float($0) / 28 * 2 * .pi, s = sin(a)
        return V2(s * s * s, (13 * cos(a) - 5 * cos(2 * a) - 2 * cos(3 * a) - cos(4 * a)) / 16)
    })
    static let bolt = plate([V2(0.35, 1), V2(-0.6, -0.12), V2(-0.08, -0.12), V2(-0.35, -1), V2(0.6, 0.18), V2(0.08, 0.18)])

    static let star: Mesh = {
        var mesh = Mesh()
        let center = Vertex(position: V4(0, 0, 0.3, 0), normal: V4(0, 0, 1, 0), color: V4(repeating: 1))
        mesh.vertices = [center] + (0..<10).map { k in
            let a = Float(k) / 10 * 2 * .pi + .pi / 2, r: Float = k % 2 == 0 ? 1 : 0.5
            return Vertex(position: V4(cos(a) * r, sin(a) * r, 0, 0), normal: V4(0, 0, 1, 0), color: V4(1, 1, 1, 1))
        }
        for k in 0..<UInt32(10) { mesh.indices += [0, k + 1, (k + 1) % 10 + 1] }
        return mesh
    }()

    static let note: Mesh = {
        var mesh = tube([V3(0.8, 0, 0), V3(0.8, 3.2, 0)], 0.22, V4(repeating: 1))
        mesh.add(tube([V3(0.8, 3.2, 0), V3(1.6, 2.5, 0), V3(1.8, 1.6, 0)], 0.28, V4(repeating: 1)), at: .zero)
        mesh.add(ball(), at: .zero, scale: V3(1.05, 0.8, 0.5))
        return mesh
    }()
}
