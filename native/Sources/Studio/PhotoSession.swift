import SwiftUI

// 选片只改变提交目标。绘制、选择、属性编辑与普通文稿完全共用。
@MainActor final class PhotoSession {
    struct State {
        var projects:[Project]
        var index:Int
    }
    let previous:EditingSession
    private let initial:[Project]
    private(set) var results:[Project]
    private(set) var index:Int
    var count:Int {results.count}
    var current:Project {results[index]}
    var modified:[Project] {zip(initial,results).compactMap { $0 == $1 ? nil:$1 }}
    var changed:Bool {results != initial}
    private(set) var undo=[State]()
    private(set) var redo=[State]()
    init(projects:[Project],index:Int,previous:EditingSession) {
        results=projects;initial=projects;self.index=index;self.previous=previous
    }
    func select(_ n:Int) {index=min(count-1,max(0,n))}
    func history(redo forward:Bool) {
        let before=State(projects:results,index:index)
        if forward,let next=redo.popLast() {
            undo.append(before);results=next.projects;index=next.index
        } else if !forward,let last=undo.popLast() {
            redo.append(before);results=last.projects;index=last.index
        }
    }
    func commit(_ projects:[Project],newGroup:Bool) {
        guard projects != results else {return}
        if newGroup || undo.isEmpty {
            undo.append(State(projects:results,index:index))
            if undo.count>40 {undo.removeFirst()}
        }
        redo=[]
        results=projects
    }
    func edit(newGroup:Bool,_ body:(inout Project)->Void) {
        let before=current
        var after=before
        body(&after)
        guard before != after else {return}
        var next=results
        next[index]=after
        // 同步这次改动的参数，保留每张已有的曝光、取景及 EXIF。
        let a=before.grades[0],b=after.grades[0]
        for n in next.indices where n != index {
            if a.look != b.look || a.lut != b.lut {
                next[n].grades[0].look=b.look;next[n].grades[0].lut=b.lut
            }
            if a.intensity != b.intensity {next[n].grades[0].intensity=b.intensity}
            if a.exposure != b.exposure {next[n].grades[0].exposure=b.exposure}
            if a.saturation != b.saturation {next[n].grades[0].saturation=b.saturation}
            if before.signature != after.signature {next[n].signature=after.signature}
            guard before.template==next[n].template, before.page.items.count==after.page.items.count else {continue}
            // 版式会省略缺失的镜头或日期。只按字段同步，不能按显示顺序覆盖别的文字。
            for i in before.page.items.indices {
                let old=before.page.items[i],new=after.page.items[i]
                guard old.role=="text",let slot=old.textSlot,new.textSlot==slot,old != new,
                      before.page.items.filter({$0.textSlot==slot}).count==1 else {continue}
                let matches=next[n].page.items.indices.filter{next[n].page.items[$0].textSlot==slot}
                guard matches.count==1,let j=matches.first else {continue}
                if old.value != new.value {
                    next[n].page.items[j].value=new.value;next[n].page.items[j].binding=nil
                }
                if old.font != new.font {next[n].page.items[j].font=new.font}
                if old.size != new.size {next[n].page.items[j].size=new.size}
            }
        }
        commit(next,newGroup:newGroup)
    }
}

extension Store {
    func editPhotos(_ shots:[Photo],original:Bool=false,page:Int?=nil) {
        guard !shots.isEmpty,batch==nil else {return}
        let list=photoLibrary
        let versions=shots.map{original ? nil:list.cover($0,query:section == .home ? "":gallery.query)}
        if shots.count==1,let project=versions[0],project.photos.count>1 || project.pages.count>1 {
            open(project.id)
            if let page=page,project.pages.indices.contains(page) {stepPage(page-project.index)}
            return
        }
        let projects=zip(shots,versions).map {photo,version -> Project in
            if var p=version,p.photos.count==1,p.pages.count==1 {p.id=UUID();return p}
            return Project(photos:[photo])
        }
        let index=gallery.preview ? shots.firstIndex(where:{$0.url==gallery.cursor}) ?? 0:0
        batch=PhotoSession(projects:projects,index:index,previous:session)
        session=EditingSession()
        session.layersVisible=false
        endGesture();clearPreview()
    }
    func selectShot(_ index:Int) {
        guard let draft=batch else {return}
        activeLayer=nil;clearPreview();endGesture()
        draft.select(index)
        fitCanvas()
    }
    func saveBatch() {
        guard let draft=batch else {return}
        guard draft.changed else {batch=nil;return}
        guard !readOnly else {error="相片库只读，可以直接导出文件";return}
        do {
            let jobs=draft.modified
            for url in Set(jobs.compactMap{$0.grades[0].lut}) {_=try colorCube(url)}
            for job in jobs {try job.validate()}
            library.projects.insert(contentsOf:jobs,at:0)
            saveSoon()
            batch=nil
            reviewOriginal=false
        } catch {self.error=error.localizedDescription}
    }
    func setStars(_ input:[Photo],_ on:Bool) {
        let urls=Set(input.map(\.url))
        var pictures=library.photos
        let known=Set(pictures.map(\.url))
        pictures += input.filter{!known.contains($0.url)}
        for i in pictures.indices where urls.contains(pictures[i].url) {pictures[i].favorite=on}
        library.photos=pictures
        starred.prune(pictures.filter(\.favorite).map(\.url))
        saveSoon()
    }
    func removeUnedited(_ input:[Photo]) {
        let versions=photoLibrary.versions
        let urls=Set(input.map(\.url).filter{versions[$0]==nil})
        library.photos.removeAll{urls.contains($0.url)}
        let remaining=photoLibrary.sources.map(\.url)
        allPhotos.prune(remaining);starred.prune(remaining);saveSoon()
        if urls.count<input.count {info="已保留有编辑版本的相片"}
    }
    func exportSelection(_ input:[Photo]) {
        let list=photoLibrary
        exportPhotos(input.map{list.cover($0,query:gallery.query) ?? Project(photos:[$0])})
    }
    func exportPhotos(_ jobs:[Project]) {
        guard !jobs.isEmpty,outputTask==nil else {return}
        let panel=NSOpenPanel()
        panel.canChooseDirectories=true;panel.canChooseFiles=false;panel.canCreateDirectories=true
        panel.prompt="导出 \(jobs.count) 张"
        let formats=NSSegmentedControl(labels:["JPEG","PNG","TIFF"],trackingMode:.selectOne,target:nil,action:nil)
        formats.selectedSegment=0;formats.sizeToFit()
        panel.accessoryView=formats;panel.isAccessoryViewDisclosed=true
        guard panel.runModal() == .OK,let folder=panel.url else {return}
        let type=[Output.jpg,.png,.tiff][max(0,formats.selectedSegment)]
        startOutput(jobs,folder:folder,format:type)
    }
    func startOutput(_ jobs:[Project],folder:URL,format:Output) {
        guard outputTask==nil,!jobs.isEmpty else {return}
        outputCount=jobs.count;outputDone=0;info=nil
        outputTask=Task.detached(priority:.userInitiated) {
            let result=PhotoOutput.run(jobs,folder:folder,format:format) { done in
                DispatchQueue.main.async {self.outputDone=done}
            }
            await MainActor.run {
                self.outputCount=0;self.outputTask=nil
                let status="已导出 \(result.files.count) 张"
                if !result.failures.isEmpty {
                    self.error=status+"，\(result.failures.count) 张失败\n"+result.failures.prefix(4).joined(separator:"\n")
                } else {self.info=(result.cancelled ? "已取消，":"")+status}
            }
        }
    }
}
