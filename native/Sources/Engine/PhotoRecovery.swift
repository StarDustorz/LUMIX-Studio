import Foundation
import CryptoKit

// 独立的原片索引，不写入旧图库。原片离线时仍然保留最后成功核验的摘要。
struct PhotoEvidence:Codable {
    struct File:Codable {let stamp:String,size:Int,digest:String}
    var files=[String:File]()
    static func url(_ library:LibraryFiles)->URL {library.root.appendingPathComponent("Originals-v1.json")}
    static func read(_ library:LibraryFiles)->Self {
        (try? JSONDecoder().decode(Self.self,from:Data(contentsOf:url(library)))) ?? Self()
    }
    func save(_ library:LibraryFiles)throws {
        try FileManager.default.createDirectory(at:library.root,withIntermediateDirectories:true)
        try JSONEncoder().encode(self).write(to:Self.url(library),options:.atomic)
    }
    static func hash(_ url:URL)throws->File {
        let stamp=try fileKey(url)
        let input=try FileHandle(forReadingFrom:url)
        defer {try? input.close()}
        var h=SHA256(),size=0
        while let block=try input.read(upToCount:1<<20),!block.isEmpty {
            try Task.checkCancellation()
            h.update(data:block);size+=block.count
        }
        guard size>0,try fileKey(url)==stamp else {throw failure("原片正在变化")}
        return File(stamp:stamp,size:size,digest:h.finalize().map{String(format:"%02x",$0)}.joined())
    }
    static func sources(_ photo:Photo)->[URL] {[photo.url]+[photo.raw].compactMap{$0}}
    static func missing(_ list:[Photo])->Set<URL> {
        var result=Set<URL>()
        for p in list {
            if Task.isCancelled {break}
            if sources(p).contains(where:{!FileManager.default.isReadableFile(atPath:$0.path)}) {result.insert(p.url)}
        }
        return result
    }
    // 一个串行索引器。已知版本直接复用，复制校验取得的摘要不用再读文件。
    static func index(_ list:[Photo],in library:LibraryFiles,known:[URL:Data]=[:]) {
        var index=read(library)
        var changes=0
        defer {if changes>0 {try? index.save(library)}}
        for p in list {
            for url in sources(p) {
                if Task.isCancelled {return}
                guard let stamp=try? fileKey(url),index.files[url.path]?.stamp != stamp else {continue}
                if let hash=known[url],let size=try? url.resourceValues(forKeys:[.fileSizeKey]).fileSize {
                    index.files[url.path]=File(stamp:stamp,size:size,digest:hash.map{String(format:"%02x",$0)}.joined())
                } else if let value=try? hash(url) {index.files[url.path]=value}
                else {continue}
                changes+=1
                if changes>=max(128,index.files.count/4) {try? index.save(library);changes=0}
            }
        }
    }
    func plan(_ list:[Photo],under folder:URL)throws->PhotoRelink {
        let missing=Self.missing(list),fm=FileManager.default
        let unmatched=list.filter{missing.contains($0.url)}
        let sizes=Set(unmatched.flatMap(Self.sources).compactMap{files[$0.path]?.size})
        var bySize=[Int:[URL]](),byName=[String:[URL]]()
        guard let walk=fm.enumerator(at:folder,includingPropertiesForKeys:[.fileSizeKey,.isRegularFileKey],
                                      options:[.skipsHiddenFiles,.skipsPackageDescendants]) else {throw failure("无法打开所选文件夹")}
        for case let url as URL in walk {
            try Task.checkCancellation()
            guard Photo.extensions.contains(url.pathExtension.lowercased()),!url.isLink,
                  let v=try? url.resourceValues(forKeys:[.fileSizeKey,.isRegularFileKey]),v.isRegularFile==true,
                  let size=v.fileSize else {continue}
            if sizes.contains(size) {bySize[size,default:[]].append(url)}
            byName[url.lastPathComponent.lowercased(),default:[]].append(url)
        }
        var candidates=[Int:[String:[URL]]]()
        func find(_ old:URL,_ shot:Photo)throws->URL? {
            if fm.isReadableFile(atPath:old.path) {return old}
            let matches:[URL]
            if let evidence=files[old.path] {
                if candidates[evidence.size]==nil {
                    var table=[String:[URL]]()
                    for candidate in bySize[evidence.size] ?? [] {
                        try Task.checkCancellation()
                        if let check=try? Self.hash(candidate) {table[check.digest,default:[]].append(candidate)}
                    }
                    candidates[evidence.size]=table
                }
                matches=candidates[evidence.size]?[evidence.digest] ?? []
            } else {
                // 尚未建立摘要的旧记录要求唯一相机、拍摄时间、曝光、同级目录及文件名。
                guard !shot.model.isEmpty,!shot.date.isEmpty,!shot.exposure.isEmpty else {return nil}
                matches=(byName[old.lastPathComponent.lowercased()] ?? []).filter {url in
                    guard old.deletingLastPathComponent().lastPathComponent==url.deletingLastPathComponent().lastPathComponent,
                          let meta=try? Photo.read(url) else {return false}
                    return meta.model==shot.model && meta.date==shot.date && meta.exposure==shot.exposure && meta.lens==shot.lens
                }
            }
            let selected=matches.count==1 ? matches:matches.filter{$0.lastPathComponent==old.lastPathComponent}
            return selected.count==1 ? selected.first:nil
        }
        var links=[PhotoRelink.Link]()
        for p in unmatched {
            try Task.checkCancellation()
            guard let target=try find(p.url,p) else {continue}
            let raw=try p.raw.flatMap{try find($0,p)}
            guard let link=try? PhotoRelink.Link(p,url:target,raw:raw) else {continue}
            links.append(link)
        }
        return PhotoRelink(links:links)
    }
}

actor EvidenceWriter {
    static let shared=EvidenceWriter()
    func update(_ list:[Photo],_ files:LibraryFiles,known:[URL:Data]=[:]) {PhotoEvidence.index(list,in:files,known:known)}
}

struct RelinkBackup {
    static func commit(_ original:Library,_ result:Library,in files:LibraryFiles)throws {
        let bytes=try Data(contentsOf:files.manifest)
        guard try JSONDecoder().decode(Library.self,from:bytes)==original else {throw failure("资料库已变化，请重新定位")}
        let copy=files.root.appendingPathComponent("BeforeRelink-"+contentHash(bytes)+".json")
        if !FileManager.default.fileExists(atPath:copy.path) {try bytes.write(to:copy,options:.withoutOverwriting)}
        guard try Data(contentsOf:copy)==bytes,try Data(contentsOf:files.manifest)==bytes else {throw failure("原库备份核验失败")}
        let next=try JSONEncoder().encode(result)
        let undo=files.root.appendingPathComponent("UndoRelink.json")
        let record=[contentHash(next),contentHash(bytes)]
        try JSONEncoder().encode(record).write(to:undo,options:.atomic)
        try next.write(to:files.manifest,options:.atomic)
    }
    static func rollback(_ current:Library,in files:LibraryFiles)throws->Library {
        let url=files.root.appendingPathComponent("UndoRelink.json")
        guard let record=try? JSONDecoder().decode([String].self,from:Data(contentsOf:url)),record.count==2,
              record[1].count==64,record[1].allSatisfy({$0.isHexDigit}),
              record[0]==contentHash(try Data(contentsOf:files.manifest)),try Library.read(files)==current else {
            throw failure("没有可撤销的定位，或资料库已有其他更改")
        }
        let bytes=try Data(contentsOf:files.root.appendingPathComponent("BeforeRelink-"+record[1]+".json"))
        guard contentHash(bytes)==record[1] else {throw failure("原库备份核验失败")}
        let restored=try JSONDecoder().decode(Library.self,from:bytes)
        try bytes.write(to:files.manifest,options:.atomic)
        try? FileManager.default.removeItem(at:url)
        return restored
    }
}
