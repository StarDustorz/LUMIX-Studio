// 继承 macos/Album.swift 的网格解码算法，独立于旧版 C 接口。
import CoreImage
import Foundation

func failure(_ text: String) -> NSError {
    NSError(domain: "LumixStudio", code: 1, userInfo: [NSLocalizedDescriptionKey: text])
}
final class ColorCube {
    let size: Int
    let data: Data
    let minimum: SIMD3<Float>
    let maximum: SIMD3<Float>

    init(size: Int, data: Data, minimum: SIMD3<Float> = .zero, maximum: SIMD3<Float> = SIMD3(repeating: 1)) {
        self.size = size
        self.data = data
        self.minimum = minimum
        self.maximum = maximum
    }

    func apply(to image: CIImage) -> CIImage {
        var input = image
        if minimum != .zero || maximum != SIMD3(repeating: 1) {
            let scale = SIMD3<Float>(repeating: 1) / (maximum - minimum)
            let offset = -minimum * scale
            input = image.applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: CGFloat(scale.x), y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: 0, y: CGFloat(scale.y), z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: CGFloat(scale.z), w: 0),
                "inputBiasVector": CIVector(x: CGFloat(offset.x), y: CGFloat(offset.y), z: CGFloat(offset.z), w: 0)
            ])
        }
        return input.applyingFilter("CIColorCube", parameters: ["inputCubeDimension": size, "inputCubeData": data])
    }
}

// 会话中的 LUT 快照不可变，可在预览和导出间复用色彩网格。
private let cubes: NSCache<NSString, ColorCube> = {
    let cache = NSCache<NSString, ColorCube>()
    cache.totalCostLimit = 64 * 1024 * 1024
    return cache
}()

func rememberCube(_ cube:ColorCube,at url:URL) {
    guard let key=try? fileKey(url) else {return}
    cubes.setObject(cube,forKey:key as NSString,cost:cube.data.count)
}
func colorCube(_ url: URL) throws -> ColorCube {
    let key = try fileKey(url) as NSString
    if let cached = cubes.object(forKey: key) { return cached }
    let cube:ColorCube
    switch url.pathExtension.lowercased() {
    case "lumixtexture": cube=try CameraTexture.load(url).cube
    case "cube": cube=try readCube(url)
    case "vlt": cube=try readVLT(url)
    default: cube=try readS5L(url)
    }
    cubes.setObject(cube, forKey: key, cost: cube.data.count)
    return cube
}

// VARICAM 3DLUT 1.0 使用 R 变化最快的 17³ 网格，输出为 12 位整数。
private func readVLT(_ url:URL) throws ->ColorCube {
    let values=try vltChannels(Data(contentsOf:url))
    let rgba=values.map{Float($0)/4095}
    return ColorCube(size:17,data:rgba.withUnsafeBytes {Data($0)})
}

func vltChannels(_ data:Data)throws->[UInt16] {
    guard let source=String(data:data,encoding:.utf8) else {throw failure("VLT 文本编码无效")}
    let lines=source.drop(while:{$0=="\u{FEFF}"}).split(whereSeparator:\.isNewline)
    let invalid=failure("无效的 Panasonic VLT 网格")
    guard lines.first?.trimmingCharacters(in:.whitespaces).lowercased()=="# panasonic vlt file version 1.0" else {throw invalid}
    var header=false
    var rgba=[UInt16]()
    rgba.reserveCapacity(4913*4)
    for line in lines {
        let fields=line.prefix(while:{$0 != "#"}).split(whereSeparator:\.isWhitespace)
        if fields.isEmpty {continue}
        if !header {
            guard fields==["LUT_3D_SIZE","17"] else {throw invalid}
            header=true
            continue
        }
        guard fields.count==3,rgba.count<4913*4 else {throw invalid}
        for field in fields {
            guard let value=UInt16(field),value<=4095 else {throw invalid}
            rgba.append(value)
        }
        rgba.append(4095)
    }
    guard rgba.count==4913*4 else {throw invalid}
    return rgba
}

private func readCube(_ url: URL) throws -> ColorCube {
    try decodeCube(Data(contentsOf:url))
}

func decodeCube(_ data:Data)throws->ColorCube {
    let (size,rgba,minimum,maximum)=try cubeComponents(data,as:Float.self)
    return ColorCube(size:size,data:rgba.withUnsafeBytes {Data($0)},minimum:minimum,maximum:maximum)
}

// Core Image 使用 Float。烘焙需要在量化到 8 bit 前保留原始小数的双精度。
func cubeComponents<T:SIMDScalar & BinaryFloatingPoint & LosslessStringConvertible>(_ data:Data,as:T.Type)throws->(Int,[T],SIMD3<T>,SIMD3<T>) {
    guard let source=String(data:data,encoding:.utf8) else {throw failure("CUBE 文本编码无效")}
    var size = 0
    var minimum = SIMD3<T>.zero
    var maximum = SIMD3<T>(repeating: 1)
    var rgba = [T]()

    func rgb(_ fields: ArraySlice<Substring>) throws -> SIMD3<T> {
        let values = fields.compactMap { T(String($0)) }
        guard fields.count == 3, values.count == 3, values.allSatisfy({ $0.isFinite }) else {
            throw failure("无效的 .cube RGB 数据")
        }
        return SIMD3(values[0], values[1], values[2])
    }

    // 数值行直接从 UTF-8 切出三段，不为每个采样点构建字符数组。非标准空白和元数据沿用原解析。
    let bytes=Array(source.utf8)
    var cursor=bytes.starts(with:[0xef,0xbb,0xbf]) ? 3:0
    while cursor<bytes.count {
        let start=cursor
        while cursor<bytes.count && bytes[cursor] != 10 && bytes[cursor] != 13 {cursor+=1}
        let end=cursor
        cursor+=1
        var k=start
        while k<end && (bytes[k]==32 || bytes[k]==9) {k+=1}
        if k==end || bytes[k]==35 {continue}
        if size>0 && rgba.count<size*size*size*4 && (bytes[k]==43 || bytes[k]==45 || bytes[k]==46 || (48...57).contains(bytes[k])) {
            var value=SIMD3<T>.zero
            var channels=0
            while channels<3 && k<end {
                let left=k
                while k<end && bytes[k] != 32 && bytes[k] != 9 && bytes[k] != 35 {k+=1}
                guard k>left,let number=T(String(decoding:bytes[left..<k],as:UTF8.self)),number.isFinite else {break}
                value[channels]=number
                channels+=1
                while k<end && (bytes[k]==32 || bytes[k]==9) {k+=1}
            }
            if channels==3 && (k==end || bytes[k]==35) {
                rgba.append(value.x);rgba.append(value.y);rgba.append(value.z);rgba.append(1)
                continue
            }
        }
        let line=String(decoding:bytes[start..<end],as:UTF8.self)
        let fields = line.prefix(while: { $0 != "#" }).split(whereSeparator: \.isWhitespace)
        guard let keyword = fields.first else { continue }
        switch keyword {
        case "TITLE": continue
        case "LUT_3D_SIZE":
            guard fields.count == 2, let dimension = Int(fields[1]), (2...128).contains(dimension), size == 0 else {
                throw failure("无效的 .cube 3D 网格")
            }
            size = dimension
            rgba.reserveCapacity(size * size * size * 4)
        case "DOMAIN_MIN":
            minimum = try rgb(fields.dropFirst())
        case "DOMAIN_MAX":
            maximum = try rgb(fields.dropFirst())
        default:
            guard size > 0, rgba.count < size * size * size * 4 else {
                throw failure(".cube 数据与 3D 网格不匹配")
            }
            let value = try rgb(fields[...])
            rgba.append(contentsOf: [value.x, value.y, value.z, 1])
        }
    }
    guard size > 0, rgba.count == size * size * size * 4 else {
        throw failure(".cube 数据与 3D 网格不匹配")
    }
    for channel in 0..<3 {
        let range = maximum[channel] - minimum[channel]
        guard range > 0, range.isFinite, (1 / range).isFinite, (minimum[channel] / range).isFinite else {
            throw failure("无效的 .cube 输入范围")
        }
    }
    return (size,rgba,minimum,maximum)
}

// S5L 的 JPEG 块是全范围 BT.601，Y 是变化最快的轴，末端网格节点为 255。
private func readS5L(_ url: URL) throws -> ColorCube {
    let bytes = [UInt8](try Slot.checkedData(url))
    let size: Int
    switch bytes.count {
    case 22660: size = 17
    case 146756: size = 33
    default: throw failure("不支持的 S5L 网格")
    }
    guard bytes.prefix(4).elementsEqual([83,53,76,49]) else { throw failure("无效的 S5L 文件") }
    let step = 256 / (size - 1)
    let nodes = stride(from: 3008, to: bytes.count, by: 4).map {
        SIMD3<Float>(Float(bytes[$0]), Float(bytes[$0+1])-128, Float(bytes[$0+2])-128)
    }
    func coordinate(_ input: Float) -> (Int, Float) {
        let v = min(255, max(0, input))
        let i = min(size - 2, Int(v) / step)
        return (i, (v - Float(i * step)) / Float(min((i+1)*step,255) - i*step))
    }
    var rgba = [Float]()
    rgba.reserveCapacity(65*65*65*4)
    for b in 0..<65 {
        for g in 0..<65 {
            for r in 0..<65 {
                let red = Float(r)*255/64, green = Float(g)*255/64, blue = Float(b)*255/64
                let (y, fy) = coordinate(0.299*red + 0.587*green + 0.114*blue)
                let (u, fu) = coordinate(128 - 0.168736*red - 0.331264*green + 0.5*blue)
                let (v, fv) = coordinate(128 + 0.5*red - 0.418688*green - 0.081312*blue)
                func plane(_ offset: Int) -> SIMD3<Float> {
                    let i = ((v+offset)*size + u)*size + y
                    let a = nodes[i] + (nodes[i+1]-nodes[i])*fy
                    let c = nodes[i+size] + (nodes[i+size+1]-nodes[i+size])*fy
                    return a + (c-a)*fu
                }
                let lo = plane(0)
                let value = lo + (plane(1)-lo)*fv
                let rgb = SIMD3<Float>(value.x+1.402*value.z,
                    value.x-0.344136*value.y-0.714136*value.z, value.x+1.772*value.y) / 255
                rgba.append(min(1,max(0,rgb.x))); rgba.append(min(1,max(0,rgb.y)))
                rgba.append(min(1,max(0,rgb.z))); rgba.append(1)
            }
        }
    }
    return ColorCube(size: 65, data: rgba.withUnsafeBytes { Data($0) })
}
