import Foundation

// 离线修复只更换引用。用完整的旧记录与已核验的文件标识约束可替换的范围。
struct PhotoRelink:Codable {
    struct Link:Codable {
        let original:Photo
        let url:URL
        let raw:URL?
        let key:String
        let rawKey:String?

        init(_ photo:Photo,url:URL,raw:URL?) throws {
            let candidate=try Photo.read(url)
            guard photo.width==candidate.width,photo.height==candidate.height,photo.date==candidate.date,
                  photo.model==candidate.model,photo.lens==candidate.lens,photo.exposure==candidate.exposure,
                  (raw==nil)==(photo.raw==nil) else {throw failure("原片信息不匹配 · "+photo.name)}
            original=photo
            self.url=url
            self.raw=raw
            key=try fileKey(url)
            rawKey=try raw.map(fileKey)
        }
        func resolve(_ photo:Photo)throws->Photo {
            var expected=original
            expected.favorite=photo.favorite
            expected.previewID=photo.previewID
            let missing=photo.url==url ? photo.raw.map{!FileManager.default.fileExists(atPath:$0.path)}==true : !FileManager.default.fileExists(atPath:photo.url.path)
            guard expected==photo,missing,raw?.isLink != true,
                  url.isFileURL,!url.isLink,try fileKey(url)==key,
                  try raw.map(fileKey)==rawKey else {throw failure("相片来源已变化 · "+photo.name)}
            var updated=photo
            updated.previewID=photo.previewIdentity;updated.url=url;updated.raw=raw
            return updated
        }
    }
    let links:[Link]
    static func pending(_ files:LibraryFiles)->URL {files.root.appendingPathComponent("PendingPhotoLinks.json")}
    func applying(to input:Library)throws->Library {
        var result=input
        let index=Dictionary(grouping:links,by:{$0.original.url})
        guard index.count==links.count else {throw failure("原片重复指定")}
        var seen=Set<URL>(),targets=Set(input.photos.map(\.url))
        func resolve(_ photo:Photo)throws->Photo {
            guard let link=index[photo.url]?.first else {return photo}
            if seen.insert(photo.url).inserted {
                guard link.url==photo.url || targets.insert(link.url).inserted else {throw failure("相片库已有相同原片")}
            }
            return try link.resolve(photo)
        }
        result.photos=try input.photos.map(resolve)
        for i in input.projects.indices {result.projects[i].photos=try input.projects[i].photos.map(resolve)}
        for i in input.presets.indices {
            if let image=input.presets[i].previewPhoto {result.presets[i].previewPhoto=try resolve(image)}
            if let sample=input.presets[i].sample,let link=index[sample]?.first {result.presets[i].sample=link.url}
        }
        for (id,cover) in input.cameraCovers ?? [:] {
            if let image=cover.photo {result.cameraCovers?[id]?.photo=try resolve(image)}
        }
        return result
    }

    // 仅在新进程加载最新资料库之后执行，避免旧窗口保存时覆盖修复或丢失编辑。
    static func finishPending(_ files:LibraryFiles,library:inout Library)throws {
        let plan=pending(files)
        let fm=FileManager.default
        guard fm.fileExists(atPath:plan.path) else {return}
        let original=try Data(contentsOf:files.manifest)
        let update=try JSONDecoder().decode(Self.self,from:Data(contentsOf:plan))
        let result=try update.applying(to:library)
        if result != library {
            guard try JSONDecoder().decode(Library.self,from:original)==library else {throw failure("相片库正在使用")}
            let copy=files.root.appendingPathComponent("BeforeRelink-"+contentHash(original)+".json")
            if !fm.fileExists(atPath:copy.path) {try original.write(to:copy,options:.withoutOverwriting)}
            guard try Data(contentsOf:copy)==original,try Data(contentsOf:files.manifest)==original else {throw failure("相片库已变化")}
            try result.save(files)
            library=result
        }
        try fm.removeItem(at:plan)
    }
}
