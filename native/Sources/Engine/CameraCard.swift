import Foundation
import DiskArbitration
import IOKit
import CryptoKit

// 卡可读不代表机身支持任意网格。未知设备只报告文件状态。
enum CameraLUTProfile:Equatable {
    case library, log17or33, logVLT

    static func profile(_ code:String?) -> Self? {
        guard let code=code else {return nil}
        switch code.uppercased() {
        case "DC-L10","DC-S9","DC-S5M2","DC-S5M2X","DC-S1M2","DC-S1M2ES","DC-S1RM2","DC-G9M2","DC-GH7":return .library
        case "DC-GH6":return .log17or33
        case "DC-S1H","DC-GH5S","DC-S5","DC-GH5M2","DC-BGH1","DC-BS1H":return .logVLT
        default:return nil
        }
    }
    func warning(format:String,grid:Int)->String? {
        guard format.lowercased()=="cube" else {return nil}
        switch self {
        case .library:return (2...33).contains(grid) ? nil:"仅支持 2–33 点"
        case .log17or33:return grid==17 || grid==33 ? nil:"仅支持 17 或 33 点"
        case .logVLT:return "仅支持 VLT"
        }
    }
}

func contentHash(_ bytes:Data)->String {
    SHA256.hash(data:bytes).map {String(format:"%02x",$0)}.joined()
}

extension Preset {
    // 本地快照的文件名为原始内容 SHA-256，用户显示名称不参与比较。
    var snapshotKey:String? {
        let ext="."+url.pathExtension.lowercased()
        let name=url.stem
        guard let size=try? url.resourceValues(forKeys:[.fileSizeKey]).fileSize,
              size>0 && size<128*1024*1024 else {return nil}
        if name.count==64 && name.allSatisfy({$0.isHexDigit}) {return name.lowercased()+ext}
        guard let data=try? Data(contentsOf:url) else {return nil}
        return contentHash(data)+ext
    }
}


extension Card {
    // 从该卷的设备描述获取机型。卷标可随意改名，且读卡器不代表真实机身。
    var cameraModel:String? {
        guard let session=DASessionCreate(nil),
              let disk=DADiskCreateFromVolumePath(nil,session,root as CFURL),
              let info=DADiskCopyDescription(disk) as? [String:Any],
              (info[kDADiskDescriptionDeviceProtocolKey as String] as? String)=="USB" else {return nil}
        if let vendor=info[kDADiskDescriptionDeviceVendorKey as String] as? String,
           let product=info[kDADiskDescriptionDeviceModelKey as String] as? String,
           let model=Self.lumix(vendor:vendor,model:product) {return model}
        // 部分相机向磁盘层只报告通用产品名。只查这块介质的 USB 父设备，不能借用旁边的相机。
        let media=DADiskCopyIOMedia(disk)
        guard media != 0 else {return nil}
        defer {IOObjectRelease(media)}
        let flags=IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents)
        func parent(_ key:String)->Any? {
            IORegistryEntrySearchCFProperty(media,kIOServicePlane,key as CFString,kCFAllocatorDefault,flags)
        }
        guard (parent("idVendor") as? NSNumber)?.intValue==0x04da,
              let name=parent("USB Product Name") as? String else {return nil}
        return Self.lumix(vendor:"PANASONIC",model:name)
    }
    static func lumix(vendor:String,model:String)->String? {
        let make=vendor.trimmingCharacters(in:.whitespacesAndNewlines).uppercased()
        let code=model.trimmingCharacters(in:.whitespacesAndNewlines).uppercased()
        guard make.hasPrefix("PANASONIC") || make=="MATSHITA",
              code.hasPrefix("DC-") || code.hasPrefix("DMC-") else {return nil}
        return code
    }

    // S9 的导入文件直接放在卡根目录。与 LUT/ 内已编号的 S5L 槽位分开。
    func exchangeFiles() throws ->[URL] {
        let keys:Set<URLResourceKey>=[.isRegularFileKey,.isSymbolicLinkKey]
        let urls=try FileManager.default.contentsOfDirectory(at:root,includingPropertiesForKeys:Array(keys),options:.skipsHiddenFiles)
        return urls.filter { url in
            guard ["cube","vlt"].contains(url.pathExtension.lowercased()),
                  let values=try? url.resourceValues(forKeys:keys) else {return false}
            return values.isRegularFile==true && values.isSymbolicLink==false
        }.sorted {$0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending}
    }
}

struct ExchangeLUT:Identifiable {
    let url:URL
    let grid:Int?
    let snapshotKey:String?
    var id:URL {url}
    init(_ file:URL) {
        url=file
        guard !file.isLink, let size=try? file.resourceValues(forKeys:[.fileSizeKey]).fileSize,
              size>0 && size<128*1024*1024,
              let cube=try? colorCube(file),let bytes=try? Data(contentsOf:file) else {
            grid=nil;snapshotKey=nil;return
        }
        grid=cube.size
        snapshotKey=contentHash(bytes)+"."+file.pathExtension.lowercased()
    }
    func warning(_ model:String?)->String? {
        guard let grid=grid else {return nil}
        return CameraLUTProfile.profile(model)?.warning(format:url.pathExtension,grid:grid)
    }
}
