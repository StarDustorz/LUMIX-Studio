import Foundation
import ImageIO

// 只在 Mac 记忆目标用途。挂载身份另外由 CardTarget.check() 校验，不能用偏好替代。
struct CardModelMemory {
    private let defaults:UserDefaults
    private var session=[String:String]()
    private var ambiguous=Set<UUID>()
    init(defaults:UserDefaults = .standard) {self.defaults=defaults}
    mutating func mounted(_ cards:[CardTarget]) {
        session=session.filter {key,_ in cards.contains{$0.id==key}}
        let ids=Dictionary(grouping:cards.compactMap(\.volumeID),by:{$0})
        ambiguous=Set(ids.filter{$0.value.count>1}.keys)
    }
    func key(_ card:CardTarget)->String? {
        guard let id=card.volumeID,!ambiguous.contains(id),
              id.uuidString != "00000000-0000-0000-0000-000000000000" else {return nil}
        return "LUTDestination."+contentHash(Data((id.uuidString+"/"+card.system).utf8))
    }
    func saved(_ card:CardTarget)->String? {
        guard card.device==nil else {return nil}
        let choice=session[card.id] ?? key(card).flatMap{defaults.string(forKey:$0)}
        guard let code=choice,CardModel.allowed(code,on:card) else {return nil}
        return code
    }
    mutating func choose(_ code:String?,for card:CardTarget) {
        guard card.device==nil,code.map({CardModel.allowed($0,on:card)}) ?? true else {return}
        session[card.id]=code
        if let key=key(card) {defaults.set(code,forKey:key)}
    }
}

enum CardModel {
    static let slots="S5L"
    static func allowed(_ code:String,on card:CardTarget)->Bool {
        if code==slots {return card.supportsSlots}
        return CameraSupport.models.contains(code) && (card.device==nil || card.device==code)
    }
    static func label(_ code:String)->String {
        if code==slots {return "S5 / S5D · Luminol"}
        return code.hasPrefix("DC-") ? String(code.dropFirst(3)):code
    }
    static func initial(_ card:CardTarget,saved:String?,sources:Set<String>,hasSlots:Bool)->String? {
        if let device=card.device {
            if card.supportsSlots && (device=="DC-S5D" || hasSlots) {return slots}
            return device
        }
        guard sources.count<=1,let saved=saved,allowed(saved,on:card) else {return nil}
        let matches:Set<String>=saved==slots ? ["DC-S5","DC-S5D"]:[saved]
        if !sources.isSubset(of:matches) || (hasSlots && saved != slots) {return nil}
        return saved
    }

    // 只抽样 DCIM 下的文件头，跨目录取样。照片的拍摄机身仅作提示，不授予写入能力。
    static func sources(_ card:CardTarget)throws->Set<String> {
        try card.check()
        let dcim=card.root.appendingPathComponent("DCIM",isDirectory:true)
        let fm=FileManager.default
        guard !dcim.isLink else {return []}
        let keys:Set<URLResourceKey>=[.isDirectoryKey,.isRegularFileKey,.isSymbolicLinkKey]
        func list(_ url:URL)->[URL] {
            (try? fm.contentsOfDirectory(at:url,includingPropertiesForKeys:nil,options:.skipsHiddenFiles)) ?? []
        }
        let root=list(dcim)
        let dirs=root.prefix(256).filter {url in
            guard let attr=try? url.resourceValues(forKeys:keys) else {return false}
            return attr.isDirectory==true && attr.isSymbolicLink==false
        }.sorted{$0.lastPathComponent > $1.lastPathComponent}
        var found=Set<String>(),remaining=18
        for dir in [dcim]+Array(dirs.prefix(8)) {
            try Task.checkCancellation()
            let media=(dir==dcim ? root:list(dir)).filter{Photo.extensions.contains($0.pathExtension.lowercased())}
            guard !media.isEmpty else {continue}
            let n=min(remaining,dirs.count<=1 ? 12:3,media.count)
            for i in 0..<n {
                try Task.checkCancellation()
                let url=media[i*(media.count-1)/max(1,n-1)]
                remaining-=1
                guard let attr=try? url.resourceValues(forKeys:keys),attr.isRegularFile==true,attr.isSymbolicLink==false,
                      let image=CGImageSourceCreateWithURL(url as CFURL,[kCGImageSourceShouldCache:false] as CFDictionary),
                      let info=CGImageSourceCopyPropertiesAtIndex(image,0,nil) as? [CFString:Any],
                      let tiff=info[kCGImagePropertyTIFFDictionary] as? [CFString:Any],
                      let model=tiff[kCGImagePropertyTIFFModel] as? String else {continue}
                let value=model.trimmingCharacters(in:.whitespacesAndNewlines).uppercased()
                if !value.isEmpty {found.insert(value)}
            }
            if remaining==0 {break}
        }
        try card.check()
        return found
    }
}
