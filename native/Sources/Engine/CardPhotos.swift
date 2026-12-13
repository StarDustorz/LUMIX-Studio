import Foundation

// 此清单只存在于当前挂载会话。缩略图、目录扫描和原片复制彼此独立。
struct CardPhotos {
    let target:CardTarget
    var photos=[Photo]()
    var stamps=[URL:String]()
    var unreadable=0

    static func scan(_ card:CardTarget,firstPage:(CardPhotos)->Void={_ in})throws->CardPhotos {
        try card.check()
        let dcim=card.root.appendingPathComponent("DCIM",isDirectory:true)
        var skipped=0
        guard !dcim.isLink,let files=FileManager.default.enumerator(at:dcim,includingPropertiesForKeys:[.isRegularFileKey,.isSymbolicLinkKey],
                options:[.skipsHiddenFiles,.skipsPackageDescendants],errorHandler:{_,_ in skipped+=1;return true})
        else {throw failure("无法读取存储卡的 DCIM 目录")}
        var groups=[String:[URL]]()
        for case let file as URL in files {
            try Task.checkCancellation()
            guard Photo.extensions.contains(file.pathExtension.lowercased()),
                  let values=try? file.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey]),
                  values.isSymbolicLink != true,values.isRegularFile==true else {continue}
            groups[file.deletingPathExtension().path.lowercased(),default:[]].append(file)
        }
        var result=CardPhotos(target:card)
        result.unreadable=skipped
        let keys=groups.keys.sorted(by:>)
        for start in stride(from:0,to:keys.count,by:48) {
            try Task.checkCancellation()
            let files=keys[start..<min(start+48,keys.count)].flatMap{groups[$0] ?? []}
            let (shots,errors)=Photo.scan(files)
            result.unreadable+=errors
            for var shot in shots {
                try Task.checkCancellation()
                for file in PhotoEvidence.sources(shot) {result.stamps[file]=try fileKey(file)}
                shot.previewID=contentHash(Data((card.token+"|"+result.stamps[shot.url]!).utf8))
                result.photos.append(shot)
            }
            if start==0 && keys.count>48 {try card.check();firstPage(result)}
        }
        try card.check()
        return result
    }
    func validate(_ urls:[URL])throws {
        try target.check()
        for url in urls {
            guard let stamp=stamps[url],!url.isLink,try fileKey(url)==stamp,
                  url.resolvingSymlinksInPath().pathComponents.starts(with:target.root.resolvingSymlinksInPath().pathComponents)
            else {throw failure("卡内相片已变化，请重新读取存储卡")}
        }
    }
    func imported(against local:[Photo],evidence:PhotoEvidence,progress:(Set<URL>)->Void={_ in})throws->Set<URL> {
        let prefix=target.root.pathComponents
        let candidates=local.filter {p in
            !PhotoEvidence.sources(p).contains{$0.resolvingSymlinksInPath().pathComponents.starts(with:prefix)}
        }
        var index=try PhotoIngest(existing:candidates,evidence:evidence)
        var saved=Set<URL>(),last=Date.distantPast
        for photo in photos {
            try Task.checkCancellation()
            if try index.alreadyImported(photo) {
                saved.insert(photo.url)
                if Date().timeIntervalSince(last)>0.28 {progress(saved);last=Date()}
            }
        }
        try target.check()
        return saved
    }
}
