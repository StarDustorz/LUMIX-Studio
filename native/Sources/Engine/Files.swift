import Foundation
import DiskArbitration
import ImageIO
import CryptoKit
import zlib

func fileKey(_ url: URL) throws -> String {
    let a = try FileManager.default.attributesOfItem(atPath: url.path)
    return [url.path, String(describing: a[.systemFileNumber]), String(describing: a[.size]),
            String((a[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0)].joined(separator: "|")
}

struct Slot: Identifiable, Hashable {
    var url: URL
    var name: String
    var grid: Int
    let snapshotKey:String
    var id: URL { url }
    static func checkedData(_ url: URL) throws -> Data {
        let length = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize
        guard length == 22660 || length == 146756 else { throw failure("不支持的 S5L 网格") }
        let raw = try Data(contentsOf: url)
        guard raw.count == length, raw.starts(with: "S5L1".utf8) else { throw failure("无效的 S5L 文件") }
        let checksum = raw[12..<16].reversed().reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        let crc = raw.withUnsafeBytes { buf in
            crc32(0, buf.bindMemory(to: UInt8.self).baseAddress!.advanced(by: 64), uInt(raw.count-64))
        }
        guard UInt32(crc) == checksum else { throw failure("S5L 校验不通过，文件可能受损") }
        return raw
    }

    static func read(_ url: URL) throws -> Slot {
        let raw = try checkedData(url)
        let title = String(decoding: raw[16..<40].prefix { $0 != 0 }, as: UTF8.self)
        return Slot(url: url, name: title.isEmpty ? url.lastPathComponent : title, grid: raw.count == 22660 ? 17 : 33, snapshotKey:contentHash(raw)+".s5l")
    }
}

struct Card {
    let root: URL
    var directory: URL { root.appendingPathComponent("LUT", isDirectory: true) }
    static var mounted: [URL] {
        let session=DASessionCreate(nil)
        let keys: Set<URLResourceKey> = [.volumeIsRemovableKey, .volumeIsEjectableKey, .volumeIsInternalKey, .volumeIsLocalKey]
        return (FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: Array(keys), options: [.skipHiddenVolumes]) ?? []).filter {
            guard let v = try? $0.resourceValues(forKeys: keys) else { return false }
            guard $0.path.hasPrefix("/Volumes/"),v.volumeIsLocal == true,
                  let session=session,let disk=DADiskCreateFromVolumePath(nil,session,$0 as CFURL),
                  let info=DADiskCopyDescription(disk) as? [String:Any] else {return false}
            let model=info[kDADiskDescriptionDeviceModelKey as String] as? String ?? ""
            let bus=info[kDADiskDescriptionDeviceProtocolKey as String] as? String
            guard !model.localizedCaseInsensitiveContains("Disk Image"),bus != "Virtual Interface" else {return false}
            // 内置读卡器也可能被标为 internal。只对 SD 总线或确实可移除的介质例外。
            if bus=="Secure Digital" || bus=="SD" {return true}
            if v.volumeIsInternal==true {return info[kDADiskDescriptionMediaRemovableKey as String] as? Bool == true}
            guard v.volumeIsRemovable == true || v.volumeIsEjectable == true else {return false}
            return true
        }
    }
    func files() throws -> [URL] {
        guard !directory.isLink else { throw failure("卡上的 LUT 目录不能是替身链接") }
        guard FileManager.default.fileExists(atPath: directory.path) else { return [] }
        let entries = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isSymbolicLinkKey])
        return entries.filter { !$0.lastPathComponent.hasPrefix(".") && $0.pathExtension.lowercased()=="s5l" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    // 用户确认后复制到空槽位。只新增，遇到不一致的目录或索引直接中止。
    func append(_ source: URL) throws -> URL {
        let bytes = try Slot.checkedData(source)
        let fm = FileManager.default
        guard fm.fileExists(atPath: root.path), !root.isLink, !directory.isLink else { throw failure("请重新选择存储卡") }
        let entries = try files()
        let ids = entries.compactMap { Int($0.deletingPathExtension().lastPathComponent) }
        guard Set(ids).count == entries.count, !entries.contains(where: { $0.isLink }),
              entries.count<SlotEdit.capacity,let number = (1...SlotEdit.capacity).first(where: { !ids.contains($0) }) else { throw failure("请检查卡上的槽位编号或剩余空间") }
        let list = directory.appendingPathComponent("S5L.TXT")
        guard !list.isLink else { throw failure("卡上索引异常") }
        var ordered=entries.map(\.lastPathComponent)
        if fm.fileExists(atPath: list.path) {
            let names = try String(contentsOf: list, encoding: .utf8).split(whereSeparator: \.isNewline).map(String.init)
            guard names.sorted() == entries.map(\.lastPathComponent).sorted() else { throw failure("卡上索引与文件不一致，请先备份并检查") }
            ordered=names
        }
        for entry in entries {
            if try Slot.checkedData(entry)==bytes {throw failure("卡上已有相同的 LUT")}
        }
        if !fm.fileExists(atPath: directory.path) { try fm.createDirectory(at: directory, withIntermediateDirectories: false) }
        let file = directory.appendingPathComponent(String(format:"%03d.S5L", number))
        try bytes.write(to: file, options: .withoutOverwriting)
        do {
            guard try Slot.checkedData(file) == bytes else { throw failure("卡上文件未通过回读") }
            let names = ordered + [file.lastPathComponent]
            try (names.joined(separator: "\n") + "\n").write(to: list, atomically: true, encoding: .utf8)
        } catch {
            try? fm.removeItem(at: file)
            throw error
        }
        return file
    }
}

extension URL {
    var isLink: Bool { (try? FileManager.default.destinationOfSymbolicLink(atPath: path)) != nil }
    var stem: String { deletingPathExtension().lastPathComponent }
}

struct Photo: Codable, Hashable, Identifiable {
    var previewID:String?
    var url: URL
    var raw: URL?
    var name: String
    var width: Int
    var height: Int
    var model: String
    var lens: String
    var exposure: String
    var date: String
    var favorite = false
    var id: URL { url }

    var isBundledAsset:Bool {url.absoluteString.hasSuffix("alpine.jpg") && url.path.hasSuffix(".app/Contents/Resources/alpine.jpg")}
    var readableURL:URL {
        guard isBundledAsset,!FileManager.default.fileExists(atPath:url.path) else {return url}
        return url.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("before-interaction/alpine.jpg")
    }
    static let rawExtensions: Set<String> = ["rw2","dng","arw","cr3","cr2","nef","raf","orf"]
    static let extensions = rawExtensions.union(["jpg","jpeg","png","heic","heif","tif","tiff","avif","webp"])
    static func read(_ url: URL) throws -> Photo {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              var w = info[kCGImagePropertyPixelWidth] as? Int,
              var h = info[kCGImagePropertyPixelHeight] as? Int, w > 0, h > 0 else { throw failure("无法打开 \(url.lastPathComponent)") }
        if (5...8).contains(info[kCGImagePropertyOrientation] as? Int ?? 1) { swap(&w,&h) }
        let tiff = info[kCGImagePropertyTIFFDictionary] as? [CFString:Any] ?? [:]
        let exif = info[kCGImagePropertyExifDictionary] as? [CFString:Any] ?? [:]
        var fields: [String] = []
        if let v = exif[kCGImagePropertyExifFocalLength] as? NSNumber { fields.append("\(v) mm") }
        if let v = exif[kCGImagePropertyExifFNumber] as? NSNumber { fields.append("ƒ/\(v)") }
        if let v = exif[kCGImagePropertyExifExposureTime] as? Double, v.isFinite, v>0 {
            fields.append(v<0.5 ? String(format:"1/%.0f s",1/v) : String(format:"%.2g s",v))
        }
        if let v = (exif[kCGImagePropertyExifISOSpeedRatings] as? [NSNumber])?.first { fields.append("ISO \(v)") }
        let dt = exif[kCGImagePropertyExifDateTimeOriginal] as? String ?? tiff[kCGImagePropertyTIFFDateTime] as? String ?? ""
        let date = String(dt.prefix(10)).replacingOccurrences(of:":",with:".") + String(dt.dropFirst(10).prefix(6))
        return Photo(url:url, name:url.stem, width:w, height:h, model:tiff[kCGImagePropertyTIFFModel] as? String ?? "",
                     lens:exif[kCGImagePropertyExifLensModel] as? String ?? "", exposure:fields.joined(separator:"  ·  "), date:date)
    }

    static func scan(_ input: [URL]) -> ([Photo], Int) {
        var urls: [URL] = []
        let fm = FileManager.default
        var failures = 0
        for item in input {
            if Task.isCancelled {break}
            if (try? item.resourceValues(forKeys:[.isDirectoryKey]).isDirectory)==true {
                if let walk = fm.enumerator(at:item, includingPropertiesForKeys:[.isRegularFileKey],
                    options:[.skipsHiddenFiles,.skipsPackageDescendants], errorHandler:{ _,_ in failures += 1; return true }) {
                    for case let url as URL in walk {
                        if Task.isCancelled {break}
                        if extensions.contains(url.pathExtension.lowercased()) && !url.isLink {urls.append(url)}
                    }
                } else { failures += 1 }
            } else { urls.append(item) }
        }
        let raws = Dictionary(grouping: urls.filter { rawExtensions.contains($0.pathExtension.lowercased()) },
                              by: { $0.deletingPathExtension().path.lowercased() })
        var seen = Set<URL>(), paired = Set<URL>(), result: [Photo] = []
        for url in urls where !rawExtensions.contains(url.pathExtension.lowercased()) && seen.insert(url).inserted {
            if Task.isCancelled {break}
            guard var photo = try? read(url) else { failures += 1; continue }
            if let raw = raws[url.deletingPathExtension().path.lowercased()]?.first { photo.raw = raw; paired.insert(raw) }
            result.append(photo)
        }
        for url in urls where rawExtensions.contains(url.pathExtension.lowercased()) && !paired.contains(url) && seen.insert(url).inserted {
            if Task.isCancelled {break}
            if let photo = try? read(url) { result.append(photo) } else { failures += 1 }
        }
        return (result, failures)
    }
}

struct LibraryFiles {
    let root: URL
    static let live = LibraryFiles(root: FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
        .appendingPathComponent("LUMIX Studio",isDirectory:true))
    var manifest: URL { root.appendingPathComponent("Library-v1.json") }
    func storeLUT(_ url: URL) throws -> URL {
        guard ["cube","vlt","s5l"].contains(url.pathExtension.lowercased()),
              let size = try url.resourceValues(forKeys:[.fileSizeKey]).fileSize, size < 128*1024*1024 else {
            throw failure("请选择 128 MB 以内的 .cube、.vlt 或 .S5L 文件")
        }
        let bytes = try Data(contentsOf:url)
        let key = contentHash(bytes)
        let folder = root.appendingPathComponent("LUT")
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        let dst = folder.appendingPathComponent(key).appendingPathExtension(url.pathExtension.lowercased())
        if !FileManager.default.fileExists(atPath:dst.path) {
            try bytes.write(to:dst,options:.withoutOverwriting)
            do { _ = try colorCube(dst) } catch { try? FileManager.default.removeItem(at:dst); throw error }
        } else {
            guard try Data(contentsOf:dst) == bytes else { throw failure("本地 LUT 快照受损") }
            _ = try colorCube(dst)
        }
        return dst
    }
}
