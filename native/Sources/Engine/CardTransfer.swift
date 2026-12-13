import IOKit
import Foundation
import DiskArbitration

enum LUTRoute {case card,labUSB,tether,luminol}
struct CameraSupport {
    let model:String
    var firmware:String?=nil
    var route:LUTRoute = .card
    static let models=["DC-S9","DC-S5M2","DC-S5M2X","DC-S1M2","DC-S1M2ES","DC-S1RM2","DC-L10","DC-G9M2","DC-GH7","DC-GH6","DC-S1H","DC-S5","DC-GH5M2","DC-GH5S","DC-BGH1","DC-BS1H"]
    var profile:CameraLUTProfile? {route == .card ? CameraLUTProfile.profile(model):nil}
    var supportsExtension:Bool {route == .luminol && ["DC-S5","DC-S5D"].contains(model)}
    var canProbe:Bool {
        guard model=="DC-S9",let version=firmware,version.split(separator:".").count>=2,
              version.allSatisfy({$0.isNumber || $0=="."}) else {return false}
        switch route {
        case .labUSB:return version.compare("2.0",options:.numeric) != .orderedAscending
        case .tether:return version=="2.1"
        default:return false
        }
    }
}

struct CardTarget:Equatable,Identifiable {
    var id:String {token}
    let root:URL
    let token:String
    let system:String
    let device:String?
    let volumeID:UUID?
    private let mounted:Bool
    init(_ root:URL,fixture:String?=nil,simulatedModel:String?=nil,simulatedVolume:UUID?=nil)throws {
        let fm=FileManager.default
        guard !root.isLink else {throw failure("不能向替身写卡")}
        let attrs=try fm.attributesOfItem(atPath:root.path)
        let ident="\(attrs[.systemNumber] ?? "")/\(attrs[.systemFileNumber] ?? "")"
        self.root=root
        mounted=fixture==nil
        if let fixture=fixture {
            guard !root.path.hasPrefix("/Volumes/") else {throw failure("模拟目录不能使用外置卷")}
            token=ident;system=fixture;device=simulatedModel;volumeID=simulatedVolume;return
        }
        guard Card.mounted.contains(root),let session=DASessionCreate(nil),
              let disk=DADiskCreateFromVolumePath(nil,session,root as CFURL),
              let info=DADiskCopyDescription(disk) as? [String:Any],
              let bsd=info[kDADiskDescriptionMediaBSDNameKey as String] as? String,
              let kind=info[kDADiskDescriptionVolumeKindKey as String] as? String else {throw failure("无法确认存储卡身份")}
        let uuid=info[kDADiskDescriptionVolumeUUIDKey as String]
        let identifier=(try? root.resourceValues(forKeys:[.volumeUUIDStringKey]))?.volumeUUIDString
        volumeID=identifier.flatMap(UUID.init(uuidString:)) ?? (uuid as? UUID)
        let media=DADiskCopyIOMedia(disk)
        var registry:UInt64=0
        if media != 0 {defer {IOObjectRelease(media)};_ = IORegistryEntryGetRegistryEntryID(media,&registry)}
        guard registry != 0 else {throw failure("无法确认存储卡设备")}
        token="\(ident)/\(registry)/\(bsd)/\(uuid ?? "")"
        system=kind.lowercased()
        device=Card(root:root).cameraModel
    }
    func check()throws {
        guard let current=try? CardTarget(root,fixture:mounted ? nil:system,simulatedModel:mounted ? nil:device,simulatedVolume:mounted ? nil:volumeID),self==current else {throw failure("存储卡已断开或更换，请重新预览")}
    }
    var supportsSlots:Bool {
        (fat || system=="exfat") && (device.map{CameraSupport(model:$0,route:.luminol).supportsExtension} ?? true)
    }
    var fat:Bool {["msdos","fat32","msdosfs"].contains(system)}
    func allowedLength(_ profile:CameraLUTProfile)->Int {fat || profile == .logVLT ? 8:255}
}

struct CubeStyle {
    let declared:String?
    let issue:String?
    init(_ bytes:Data) {
        let lines=String(decoding:bytes.prefix(65536),as:UTF8.self).split(whereSeparator:\.isNewline)
        var tags=[String]()
        var declarations=0
        var malformed=false
        for line in lines {
            let text=line.trimmingCharacters(in:.whitespaces)
            // Lab 的 Loen 等 CUBE 在尺寸之后才声明格调，首条 RGB 数据才是头部的结束。
            if let ch=text.first,ch.isNumber || "+-.".contains(ch) {break}
            if text.uppercased().hasPrefix("#LUMIXPHOTOSTYLE") {
                declarations+=1
                // S9 2.1 对无基础格调的用户项也输出空声明。保持原文件，按未声明处理。
                if text=="#LUMIXPHOTOSTYLE" {continue}
                let parts=text.split(whereSeparator:{$0.isWhitespace}).map(String.init)
                guard parts.count==2,parts[0]=="#LUMIXPHOTOSTYLE",!parts[1].isEmpty,
                      parts[1].utf8.allSatisfy({(48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0)}) else {malformed=true;continue}
                tags.append(parts[1].uppercased())
            }
        }
        declared=tags.first
        issue=malformed || declarations>1 ? "格调声明异常":nil
    }
}

struct TransferItem:Identifiable {
    let preset:Preset
    var id:URL {preset.url}
    let filename:String
    let digest:String
    let grid:Int?
    let style:String?
    let community:String?
    let problem:String?
    var allowed:Bool {problem==nil}
}
struct CardTransfer {
    let target:CardTarget
    let model:String
    let items:[TransferItem]
    var pending:[TransferItem] {items.filter(\.allowed)}
    init(target:CardTarget,model:String,presets:[Preset],labels:[URL:String]=[:],styles:[URL:String]=[:])throws {
        try target.check()
        guard let profile=CameraSupport(model:model).profile,target.device==nil || target.device==model else {throw failure("未确认机型的原厂 LUT 导入规则")}
        guard target.fat || target.system=="exfat" else {throw failure("仅支持 FAT / exFAT 存储卡")}
        self.target=target;self.model=model
        let fm=FileManager.default
        let root=target.root
        var names=Set(try fm.contentsOfDirectory(atPath:root.path).map{$0.lowercased()})
        var seen=Set<String>()
        for url in try Card(root:root).exchangeFiles() {
            guard let size=try url.resourceValues(forKeys:[.fileSizeKey]).fileSize,size<128*1024*1024 else {continue}
            seen.insert(contentHash(try Data(contentsOf:url)))
        }
        var list=[TransferItem]()
        var total:Int64=0
        for preset in presets {
            try Task.checkCancellation()
            let file=preset.url,ext=file.pathExtension.lowercased()
            let base=labels[file] ?? preset.name
            let filename=base+"."+ext
            var digest="",style:String?,problem:String?,grid:Int?
            do {
                guard ["cube","vlt"].contains(ext),!file.isLink,
                      let size=try file.resourceValues(forKeys:[.fileSizeKey]).fileSize,size<128*1024*1024 else {throw failure("不支持的文件")}
                let bytes=try Data(contentsOf:file)
                digest=contentHash(bytes)
                let cube=try colorCube(file)
                grid=cube.size
                if ext=="cube" {
                    let meta=CubeStyle(bytes)
                    style=meta.declared
                    if let issue=meta.issue {throw failure(issue)}
                    if let message=profile.warning(format:ext,grid:cube.size) {throw failure(message)}
                }
                if seen.contains(digest) {throw failure("已有相同内容")}
                let limit=target.allowedLength(profile)
                guard !base.isEmpty,base.utf8.allSatisfy({($0>=48 && $0<=57) || ($0>=65 && $0<=90) || ($0>=97 && $0<=122)}) else {throw failure("请使用英文字母或数字")}
                guard base.utf8.count<=limit,filename.utf8.count<=255 else {throw failure("名称过长")}
                guard !names.contains(filename.lowercased()) else {throw failure("同名冲突")}
                seen.insert(digest);names.insert(filename.lowercased());total+=Int64(bytes.count)
            } catch {problem=error.localizedDescription}
            list.append(TransferItem(preset:preset,filename:filename,digest:digest,grid:grid,style:style,community:styles[file],problem:problem))
        }
        if let free=try root.resourceValues(forKeys:[.volumeAvailableCapacityKey]).volumeAvailableCapacity,Int64(free)<total {throw failure("存储卡空间不足")}
        try target.check()
        items=list
    }
    // 逐个文件提交。重试时，已校验成功的文件会出现在差异预览的跳过项中。
    func commit(after:((Int)throws->Void)?=nil)throws {
        try target.check()
        let fm=FileManager.default
        let check=try CardTransfer(target:target,model:model,presets:pending.map(\.preset),labels:Dictionary(uniqueKeysWithValues:pending.map{($0.id,($0.filename as NSString).deletingPathExtension)}))
        guard check.pending.map(\.digest)==pending.map(\.digest) else {throw failure("文件或卡内内容已变更，请重新预览")}
        for (index,row) in pending.enumerated() {
            try Task.checkCancellation()
            try target.check()
            let dst=target.root.appendingPathComponent(row.filename)
            let data=try Data(contentsOf:row.id)
            guard contentHash(data)==row.digest,!dst.isLink,!fm.fileExists(atPath:dst.path) else {throw failure("来源或同名文件已变化")}
            let tmp=target.root.appendingPathComponent(".lumix-\(UUID().uuidString).part")
            try data.write(to:tmp,options:.withoutOverwriting)
            defer {if (try? target.check()) != nil {try? fm.removeItem(at:tmp)}}
            guard contentHash(try Data(contentsOf:tmp))==row.digest else {throw failure("临时文件校验失败")}
            try target.check()
            try fm.moveItem(at:tmp,to:dst)
            try target.check()
            guard contentHash(try Data(contentsOf:dst))==row.digest else {throw failure("回读校验失败，请检查 \(row.filename)")}
            try after?(index+1)
        }
    }
}
