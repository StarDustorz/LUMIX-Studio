import AppKit
import Foundation

@main struct RecoveryCheck {
    static func main() async throws {
        setbuf(stdout,nil)
        let fm=FileManager.default,root=URL(fileURLWithPath:CommandLine.arguments[1])
        guard root.path.contains("/photo-check."),!fm.fileExists(atPath:root.appendingPathComponent("Card").path) else {throw Fault.malformed}
        let files=LibraryFiles(root:root.appendingPathComponent("Library"))
        let card=root.appendingPathComponent("Card"),moved=root.appendingPathComponent("Moved")
        let disk=root.appendingPathComponent("Cache")
        try fm.createDirectory(at:card,withIntermediateDirectories:true)
        var library=Library()
        let img=NSImage(size:NSSize(width:680,height:500))
        img.lockFocus();NSColor.systemOrange.setFill();NSRect(x:0,y:0,width:680,height:500).fill();img.unlockFocus()
        let base=NSBitmapImageRep(data:img.tiffRepresentation!)!.representation(using:.jpeg,properties:[:])!
        for i in 0..<879 {
            let url=card.appendingPathComponent("\(i).jpg")
            var bytes=base;bytes.put(i)
            try bytes.write(to:url)
            var p=try Photo.read(url)
            if i<503 {
                let raw=card.appendingPathComponent("\(i).rw2")
                try Data("RAW-\(i)".utf8).write(to:raw);p.raw=raw
            }
            library.photos.append(p)
        }
        library.photos[0].favorite=true
        let photo=library.photos[0]
        let edit=Project(photos:[photo])
        library.projects=[edit]
        library.presets=[Preset(name:"LUT",url:root.appendingPathComponent("look.cube"),previewPhoto:photo)]
        try library.save(files)
        PhotoEvidence.index(library.photos,in:files)
        let online=PhotoPreviews(disk:PreviewDisk(root:disk))
        let request=PreviewRequest(photo,limit:512)
        let count=await withTaskGroup(of:Bool.self,returning:Int.self) {g in
            for p in library.photos {g.addTask{await online.load(PreviewRequest(p,limit:512)).state == .ready}}
            var n=0
            for await good in g {if good {n+=1}}
            return n
        }
        precondition(count==879)
        let output=await online.load(PreviewRequest(photo,limit:512,project:edit))
        precondition(output.state == .ready)
        let expanded=await online.load(PreviewRequest(photo,limit:2560))
        precondition(expanded.state == .ready)
        try fm.moveItem(at:card,to:moved)
        let offline=PhotoPreviews(disk:PreviewDisk(root:disk))
        var hits=0
        for p in library.photos {
            let answer=await offline.load(PreviewRequest(p,limit:160))
            if answer.frame != nil && answer.state == .offline {hits+=1}
        }
        print("异目录模拟离线、重建内存缓存、跨尺寸命中",hits,"/",count)
        precondition(hits==879)
        let cachedEdit=await offline.load(PreviewRequest(photo,limit:512,project:edit))
        precondition(cachedEdit.frame != nil && cachedEdit.state == .offline)
        var changed=edit;changed.grades[0].exposure=1
        let stale=await offline.load(PreviewRequest(photo,limit:512,project:changed))
        precondition(stale.frame==nil)
        precondition((try? Renderer.photograph(photo,grade:Grade(),limit:512))==nil)
        let missing=await offline.load(PreviewRequest(Photo(url:root.appendingPathComponent("gone.jpg"),name:"gone",width:10,height:10,model:"",lens:"",exposure:"",date:""),limit:512))
        precondition(missing.frame==nil && missing.state == .offline)
        let index=PhotoEvidence.read(files)
        let raw=moved.appendingPathComponent("0.rw2")
        let newName=moved.appendingPathComponent("renamed.rw2")
        try fm.moveItem(at:raw,to:newName)
        try Data("WRONG".utf8).write(to:raw)
        let wrong=moved.appendingPathComponent("1.jpg")
        var bad=base;bad.put(999999);try bad.write(to:wrong)
        let renamed=moved.appendingPathComponent("Reimport.jpg")
        try fm.moveItem(at:moved.appendingPathComponent("550.jpg"),to:renamed)
        var ingest=try PhotoIngest(existing:library.photos,evidence:index)
        let reimport=ingest.run([renamed])
        precondition(reimport.added.isEmpty && reimport.updates.count==1)
        var merged=library
        reimport.merge(into:&merged)
        precondition(merged.photos.count==879 && merged.photos[550].url==renamed)
        var repeatIngest=try PhotoIngest(existing:merged.photos,evidence:index)
        let again=repeatIngest.run([renamed])
        precondition(again.skipped==1 && again.added.isEmpty)
        print("原路径离线，改名后再导入保留原记录，第二次跳过")
        let plan=try index.plan(library.photos,under:moved)
        print("定位结果",plan.links.count,"同名同尺寸异片拒绝，配对 RAW 按摘要匹配")
        precondition(plan.links.count==878)
        let update=try plan.applying(to:library)
        precondition(update.photos[0].raw==newName && update.photos[0].favorite && update.photos[0].previewIdentity==photo.previewIdentity)
        precondition(update.projects[0].photos[0]==update.photos[0] && update.presets[0].previewPhoto==update.photos[0])
        precondition(update.photos[1].url==library.photos[1].url)
        try RelinkBackup.commit(library,update,in:files)
        let saved=try Library.read(files)
        precondition(saved==update)
        let restored=try RelinkBackup.rollback(saved,in:files)
        precondition(restored==library)
        try fm.moveItem(at:moved,to:card)
        let recovered=await offline.load(request)
        precondition(recovered.state == .ready)
        try Data("bad".utf8).write(to:photo.url)
        let broken=await offline.load(request)
        precondition(broken.state == .failed && broken.frame==nil)
        print("编辑版本隔离、原片导出保护、收藏、作品、LUT 相片、备份撤销、重挂载、损坏文件通过")
    }
}
