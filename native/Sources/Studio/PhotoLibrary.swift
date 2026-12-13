import Foundation

// 原片 URL 是选择、星标和排序的唯一标识。多页稿归到首张原片，页码变化不搬动条目。
struct PhotoLibrary {
    var sources:[Photo]
    private(set) var models=[String:Int]()
    private(set) var recentEdits=[Project]()
    private var recent:URL? {recentEdits.first?.photos.first(where:{!$0.isBundledAsset})?.url}
    var home:[Photo] {
        var list=Array(sources.reversed())
        if let recent=recent,let i=list.firstIndex(where:{$0.url==recent}),i>1 {
            let lastEdit=list.remove(at:i)
            list.insert(lastEdit,at:1)
        }
        return list
    }
    // 首页只展示三张。建索引时记住最近编辑项，重绘时不复制整个图库。
    private var lastEdit:Photo?
    var homeTiles:[Photo] {
        var tiles=Array(sources.suffix(3).reversed())
        if let edit=lastEdit,tiles.count>1,tiles[0].url != edit.url,tiles[1].url != edit.url {
            tiles.insert(edit,at:1)
            tiles.removeLast()
        }
        return tiles
    }
    var versions:[URL:[Project]]=[:]

    init(_ library:Library) {
        var seen=Set<URL>()
        seen.reserveCapacity(library.photos.count)
        sources=library.photos.filter{!$0.isBundledAsset && seen.insert($0.url).inserted}
        for project in library.projects {
            guard let first=project.photos.first(where:{!$0.isBundledAsset}) else {continue}
            if versions[first.url]==nil && recentEdits.count<6 {recentEdits.append(project)}
            versions[first.url,default:[]].append(project)
            // 设计文件可能引用从未单独导入的原片。
            if seen.insert(first.url).inserted {sources.append(first)}
        }
        let edited=recent
        for shot in sources {
            models[shot.model,default:0]+=1
            if let edited=edited,shot.url==edited {lastEdit=shot}
        }
    }
    func cover(_ photo:Photo,query:String="")->Project? {
        guard let list=versions[photo.url] else {return nil}
        if !query.isEmpty,let match=list.first(where:{matches($0,photo,query)}) {return match}
        return list.first
    }
    private func matches(_ project:Project?,_ p:Photo,_ query:String)->Bool {
        var fields=[p.name,p.model,p.date,p.lens,p.exposure,p.url.lastPathComponent,p.raw?.lastPathComponent ?? ""]
        if let edit=project {
            fields += [edit.name,edit.template,edit.page.customTitle ?? ""]
            fields += edit.grades.map(\.look)
        }
        let text=fields.joined(separator:" ")
        return query.split(whereSeparator:\.isWhitespace).allSatisfy{text.localizedCaseInsensitiveContains(String($0))}
    }
    func visible(_ state:GalleryState,stars:Bool)->[Photo] {
        let all=state.cameraModel==nil && !stars && !state.editedOnly && !state.filterRaw && state.query.isEmpty
        let results=all ? sources:sources.filter { p in
            if let camera=state.cameraModel,camera != p.model {return false}
            if stars && !p.favorite {return false}
            if state.editedOnly && versions[p.url]==nil {return false}
            if state.filterRaw && p.raw==nil && !Photo.rawExtensions.contains(p.url.pathExtension.lowercased()) {return false}
            return state.query.isEmpty || matches(nil,p,state.query) ||
                versions[p.url]?.contains(where:{matches($0,p,state.query)}) == true
        }
        // 连拍常见的等宽文件名数字后缀，字节顺序与数字顺序一致。混合命名仍用系统自然排序。
        let name=results.first?.name ?? ""
        let prefix=String(name.reversed().drop(while:{$0.isNumber}).reversed())
        let length=name.utf8.count
        let numbered=length>prefix.utf8.count && results.allSatisfy{
            $0.name.utf8.count==length && $0.name.hasPrefix(prefix) &&
                $0.name.utf8.dropFirst(prefix.utf8.count).allSatisfy{(48...57).contains($0)}
        }
        // 排序只移动下标，避免比较时反复复制照片、URL 和 EXIF 字段。
        if numbered && (!state.newest || results.allSatisfy({$0.date==results.first?.date})) {
            let names=results.map(\.name)
            let indices=names.indices.sorted {i,j in
                names[i]==names[j] ? results[i].url.path<results[j].url.path:names[i]<names[j]
            }
            return indices.map{results[$0]}
        }
        var keys=[String:Int]()
        if state.newest {
            for item in results where keys[item.date]==nil {keys[item.date]=PhotoTimeline.month(item.date)}
        }
        return results.sorted {a,b in
            if state.newest && a.date != b.date {
                let left=keys[a.date,default:0],right=keys[b.date,default:0]
                if left != right {return left>right}
                if left != 0 {return a.date>b.date}
            }
            if numbered && a.name != b.name {return a.name<b.name}
            let order=a.name.localizedStandardCompare(b.name)
            return order == .orderedSame ? a.url.path<b.url.path : order == .orderedAscending
        }
    }
}

struct LUTPreviewKey:Equatable {
    let reference:URL?,selection:URL?,latest:URL?
    let count:Int,volume:Int
}

extension Store {
    var lutPreviewKey:LUTPreviewKey {
        LUTPreviewKey(reference:looks.reference?.url,selection:gallery.selected.first,
                      latest:library.photos.last?.url,count:library.photos.count,volume:volumeGeneration)
    }
    // 只在参考相片或目录改变时查找一次。目录读取进度不能反复排序全库或触发解码。
    func cameraPreview(preferred:Photo?) async -> Photo? {
        let choices=[preferred,looks.reference].compactMap{$0} + selectedPhotos
        let sources=photoLibrary.sources
        let task=Task.detached(priority:.userInitiated) { () -> Photo? in
            var seen=Set<URL>(),offline=Set<String>()
            let fm=FileManager.default
            for i in 0..<(choices.count+sources.count) {
                let candidate=i<choices.count ? choices[i]:sources[sources.count-1-(i-choices.count)]
                guard seen.insert(candidate.url).inserted else {continue}
                if Task.isCancelled {return nil}
                let url=candidate.readableURL
                if url.path.hasPrefix("/Volumes/"),url.pathComponents.count>2 {
                    let volume=url.pathComponents[2]
                    if offline.contains(volume) {continue}
                    if !fm.fileExists(atPath:"/Volumes/"+volume) {offline.insert(volume);continue}
                }
                guard fm.isReadableFile(atPath:url.path) else {continue}
                if (try? Renderer.photograph(candidate,grade:Grade(),limit:640)) != nil {return candidate}
            }
            return nil
        }
        return await withTaskCancellationHandler(operation:{await task.value},onCancel:{task.cancel()})
    }
}

// 选择、查看器翻页、缩略图大小不影响筛选结果。
final class GalleryResults {
    struct Key:Equatable {
        let query:String
        let stars:Bool,raw:Bool,edited:Bool,newest:Bool,onlyNew:Bool
        let cameraModel:String?
        init(state:GalleryState,stars:Bool) {
            onlyNew=state.onlyNew;cameraModel=state.cameraModel
            query=state.query;self.stars=stars;raw=state.filterRaw;edited=state.editedOnly;newest=state.newest
        }
    }
    let key:Key,list:[Photo],urls:[URL]
    lazy var timeline=PhotoTimeline(list,enabled:key.newest)
    lazy var index:[URL:Int] = {
        var map=[URL:Int](minimumCapacity:urls.count)
        for (i,url) in urls.enumerated() where map[url]==nil {map[url]=i}
        return map
    }()
    init(key:Key,list:[Photo]) {self.key=key;self.list=list;urls=list.map(\.url)}
}
