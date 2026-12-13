import Foundation
import CryptoKit

// 一次导入共用索引。大小只用来缩小候选集，最终比较完整字节的 SHA-256。
struct PhotoIngest {
    struct Result {
        var photos=[Photo]()
        var added=[Photo]()
        var updates=[URL:Photo]()
        var skipped=0
        var failed=0
        var issue:String?
        var cancelled=false
        var verified=[URL:Data]()
        var resolvedSources=Set<URL>()

        func merge(into library:inout Library) {
            if !updates.isEmpty {
                func replace(_ photo:Photo)->Photo {
                    guard var next=updates[photo.url] else {return photo}
                    next.favorite=photo.favorite
                    return next
                }
                var unique=Set<URL>()
                let favorites=Set(library.photos.filter(\.favorite).map{updates[$0.url]?.url ?? $0.url})
                library.photos=library.photos.map(replace).filter{unique.insert($0.url).inserted}
                for i in library.photos.indices where favorites.contains(library.photos[i].url) {library.photos[i].favorite=true}
                for i in library.presets.indices {
                    if let photo=library.presets[i].previewPhoto {library.presets[i].previewPhoto=replace(photo)}
                    if let url=library.presets[i].sample,let updated=updates[url] {library.presets[i].sample=updated.url}
                }
                for (key,c) in library.cameraCovers ?? [:] {
                    if let photo=c.photo {library.cameraCovers?[key]?.photo=replace(photo)}
                }
                for index in library.projects.indices {
                    library.projects[index].photos=library.projects[index].photos.map(replace)
                }
            }
            var known=Set(library.photos.map(\.url))
            library.photos.append(contentsOf:added.filter {known.insert($0.url).inserted})
        }
    }

    // Finder 拖放、文件选择和相机页都要识别外接卷上的 DCIM，包括经别名进入的目录。
    static func cameraVolume(_ url:URL)->URL? {
        guard url.isFileURL else {return nil}
        let path=url.resolvingSymlinksInPath().standardizedFileURL.pathComponents
        guard path.count>=3,path[1]=="Volumes" else {return nil}
        let root=URL(fileURLWithPath:"/Volumes",isDirectory:true).appendingPathComponent(path[2],isDirectory:true)
        if path.count==3 {return FileManager.default.fileExists(atPath:root.appendingPathComponent("DCIM").path) ? root:nil}
        return path[3].caseInsensitiveCompare("DCIM") == .orderedSame ? root:nil
    }

    let destination:URL?
    let card:URL?
    private let fm=FileManager.default
    private var hashes=[URL:Data]()
    private var candidates=[Int:[Photo]]()
    private var saved=[Int:[URL]]()
    private var linked=[URL:Photo]()
    private var rawOwners=[Int:[Photo]]()
    private var offline=[Int:[Photo]]()
    private let evidence:PhotoEvidence

    init(existing:[Photo],destination:URL?=nil,card:URL?=nil,evidence:PhotoEvidence=PhotoEvidence()) throws {
        self.evidence=evidence
        guard card==nil || destination != nil else {throw failure("请先选择相片保存位置")}
        self.destination=destination?.resolvingSymlinksInPath().standardizedFileURL
        self.card=card?.resolvingSymlinksInPath().standardizedFileURL
        if let folder=self.destination {
            guard !onCard(folder) else {throw failure("请选择来源存储卡以外的文件夹")}
            let files=try fm.contentsOfDirectory(at:folder,includingPropertiesForKeys:[.fileSizeKey,.isRegularFileKey],options:.skipsHiddenFiles)
            for url in files where Photo.extensions.contains(url.pathExtension.lowercased()) && !url.isLink {
                if let size=length(url) {saved[size,default:[]].append(url)}
            }
        }
        for photo in existing where linked[photo.url]==nil {
            linked[photo.url]=photo
            // 原来仅引用卡上路径的记录不能代替本机副本。
            if !onCard(photo.url) {
                if let prior=evidence.files[photo.url.path],length(photo.url)==nil {offline[prior.size,default:[]].append(photo)}
                else {index(photo)}
            }
        }
    }
    private func onCard(_ url:URL)->Bool {
        guard let card=card else {return false}
        return url.resolvingSymlinksInPath().standardizedFileURL.pathComponents.starts(with:card.pathComponents)
    }
    private func length(_ url:URL)->Int? {
        guard let info=try? url.resourceValues(forKeys:[.fileSizeKey,.isRegularFileKey]),info.isRegularFile==true else {return nil}
        return info.fileSize
    }
    private mutating func index(_ photo:Photo) {
        if let size=length(photo.url) {candidates[size,default:[]].append(photo)}
        if let raw=photo.raw,let size=length(raw) {rawOwners[size,default:[]].append(photo)}
    }
    private mutating func hash(_ url:URL,copyingTo output:FileHandle?=nil)throws->Data {
        if output==nil,let value=hashes[url] {return value}
        let input=try FileHandle(forReadingFrom:url)
        defer {try? input.close()}
        var sha=SHA256()
        while let block=try input.read(upToCount:1024*1024),!block.isEmpty {
            try Task.checkCancellation()
            try output?.write(contentsOf:block)
            sha.update(data:block)
        }
        let value=Data(sha.finalize())
        hashes[url]=value
        return value
    }
    private mutating func matches(_ url:URL,_ expected:PhotoEvidence.File)throws->Bool {
        guard length(url)==expected.size else {return false}
        return try hash(url).map{String(format:"%02x",$0)}.joined()==expected.digest
    }
    private mutating func same(_ a:URL,_ b:URL)throws->Bool {
        if a==b {return true}
        guard length(a)==length(b) else {return false}
        if let known=evidence.files[b.path],(try? fileKey(b))==known.stamp {return try matches(a,known)}
        let value=try hash(a)
        return (try? hash(b))==value
    }

    // 卡片浏览只匹配原片库中存在的内容，不写入目录，也不把未复制的卡上引用当成本地副本。
    mutating func alreadyImported(_ photo:Photo)throws->Bool {
        guard let size=length(photo.url) else {return false}
        for item in candidates[size] ?? [] {
            try Task.checkCancellation()
            guard try same(photo.url,item.url) else {continue}
            if let raw=photo.raw {
                guard let saved=item.raw,length(saved) != nil,try same(raw,saved) else {continue}
            }
            return true
        }
        if Photo.rawExtensions.contains(photo.url.pathExtension.lowercased()) {
            for owner in rawOwners[size] ?? [] {
                if let saved=owner.raw,try same(photo.url,saved) {return true}
            }
        }
        return false
    }

    // 在目标目录暂存并核验，最终移动不允许覆盖。碰到同名异片时保留两份。
    private mutating func save(_ source:URL,stem:String?=nil,unique:Bool=false)throws->URL {
        guard let folder=destination else {return source}
        guard let size=length(source) else {throw failure("来源文件不可用")}
        if !unique {
            for url in saved[size] ?? [] {
                if try same(source,url) {return url}
            }
        }
        // 新片只从 USB 读一遍，边写边计算摘要，再从目的盘校验。
        let previous=hashes[source]
        let temp=folder.appendingPathComponent(".lumix-"+UUID().uuidString)
        try Data().write(to:temp,options:.withoutOverwriting)
        defer {hashes[temp]=nil;try? fm.removeItem(at:temp)}
        let output=try FileHandle(forWritingTo:temp)
        let expected:Data
        do {
            expected=try hash(source,copyingTo:output)
            try output.close()
        } catch {
            try? output.close()
            throw error
        }
        guard length(temp)==size, previous==nil || previous==expected,
              try hash(temp)==expected else {throw failure("原片复制校验失败")}
        if let date=try? source.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate {
            try? fm.setAttributes([.modificationDate:date],ofItemAtPath:temp.path)
        }
        let name=stem ?? source.stem
        var i=1
        while true {
            try Task.checkCancellation()
            let base=i==1 ? name:name+"-\(i)"
            let out=folder.appendingPathComponent(base).appendingPathExtension(source.pathExtension)
            if !fm.fileExists(atPath:out.path) && !out.isLink {
                try fm.moveItem(at:temp,to:out)
                hashes[out]=expected
                saved[size,default:[]].append(out)
                return out
            }
            i+=1
        }
    }

    mutating func run(_ input:[URL],progress:(Int,Int)->Void={_,_ in})->Result {
        var result=Result()
        let (items,errors)=Photo.scan(input)
        result.failed=errors
        var seen=Set<URL>()
        for (i,photo) in items.enumerated() {
            progress(i,items.count)
            do {
                try Task.checkCancellation()
                if card==nil && (Self.cameraVolume(photo.url) != nil || photo.raw.flatMap(Self.cameraVolume) != nil) {
                    throw failure("请选择存储卡内的 DCIM 目录，并指定相片保存位置")
                }
                guard let size=length(photo.url) else {throw failure("找不到原片")}
                let priorLink=linked[photo.url]
                if onCard(photo.url),priorLink != nil,let proof=evidence.files[photo.url.path],try !matches(photo.url,proof) {
                    throw failure("原卡路径已被其他相片占用，请先定位旧原片")
                }
                var match:Photo?
                var differentRaw=false
                for item in candidates[size] ?? [] {
                    let candidate=result.updates[item.url] ?? item
                    guard try same(photo.url,candidate.url) else {continue}
                    if let raw=photo.raw,let other=candidate.raw,length(other) != nil,try !same(raw,other) {
                        differentRaw=true
                        continue
                    }
                    if let raw=photo.raw,let other=candidate.raw,length(other)==nil,
                       let proof=evidence.files[other.path],try !matches(raw,proof) {
                        differentRaw=true;continue
                    }
                    if let paired=priorLink?.raw,photo.raw==nil,candidate.raw==nil,onCard(paired) {continue}
                    match=candidate
                    break
                }
                if match==nil,Photo.rawExtensions.contains(photo.url.pathExtension.lowercased()) {
                    for owner in rawOwners[size] ?? [] {
                        if let raw=owner.raw,try same(photo.url,raw) {match=owner;break}
                    }
                }
                var resolved:Photo
                if var prior=match {
                    prior=result.updates[prior.url] ?? prior
                    if let raw=photo.raw,prior.raw.flatMap(length)==nil {
                        prior.raw=try save(raw,stem:prior.url.stem)
                        if let j=result.added.firstIndex(where:{$0.url==prior.url}) {
                            result.added[j]=prior
                            if let i=candidates[size]?.firstIndex(where:{$0.url==prior.url}) {candidates[size]?[i]=prior}
                        } else {result.updates[prior.url]=prior}
                        if let j=result.photos.firstIndex(where:{$0.url==prior.url}) {result.photos[j]=prior}
                        if let n=length(raw) {rawOwners[n,default:[]].append(prior)}
                    } else {result.skipped+=1}
                    if onCard(photo.url),linked[photo.url] != nil,photo.url != prior.url {
                        result.updates[photo.url]=prior
                    }
                    resolved=prior
                } else {
                    var previous=priorLink.flatMap{onCard($0.url) ? $0:nil}
                    if previous==nil {
                        var found=[Photo]()
                        for old in offline[size] ?? [] where result.updates[old.url]==nil {
                            guard let proof=evidence.files[old.url.path],try matches(photo.url,proof) else {continue}
                            if let raw=photo.raw,let former=old.raw {
                                guard let check=evidence.files[former.path],try matches(raw,check) else {continue}
                            }
                            found.append(old)
                        }
                        if found.count==1 {previous=found.first}
                    }
                    var next=photo
                    next.url=try save(photo.url,unique:differentRaw)
                    if let raw=photo.raw {
                        var existingRaw:URL?
                        if let n=length(raw) {
                            for owner in rawOwners[n] ?? [] {
                                if let saved=owner.raw,try same(raw,saved) {existingRaw=saved;break}
                            }
                        }
                        next.raw=try existingRaw ?? save(raw,stem:next.url.stem)
                    }
                    if let old=previous {
                        if next.raw==nil,let raw=old.raw {
                            next.raw=onCard(raw) ? try save(raw,stem:next.url.stem):raw
                        }
                        next.favorite=old.favorite;next.previewID=old.previewIdentity
                        result.updates[old.url]=next
                    } else {result.added.append(next)}
                    index(next)
                    resolved=next
                }
                result.resolvedSources.insert(photo.url)
                if seen.insert(resolved.url).inserted {result.photos.append(resolved)}
            } catch is CancellationError {break}
              catch {
                result.failed+=1
                if result.issue==nil {result.issue=error.localizedDescription}
                if card != nil && (!fm.fileExists(atPath:photo.url.path) || (error as NSError).code==NSFileWriteOutOfSpaceError) {break}
            }
        }
        for p in result.added+Array(result.updates.values) {
            for url in PhotoEvidence.sources(p) {result.verified[url]=hashes[url]}
        }
        result.cancelled=Task.isCancelled
        return result
    }
}
