import Foundation
import DiskArbitration

// USB 设备只代表一种传输途径。PC 存储统一由挂载卷提供，不能同时作为 PTP 设备。
struct CameraConnection:Equatable {
    enum Mode:String {case lab="LUMIX Lab",tether="PC (Tether)",unknown="USB"}
    let model:String
    let mode:Mode
    static func identify(vendor:Int,product:Int,name:String)->Self? {
        guard vendor==0x04da,let model=Card.lumix(vendor:"PANASONIC",model:name) else {return nil}
        switch (model,product) {
        case ("DC-S9",0x2372):return nil
        case ("DC-S9",0x2387):return Self(model:model,mode:.lab)
        case ("DC-S9",0x2382):return Self(model:model,mode:.tether)
        default:return Self(model:model,mode:.unknown)
        }
    }
    func permitsCatalog(_ version:String?)->Bool {
        mode != .unknown && CameraSupport(model:model,firmware:version,route:mode == .lab ? .labUSB:.tether).canProbe
    }
}

struct MountedMedia:Identifiable,Equatable {
    let target:CardTarget
    let photos:Bool
    let writable:Bool
    var id:String {target.id}
    var root:URL {target.root}
    var title:String {target.device ?? root.lastPathComponent}
    var canUseLuminol:Bool {writable && target.supportsSlots}
    var canExport:Bool {
        writable && (target.fat || target.system=="exfat") &&
            (target.device==nil || CameraLUTProfile.profile(target.device) != nil)
    }
    static func active(in media:[Self],selected:String?,hasDirect:Bool)->Self? {
        media.first{$0.id==selected} ?? (hasDirect ? nil:media.first)
    }
    var label:String {target.device == nil ? root.lastPathComponent:title+" · "+root.lastPathComponent}
    static func inspect(_ target:CardTarget,removable:Bool,sd:Bool,readOnly:Bool)->Self? {
        let fm=FileManager.default
        func folder(_ name:String)->Bool {
            let url=target.root.appendingPathComponent(name,isDirectory:true)
            return !url.isLink && (try? url.resourceValues(forKeys:[.isDirectoryKey]))?.isDirectory==true && fm.isReadableFile(atPath:url.path)
        }
        let photos=folder("DCIM")
        let portable=target.fat || target.system=="exfat"
        guard photos || target.device != nil || sd || (removable && portable) ||
            folder("LUT") || folder("MODS") ||
            (portable && (try? Card(root:target.root).exchangeFiles().isEmpty)==false) else {return nil}
        return Self(target:target,photos:photos,writable:!readOnly && fm.isWritableFile(atPath:target.root.path))
    }
    static func discover()->[Self] {
        guard let session=DASessionCreate(nil) else {return []}
        return Card.mounted.compactMap {root in
            guard let target=try? CardTarget(root),
                  let disk=DADiskCreateFromVolumePath(nil,session,root as CFURL),
                  let info=DADiskCopyDescription(disk) as? [String:Any],
                  let volume=try? root.resourceValues(forKeys:[.volumeIsReadOnlyKey,.volumeIsRemovableKey]) else {return nil}
            let bus=info[kDADiskDescriptionDeviceProtocolKey as String] as? String
            let removable=info[kDADiskDescriptionMediaRemovableKey as String] as? Bool ?? (volume.volumeIsRemovable==true)
            let readOnly=volume.volumeIsReadOnly != false || (info[kDADiskDescriptionMediaWritableKey as String] as? Bool)==false
            return inspect(target,removable:removable,sd:bus=="Secure Digital" || bus=="SD",readOnly:readOnly)
        }
    }
}
