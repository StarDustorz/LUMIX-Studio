import Foundation

// 文件一致才自动跳过。对机身改写过标题、浮点或格调的版本只提示，交给用户判断。
struct CameraLook:Identifiable {
    let entry:Entry
    let file:URL
    let digest:String
    let grid:Int
    let style:String?
    let status:Match
    let local:Preset?
    var effectID:String?
    var id:Int {entry.position}
    var name:String {entry.name}
    enum Match:String {case new="新增",same="本地已有",similar="效果近似",different="同名不同内容"}
    var preset:Preset {Preset(name:name,url:file)}
}

enum CameraComparison {
    private struct Sample {
        let preset:Preset
        let signature:[SIMD3<Float>]
    }
    private static func read(_ url:URL,max:Int=9437184)throws->Data {
        let values=try url.resourceValues(forKeys:[.isSymbolicLinkKey,.isRegularFileKey,.fileSizeKey])
        guard values.isSymbolicLink != true,values.isRegularFile==true,let size=values.fileSize,size>0,size<=max else {
            throw failure("备份文件无效 · "+url.lastPathComponent)
        }
        return try Data(contentsOf:url)
    }
    static func inspect(_ folder:URL,against presets:[Preset])throws->[CameraLook] {
        let rows=try JSONDecoder().decode([Entry].self,from:read(folder.appendingPathComponent("slots.json"),max:131072))
        let users=rows.filter(\.exportable)
        guard !users.isEmpty,rows.count<=41,Set(rows.map(\.position)).count==rows.count,
              rows.allSatisfy({(0...40).contains($0.position) && !$0.name.isEmpty && $0.name.utf8.count<=256 && $0.name.rangeOfCharacter(from:.controlCharacters)==nil})
        else {throw failure("机内目录记录无效")}
        let sum=try read(folder.appendingPathComponent("SHA256SUMS.txt"),max:65536)
        let lines=String(decoding:sum,as:UTF8.self).split(separator:"\n")
        guard lines.count==users.count else {throw failure("备份清单不完整")}
        var exact=[String:Preset](),samples=[Sample]()
        for p in presets {
            try Task.checkCancellation()
            guard let bytes=try? read(p.url,max:128*1024*1024),let cube=try? colorCube(p.url) else {continue}
            exact[contentHash(bytes)]=p
            samples.append(Sample(preset:p,signature:cube.signature))
        }
        return try zip(users,lines).map {entry,line in
            try Task.checkCancellation()
            let filename=S9Backup.filename(entry)
            let file=folder.appendingPathComponent(filename)
            let data=try read(file)
            let digest=contentHash(data)
            guard line==digest+"  "+filename else {throw failure("校验未通过 · "+filename)}
            let cube=try colorCube(file)
            var match=exact[digest]
            var status:CameraLook.Match=match==nil ? .new:.same
            if match==nil,let same=presets.first(where:{$0.name.localizedCaseInsensitiveCompare(entry.name) == .orderedSame}) {
                match=same;status = .different
            }
            if match==nil {
                let values=cube.signature
                var best:Float=0.15
                for sample in samples {
                    if let score=LUTMatch.distance(values,sample.signature,limit:best) {
                        best=score;match=sample.preset;status = .similar
                    }
                }
            }
            return CameraLook(entry:entry,file:file,digest:digest,grid:cube.size,style:CubeStyle(data).declared,status:status,local:match,effectID:cube.effectID)
        }
    }
    static func export(_ items:[CameraLook],to parent:URL)throws->URL {
        let ordered=items.sorted{$0.id<$1.id}
        let job=try S9Backup(ordered.map(\.entry),parent:parent)
        var hashes=[String]()
        for item in ordered {
            try Task.checkCancellation()
            let bytes=try read(item.file)
            guard contentHash(bytes)==item.digest else {throw failure("备份已变化，已停止导出")}
            hashes.append(try job.save(bytes,entry:item.entry))
        }
        try job.finalize(hashes,current:job.rows)
        return job.directory
    }
    static func additions(_ items:[CameraLook],existing:[Preset],files:LibraryFiles)throws->[Preset] {
        var seen=Set<String>()
        var names=Set(existing.map{$0.name.lowercased()})
        for p in existing {
            if let bytes=try? read(p.url,max:128*1024*1024) {seen.insert(contentHash(bytes))}
        }
        var result=[Preset]()
        for item in items {
            try Task.checkCancellation()
            guard seen.insert(item.digest).inserted else {continue}
            guard contentHash(try read(item.file))==item.digest else {throw failure("备份已更改，请重新打开")}
            let url=try files.storeLUT(item.file)
            guard url.stem==item.digest else {throw failure("文件内容已更改，请重新打开")}
            var label=item.name
            var index=2
            while !names.insert(label.lowercased()).inserted {label=item.name+" · \(index)";index+=1}
            result.append(Preset(name:label,url:url,collection:"LUMIX S9"))
        }
        return result
    }
}
