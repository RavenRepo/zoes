import Foundation

/// Port of `design/dither.js`, line for line, so the same parameters give the same pixels.
public struct Dither: Hashable, Sendable {
    public enum Scene: Hashable, Sendable {
        case field
        case horizon
        case orb
        case glow
    }

    public var scene: Scene
    /// Tones from light to strong, `0xRRGGBBAA`; nil lets the surface show through.
    public var palette: [UInt32?]
    /// Points per cell.
    public var cell: CGFloat
    /// 4 or 8.
    public var bayer: Int
    /// The fade-out band, as fractions of the height; `reversed` fades upward instead.
    public var fade: ClosedRange<Double>
    public var reversed: Bool
    public var seed: Int
    public var gain: Double

    public init(
        _ scene: Scene, palette: [UInt32?], cell: CGFloat = 3, bayer: Int = 4, fade: ClosedRange<Double> = 0.55...1, reversed: Bool = false,
        seed: Int = 7, gain: Double = 1
    ) {
        self.scene = scene
        self.palette = palette
        self.cell = cell
        self.bayer = bayer
        self.fade = fade
        self.reversed = reversed
        self.seed = seed
        self.gain = gain
    }

    public func grid(_ size: CGSize) -> (cols: Int, rows: Int) {
        (Int((size.width / cell).rounded(.up)), Int((size.height / cell).rounded(.up)))
    }

    public func indices(cols: Int, rows: Int) -> [UInt8] {
        let matrix = Self.matrix(bayer)
        let top = palette.count - 1
        let aspect = Double(rows) / Double(cols)
        var out = [UInt8](repeating: 0, count: cols * rows)
        for y in 0..<rows {
            let w = Double(y) / Double(rows)
            let mask = mask(w)
            for x in 0..<cols {
                let u = Double(x) / Double(cols)
                let v = Self.clamp(value(u, w, aspect) * gain) * mask
                let t = v * Double(top)
                let i = t.rounded(.down)
                var index = Int(i) + (t - i > matrix[y % bayer][x % bayer] ? 1 : 0)
                if index > top { index = top }
                out[y * cols + x] = UInt8(index)
            }
        }
        return out
    }

    /// Premultiplied RGBA.
    public func pixels(cols: Int, rows: Int) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: cols * rows * 4)
        for (n, index) in indices(cols: cols, rows: rows).enumerated() {
            guard let rgba = palette[Int(index)] else { continue }
            let a = Double(rgba & 0xff) / 255
            out[n * 4] = UInt8((Double(rgba >> 24 & 0xff) * a).rounded())
            out[n * 4 + 1] = UInt8((Double(rgba >> 16 & 0xff) * a).rounded())
            out[n * 4 + 2] = UInt8((Double(rgba >> 8 & 0xff) * a).rounded())
            out[n * 4 + 3] = UInt8(rgba & 0xff)
        }
        return out
    }

    func mask(_ w: Double) -> Double {
        reversed ? Self.smoothstep(1 - fade.upperBound, 1 - fade.lowerBound, w) : 1 - Self.smoothstep(fade.lowerBound, fade.upperBound, w)
    }

    func value(_ u: Double, _ w: Double, _ a: Double) -> Double {
        let s = seed
        switch scene {
        case .field:
            return 0.78 * Self.gauss(u, w, 0.86, 0.02, 0.46, a) + 0.6 * Self.gauss(u, w, 0.1, -0.06, 0.38, a) + 0.28 * Self.gauss(u, w, 0.45, 0.32, 0.3, a)
                + 0.16 * (1 - w) + 0.2 * (Self.noise(u * 6, w * 6 * a, s) - 0.5)
        case .horizon:
            let sky = 0.42 * (1 - w) + 0.12
            var sun = Self.gauss(u, w, 0.68, 0.34, 0.2, a) * 0.75
            if hypot(u - 0.68, (w - 0.34) * a) < 0.105 { sun = 1 }
            let ridge1 = 0.43 + 0.07 * Self.noise(u * 3.2, 1, s) + 0.03 * Self.noise(u * 11, 2, s)
            let ridge2 = 0.53 + 0.06 * Self.noise(u * 2.4 + 7, 3, s) + 0.025 * Self.noise(u * 14, 4, s)
            var v = max(sky, sun)
            if w > ridge1 { v = 0.62 + 0.18 * Self.noise(u * 20, w * 20, s + 3) }
            if w > ridge2 { v = 0.88 - (w - ridge2) * 0.6 }
            return v
        case .orb:
            return 0.95 * Self.gauss(u, w, 0.5, 0.36, 0.42, a) + 0.35 * Self.gauss(u, w, 0.5, 0.36, 0.8, a)
        case .glow:
            return 1.05 * Self.gauss(u, w, 0.5, 1.02, 0.62, a) + 0.25 * Self.gauss(u, w, 0.5, 1.1, 1.1, a)
        }
    }

    static func matrix(_ n: Int) -> [[Double]] {
        // dither.js writes its order-4 matrix by hand, and it differs from the recursive one.
        var m: [[Int]] = n == 4 ? [[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]] : [[0]]
        var s = m.count
        while s < n {
            var next = [[Int]](repeating: [Int](repeating: 0, count: s * 2), count: s * 2)
            for y in 0..<s * 2 {
                for x in 0..<s * 2 {
                    next[y][x] = m[y % s][x % s] * 4 + [0, 2, 3, 1][(y < s ? 0 : 2) + (x < s ? 0 : 1)]
                }
            }
            m = next
            s *= 2
        }
        return m.map { $0.map { (Double($0) + 0.5) / Double(n * n) } }
    }

    /// JavaScript's integer hash, its double multiply and `| 0` included, so the noise matches the design's.
    static func hash(_ x: Int, _ y: Int, _ s: Int) -> Double {
        func int32(_ d: Double) -> Int32 { Int32(truncatingIfNeeded: Int64(d)) }
        var h = int32(Double(x) * 374_761_393 + Double(y) * 668_265_263 + Double(s) * 2_147_483_647)
        h = int32(Double(h ^ Int32(bitPattern: UInt32(bitPattern: h) >> 13)) * 1_274_126_177)
        return Double(UInt32(bitPattern: h ^ Int32(bitPattern: UInt32(bitPattern: h) >> 16))) / 4_294_967_295
    }

    static func noise(_ x: Double, _ y: Double, _ s: Int) -> Double {
        let xi = x.rounded(.down), yi = y.rounded(.down)
        let xf = x - xi, yf = y - yi
        let u = xf * xf * (3 - 2 * xf), v = yf * yf * (3 - 2 * yf)
        let ix = Int(xi), iy = Int(yi)
        let a = hash(ix, iy, s), b = hash(ix + 1, iy, s), c = hash(ix, iy + 1, s), d = hash(ix + 1, iy + 1, s)
        return a + (b - a) * u + (c - a) * v + (a - b - c + d) * u * v
    }

    static func gauss(_ u: Double, _ w: Double, _ cx: Double, _ cy: Double, _ r: Double, _ aspect: Double) -> Double {
        let dx = u - cx, dy = (w - cy) * aspect
        return exp(-(dx * dx + dy * dy) / (r * r))
    }

    static func smoothstep(_ a: Double, _ b: Double, _ x: Double) -> Double {
        let t = min(1, max(0, (x - a) / (b - a)))
        return t * t * (3 - 2 * t)
    }

    static func clamp(_ v: Double) -> Double { v < 0 ? 0 : v > 1 ? 1 : v }
}
