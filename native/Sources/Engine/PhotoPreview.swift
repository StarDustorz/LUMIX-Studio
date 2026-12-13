import Foundation
import ImageIO

extension Photo {
    // 首次使用旧记录无需迁移，重新定位时将原来的标识带到新路径。
    var previewIdentity:String {
        previewID ?? contentHash(Data([url.absoluteString,String(width),String(height),date,model].joined(separator:"\u{0}").utf8))
    }
}

struct PreviewRequest {
    let photo:Photo
    let tier:Int
    let project:Project?
    init(_ photo:Photo,limit:Int,project:Project?=nil) {
        self.photo=photo;self.project=project
        tier=limit<=160 ? 160:limit<=512 ? 512:limit<=1024 ? 1024:2560
    }
    var asset:String {
        guard var project=project else {return photo.previewIdentity}
        for i in project.photos.indices {
            let identity=project.photos[i].previewIdentity
            project.photos[i].previewID=identity
            project.photos[i].favorite=false
            project.photos[i].url=URL(fileURLWithPath:"/"+identity)
            project.photos[i].raw=nil
        }
        let encoder=JSONEncoder()
        encoder.outputFormatting=[.sortedKeys]
        return "edit-"+contentHash((try? encoder.encode(project)) ?? Data(project.id.uuidString.utf8))
    }
    func version()throws->String {
        var keys=try (project?.photos ?? [photo]).map{try fileKey($0.readableURL)}
        if let project=project {
            keys+=try project.grades.compactMap(\.lut).map(fileKey)
        }
        return contentHash(Data(keys.joined(separator:"\u{0}").utf8))
    }
    func render()throws->CGImage {
        if let project=project {return try Renderer.render(project,limit:tier,original:false)}
        guard let source=CGImageSourceCreateWithURL(photo.readableURL as CFURL,[kCGImageSourceShouldCache:false] as CFDictionary),
              let image=CGImageSourceCreateThumbnailAtIndex(source,0,[
                kCGImageSourceCreateThumbnailFromImageAlways:true,
                kCGImageSourceThumbnailMaxPixelSize:tier,
                kCGImageSourceCreateThumbnailWithTransform:true,
                kCGImageSourceShouldCacheImmediately:true] as [CFString:Any] as CFDictionary) else {throw Fault.malformed}
        return image
    }
}

final class PreviewFrame {
    let image:CGImage,version:String
    init(_ image:CGImage,_ version:String){self.image=image;self.version=version}
}

// 磁盘只服务浏览；编辑、导出仍由 Renderer 直接读取源文件。
final class PreviewDisk {
    static let shared=PreviewDisk()
    let directory:URL
    private let memory=NSCache<NSString,PreviewFrame>()
    init(root:URL?=nil) {
        let fm=FileManager.default
        directory=root ?? fm.urls(for:.cachesDirectory,in:.userDomainMask)[0].appendingPathComponent("local.lumix.studio.preview/Photos-v1")
        try? fm.createDirectory(at:directory,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        memory.totalCostLimit=64*1024*1024
    }
    func trim(limit:Int=2_147_483_648) {
        let fm=FileManager.default
        let keys:Set<URLResourceKey>=[.fileSizeKey,.contentModificationDateKey]
        let files=(try? fm.contentsOfDirectory(at:directory,includingPropertiesForKeys:Array(keys))) ?? []
        var cost=0,rows=[(URL,Date,Int)]()
        for file in files where file.pathExtension=="preview" {
            guard let v=try? file.resourceValues(forKeys:keys),let size=v.fileSize,let date=v.contentModificationDate else {continue}
            cost+=size;rows.append((file,date,size))
        }
        guard cost>limit else {return}
        for (file,date,size) in rows.sorted(by:{$0.1<$1.1}) {
            if cost<=limit*9/10 {break}
            if (try? file.resourceValues(forKeys:keys).contentModificationDate)==date {try? fm.removeItem(at:file);cost-=size}
        }
    }
    private func path(_ key:String)->URL {directory.appendingPathComponent(key+".preview")}
    func cached(_ key:String)->PreviewFrame? {memory.object(forKey:key as NSString)}
    func read(_ key:String)->PreviewFrame? {
        if let hit=cached(key) {return hit}
        guard let data=try? Data(contentsOf:path(key)),data.count>64,
              let src=CGImageSourceCreateWithData(Data(data.dropFirst(64)) as CFData,nil),
              let image=CGImageSourceCreateThumbnailAtIndex(src,0,[kCGImageSourceThumbnailMaxPixelSize:2560,
                    kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceShouldCacheImmediately:true] as [CFString:Any] as CFDictionary) else {return nil}
        let frame=PreviewFrame(image,String(decoding:data.prefix(64),as:UTF8.self))
        remember(frame,key)
        return frame
    }
    func remember(_ frame:PreviewFrame,_ key:String) {
        memory.setObject(frame,forKey:key as NSString,cost:frame.image.bytesPerRow*frame.image.height)
    }
    func save(_ frame:PreviewFrame,_ key:String) {
        let data=NSMutableData()
        guard let dst=CGImageDestinationCreateWithData(data,"public.jpeg" as CFString,1,nil) else {return}
        CGImageDestinationAddImage(dst,frame.image,[kCGImageDestinationLossyCompressionQuality:0.89] as CFDictionary)
        guard CGImageDestinationFinalize(dst) else {return}
        try? (Data(frame.version.utf8)+(data as Data)).write(to:path(key),options:.atomic)
    }
}

actor PhotoPreviews {
    static let shared=PhotoPreviews()
    enum State {case ready,offline,failed,cancelled}
    struct Response {
        let frame:PreviewFrame?
        let state:State
        init(_ frame:PreviewFrame?,_ state:State){self.frame=frame;self.state=state}
    }
    typealias Show = @MainActor (CGImage)->Void
    private struct Client {
        let done:CheckedContinuation<Response,Never>
        let show:Show?
    }
    private struct Pending {
        let request:PreviewRequest
        var clients:[UUID:Client]
        var visible:Bool
    }
    private var pending=[String:Pending]()
    private var running=Set<String>()
    private var fifo=[String]()
    private var saves=0
    let disk:PreviewDisk
    init(disk:PreviewDisk = .shared) {self.disk=disk}
    func load(_ request:PreviewRequest,prefetch:Bool=false,show:Show?=nil) async ->Response {
        guard !Task.isCancelled else {return Response(nil,.cancelled)}
        let key=request.asset+"-"+String(request.tier)
        let id=UUID()
        return await withTaskCancellationHandler(operation:{
            await withCheckedContinuation {done in
                let client=Client(done:done,show:show)
                enqueue(request,key,id,client,prefetch)
            }
        },onCancel:{Task{await self.cancel(key,id)}})
    }
    private func enqueue(_ request:PreviewRequest,_ key:String,_ id:UUID,_ client:Client,_ prefetch:Bool) {
        if var row=pending[key] {
            row.clients[id]=client;row.visible=row.visible || !prefetch;pending[key]=row
        } else {
            pending[key]=Pending(request:request,clients:[id:client],visible:!prefetch)
            fifo.append(key)
        }
        pump()
    }
    private func cancel(_ key:String,_ id:UUID) {
        pending[key]?.clients.removeValue(forKey:id)?.done.resume(returning:Response(nil,.cancelled))
        if pending[key]?.clients.isEmpty==true && !running.contains(key) {
            pending[key]=nil;fifo.removeAll{$0==key}
        }
    }
    private func pump() {
        while running.count<3,!fifo.isEmpty {
            let next=fifo.firstIndex{pending[$0]?.visible==true}
            if next==nil && !running.isEmpty {return}
            let key=fifo.remove(at:next ?? 0)
            guard let job=pending[key] else {continue}
            running.insert(key)
            let disk=self.disk
            Task.detached(priority:job.visible ? .userInitiated:.utility) {
                let req=job.request
                let hit=disk.read(key)
                var fallback=hit
                if fallback==nil && job.visible {
                    let tiers=req.tier>1024 ? [1024,512,160]:req.tier>512 ? [512,160]:[160]
                    let prefix=req.asset+"-"
                    for tier in tiers where tier != req.tier {
                        if let frame=disk.read(prefix+String(tier)) {fallback=frame;break}
                    }
                }
                if let cached=fallback {await self.publish(cached.image,key)}
                guard await self.wanted(key) else {await self.finish(key,Response(nil,.cancelled));return}
                guard let stamp=try? req.version() else {
                    if fallback==nil {
                        let prefix=req.asset+"-"
                        for tier in [1024,512,2560,160] where tier != req.tier {
                            if let frame=disk.read(prefix+String(tier)) {fallback=frame;break}
                        }
                    }
                    await self.finish(key,Response(fallback,.offline));return
                }
                if let hit=hit,hit.version==stamp {await self.finish(key,Response(hit,.ready));return}
                do {
                    let image=try autoreleasepool{try req.render()}
                    guard try req.version()==stamp else {throw Fault.malformed}
                    let frame=PreviewFrame(image,stamp)
                    disk.remember(frame,key)
                    await self.publish(image,key)
                    disk.save(frame,key)
                    await self.didSave()
                    await self.finish(key,Response(frame,.ready))
                } catch {await self.finish(key,Response(nil,(try? req.version())==nil ? .offline:.failed))}
            }
        }
    }
    private func didSave() {
        saves+=1
        if saves%512==0 {
            let disk=self.disk
            Task.detached(priority:.background){disk.trim()}
        }
    }
    private func wanted(_ key:String)->Bool {pending[key]?.clients.isEmpty==false}
    private func publish(_ image:CGImage,_ key:String) async {
        guard let row=pending[key] else {return}
        for client in row.clients.values {await client.show?(image)}
    }
    private func finish(_ key:String,_ response:Response) {
        running.remove(key)
        if let row=pending.removeValue(forKey:key) {
            for client in row.clients.values {client.done.resume(returning:response)}
        }
        pump()
    }
}
