import SwiftUI
import UniformTypeIdentifiers

enum SectionID:String, CaseIterable {
    case home = "首页", gallery = "相片", looks = "LUT", camera = "相机"
    var icon: String {
        switch self {
        case .home:return "house"
        case .gallery:return "photo.on.rectangle.angled"
        case .looks:return "camera.filters"
        case .camera:return "camera"
        }
    }
}

@MainActor final class Store: ObservableObject {
    let modelSession=ModelSession()
    @Published var batch:PhotoSession? {
        didSet {
            if batch==nil,let old=oldValue {
                session=old.previous
                clearPreview();framing=nil;spaceHeld=false;cropping=false;endGesture()
            }
        }
    }
    @Published var outputDone=0
    @Published var outputCount=0
    var outputTask:Task<Void,Never>?
    @Published var navigation=Navigation()
    @Published var session=EditingSession()
    var requestedCard:URL?
    @Published var reviewOriginal=false
    @Published var reviewPage:Int?
    @Published var homePreview:URL?
    var homePhotos:[Photo] {photoLibrary.home}
    func moveHomePreview(_ delta:Int) {
        let list=homePhotos
        guard let i=list.firstIndex(where:{$0.url==homePreview}),list.indices.contains(i+delta) else {return}
        homePreview=list[i+delta].url
    }

    // 临时解除会隐藏目标的筛选；用户主动改动筛选后，以新条件为准。
    private var savedLookFilter:(query:String,favorites:Bool,selection:URL?,filter:LookFilter?)?
    func openHomePreset(_ preset:Preset) {
        if !visiblePresets.contains(where:{$0.id==preset.id}) {
            let saved=(looks.query,looks.favorites,looks.selection,looks.filter)
            looks.query="";looks.favorites=false;looks.filter=nil
            savedLookFilter=saved
        }
        looks.tab="本地预设"
        looks.selection=preset.id
        visit(.area(.looks))
    }
    @Published var cardModels=CardModelMemory()
    @Published var media=[MountedMedia]()
    @Published var photoCards=[CardTarget]()
    @Published var photoCard:CardTarget?
    @Published var cardState=GalleryState()
    @Published var cardContent=PhotoLibrary(Library()) {didSet{cardResults=nil}}
    @Published var cardImported=Set<URL>() {didSet{if cardState.onlyNew {cardResults=nil}}}
    @Published var cardReading=false
    @Published var cardError:String?
    @Published var cardRefresh=UUID()
    var cardScanID=UUID()
    var cardSnapshot:CardPhotos?
    var cardLoaded:UUID?
    var checkedLocal=[Photo]()
    var importingCard:CardTarget?
    var cardResults:GalleryResults?
    @Published var allPhotos=GalleryState()
    @Published var starred=GalleryState()
    private var beforeTransfer:LookState?
    @Published var cameraSelection:S9Selection? {
        didSet {
            if cameraSelection==nil,let previous=beforeTransfer {
                beforeTransfer=nil
                looks=previous
            }
        }
    }
    var returnToCamera=false
    func beginCameraSelection(_ rows:[Entry]) {
        returnToCamera = section == .camera
        if beforeTransfer==nil {beforeTransfer=looks}
        looks=LookState()
        cameraSelection=S9Selection(rows:rows,styles:localSources.compactMapValues(\.style))
        if returnToCamera {visit(.area(.looks))}
    }
    func endCameraSelection() {
        let back=returnToCamera && cameraSelection != nil
        returnToCamera=false;cameraSelection=nil
        if back && section == .looks {navigate(forward:false)}
    }
    @Published var looks=LookState() {
        didSet {
            if looks.query != oldValue.query || looks.favorites != oldValue.favorites || looks.filter != oldValue.filter {savedLookFilter=nil}
        }
    }
    @Published var previewBack:String?
    @Published var cropping=false
    @Published var spaceHeld=false
    @Published var framing:Int?
    func viewfinder(_ index:Int) {
        guard let p=current,p.page.items.indices.contains(index),p.page.items[index].role=="camera",
              p.page.items[index].hidden != true,!p.cameraMissing(at:index) else {return}
        selectLayer(index)
        framing=index
    }
    @Published var hoverLayout:String?
    private var sessions:[UUID:EditingSession]=[:]
    @Published var cameraSource:CameraSource? {
        didSet {
            if let old=oldValue,old.temporary,old.id != cameraSource?.id {DirectCamera.removeTemporary(old.url)}
        }
    }
    let availability=GalleryAvailability()
    @Published var volumeGeneration=0
    var photoIndex:PhotoLibrary?
    var lastResults:GalleryResults?
    @Published var library = Library() {
        didSet {photoIndex=nil;lastResults=nil}
    }
    @Published var error: String?
    @Published var progress: String?
    @Published var importStatus:String?
    var importTask:Task<PhotoIngest.Result,Error>?
    @Published var info: String?
    var activeLayer:Int? {
        get {session.activeLayer}
        set {clearPreview();framing=nil;session.activeLayer=newValue}
    }
    @Published var showSidebar = true
    @Published var showExport = false
    @Published var organizeLUTs=false
    var past:[Project] {batch?.undo.map{$0.projects[$0.index]} ?? session.past}
    var future:[Project] {batch?.redo.map{$0.projects[$0.index]} ?? session.future}
    let layouts = Layout.catalog + Layout.prints + Layout.editions
    let files = LibraryFiles.live
    let backs = CameraBack.available
    private(set) var readOnly = false
    private var changed = false
    private var pending: DispatchWorkItem?
    private var lastChange = Date.distantPast
    private var group = ""
    var current: Project? { batch?.current ?? library.projects.first { $0.id == library.active } }
    // 保留旧稿的原始记录，不把应用内置样片当作用户创作。
    var projects:[Project] {library.projects.filter{!$0.photos.allSatisfy(\.isBundledAsset)}}
    init() {
        do {
            library = try Library.read(files)
            do {try PhotoRelink.finishPending(files,library:&library)}
            catch {self.error="未能完成原片定位。"+error.localizedDescription}
        } catch {
            readOnly = true
            self.error = "无法载入本地数据。为保护已有文件，已停止写入。\n" + error.localizedDescription
        }
    }
    func saveSoon() {
        changed = true
        pending?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.flush() }
        pending = item
        DispatchQueue.main.asyncAfter(deadline:.now()+0.4,execute:item)
    }
    func flush() {
        guard changed && !readOnly else { return }
        do { try library.save(files); changed=false }
        catch { self.error = "保存失败，修改仍保留在当前窗口。\n" + error.localizedDescription }
    }
    func clearPreview() {
        previewBack=nil;hoverLayout=nil
    }
    func arrive() {
        if section != .camera {cameraSource=nil}
        cardState.preview=false
        if section != .looks {cameraSelection=nil;returnToCamera=false}
        // 从相机暂时进入本地多选时复用已读的缩略图。取消即可原位返回。
        if section != .camera && !(section == .looks && returnToCamera && cameraSelection != nil) {
            DirectCamera.shared.hideGrid()
        }
        clearPreview()
        homePreview=nil
        if section != .home {modelSession.catalog=nil}
        if section != .looks && looks.inspected != nil {looks.closeDetail()}
        if section != .looks,let saved=savedLookFilter {
            if looks.query.isEmpty && !looks.favorites {
                looks.query=saved.query;looks.favorites=saved.favorites;looks.selection=saved.selection;looks.filter=saved.filter
            }
            savedLookFilter=nil
        }
        spaceHeld=false;cropping=false;framing=nil
        group=""
        previewBack=nil
        allPhotos.preview=false
        starred.preview=false
        if !editing && section == .gallery {gallery.prune(galleryResults.urls)}
        guard case let .project(id)=destination, let index=library.projects.firstIndex(where:{$0.id==id}) else {return}
        if let previous=library.active, previous != id {
            sessions[previous]=session
            if sessions.count>10,let stale=library.projects.reversed().first(where: {sessions[$0.id] != nil && $0.id != id}) {
                sessions[stale.id]=nil
            }
        }
        if library.active != id {
            session=sessions.removeValue(forKey:id) ?? EditingSession()
            library.active=id
        }
        if index>0 {
            let project=library.projects.remove(at:index)
            library.projects.insert(project,at:0)
        }
        saveSoon()
    }
    func stepPage(_ delta:Int) {
        guard editing,let i=library.projects.firstIndex(where:{$0.id==library.active}),
              library.projects[i].pages.indices.contains(library.projects[i].index+delta) else {return}
        activeLayer=nil
        group=""
        library.projects[i].index+=delta
        saveSoon()
    }
    func start(_ photos:[Photo]) {
        guard !photos.isEmpty else {return}
        let project=Project(photos:photos)
        library.projects.insert(project,at:0)
        open(project.id)
        if photos.count==1 && project.page.items.count==1 {
            session.layersVisible=false
        }
    }
    func endGesture() { group="" }
    func edit(group key: String = "", _ body:(inout Project)->Void) {
        if let draft=batch {
            objectWillChange.send()
            draft.edit(newGroup:key.isEmpty || key != group || (!key.hasPrefix("gesture-") && Date().timeIntervalSince(lastChange)>0.55),body)
            group=key;lastChange=Date()
            return
        }
        guard editing,let n=library.projects.firstIndex(where:{ $0.id==library.active }) else { return }
        var project=library.projects[n]
        body(&project)
        guard project != library.projects[n] else { return }
        if key.isEmpty || key != group || (!key.hasPrefix("gesture-") && Date().timeIntervalSince(lastChange)>0.55) {
            session.past.append(library.projects[n]); if past.count>50 { session.past.removeFirst() }
        }
        group=key; lastChange=Date(); session.future=[]
        library.projects[n]=project
        if let index=framing, !project.page.items.indices.contains(index) || project.page.items[index].role != "camera" || project.page.items[index].hidden==true || project.cameraMissing(at:index) {framing=nil}
        saveSoon()
    }
    func history(redo:Bool) {
        if let draft=batch {
            activeLayer=nil;endGesture();clearPreview()
            draft.history(redo:redo)
            return
        }
        guard editing,let n=library.projects.firstIndex(where:{$0.id==library.active}) else { return }
        if redo, let next=session.future.popLast() { session.past.append(library.projects[n]);library.projects[n]=next }
        else if !redo, let previous=session.past.popLast() { session.future.append(library.projects[n]);library.projects[n]=previous }
        else {return}
        activeLayer=nil;group="";saveSoon()
    }
    var choosePhotoDestination:()->URL? = {
        let panel=NSOpenPanel()
        panel.canChooseFiles=false;panel.canChooseDirectories=true;panel.canCreateDirectories=true
        panel.title="保存新相片";panel.prompt="保存到此处"
        panel.directoryURL=FileManager.default.urls(for:.picturesDirectory,in:.userDomainMask).first
        return panel.runModal() == .OK ? panel.url:nil
    }

    func importPictures(make: Bool = false, append: Bool = false, replace:Int? = nil, urls:[URL]? = nil, fromCard:URL?=nil, listing:CardPhotos?=nil) {
        guard progress==nil,!readOnly else {return}
        let inputs:[URL]
        var copyFiles=false
        if let urls = urls { inputs=urls }
        else {
            let panel=NSOpenPanel()
            panel.allowsMultipleSelection = replace == nil
            panel.canChooseDirectories = replace == nil
            panel.allowedContentTypes = [.image,.rawImage]
            let choice=NSButton(checkboxWithTitle:"复制到指定文件夹",target:nil,action:nil)
            if replace==nil && !append && !make {panel.accessoryView=choice}
            panel.prompt = replace == nil ? "导入" : "替换"
            guard panel.runModal() == .OK else { return }
            copyFiles=choice.state == .on
            inputs=panel.urls
        }
        let roots=listing==nil ? Set(inputs.compactMap(PhotoIngest.cameraVolume)):Set<URL>()
        guard roots.count<=1 else {error="请逐张存储卡选择保存位置";return}
        let source=fromCard ?? roots.first
        var folder:URL?
        if source != nil || copyFiles {
            guard let selected=choosePhotoDestination() else {return}
            if let source=source,!FileManager.default.isReadableFile(atPath:source.path) {error="存储卡已移除";return}
            folder=selected
        }
        ingest(inputs,folder:folder,card:source,make:make,append:append,replace:replace,listing:listing)
    }

    func ingest(_ inputs:[URL],folder:URL?=nil,card:URL?=nil,make:Bool=false,append:Bool=false,replace:Int?=nil,listing:CardPhotos?=nil) {
        guard progress==nil,!readOnly else {return}
        let target=library.active,origin=destination
        let existing=photoLibrary.sources,libraryFiles=files
        progress="正在读取相片";importStatus="正在扫描相片";info=nil
        let work=Task.detached(priority:.userInitiated) { () throws -> PhotoIngest.Result in
            if let listing=listing {
                guard listing.target.root==card else {throw failure("存储卡已更换")}
                try listing.validate(inputs)
            }
            var ingest=try PhotoIngest(existing:existing,destination:folder,card:card,evidence:PhotoEvidence.read(libraryFiles))
            var last=Date.distantPast
            let result=ingest.run(inputs) {i,n in
                if Date().timeIntervalSince(last)>0.12 {
                    last=Date()
                    Task { @MainActor in
                        if self.importTask != nil {self.importStatus="导入 \(i+1) / \(n)"}
                    }
                }
            }
            return result
        }
        importingCard=listing?.target
        importTask=work
        Task {
            defer {progress=nil;importStatus=nil;importTask=nil;importingCard=nil}
            let outcome:PhotoIngest.Result
            do {outcome=try await work.value} catch {self.error=error.localizedDescription;return}
            var parts=[String]()
            if outcome.cancelled {parts.append("已取消")}
            if !outcome.added.isEmpty {parts.append("新增 \(outcome.added.count) 张")}
            if !outcome.updates.isEmpty {parts.append("更新 \(outcome.updates.count) 张")}
            if outcome.skipped>0 {parts.append("已跳过 \(outcome.skipped) 张重复相片")}
            if outcome.failed>0 {parts.append("\(outcome.failed) 个文件未导入")}
            if !parts.isEmpty {info=parts.joined(separator:" · ")}
            if let message=outcome.issue {error=message}
            let photos=outcome.photos
            guard !photos.isEmpty else {
                if !outcome.cancelled && outcome.issue==nil {error="没有找到可解码的相片。"}
                return
            }
            let changes=outcome.added+Array(outcome.updates.values)
            if !changes.isEmpty {
                let pathsChanged=outcome.updates.contains{$0.key != $0.value.url}
                if pathsChanged {
                    flush()
                    var updated=library
                    outcome.merge(into:&updated)
                    do {try RelinkBackup.commit(library,updated,in:files);library=updated}
                    catch {self.error=error.localizedDescription;return}
                } else {
                    outcome.merge(into:&library)
                    saveSoon()
                }
                let files=files
                Task.detached(priority:.utility) {await EvidenceWriter.shared.update(changes,files,known:outcome.verified)}
            }
            if let listing=listing {
                if cardSnapshot?.target==listing.target {
                    cardImported.formUnion(outcome.resolvedSources)
                    if cardLoaded==cardRefresh {checkedLocal=photoLibrary.sources}
                    if !cardState.preview {cardState.prune(cardState.selected.filter{!outcome.resolvedSources.contains($0)})}
                }
                return
            }
            guard !outcome.cancelled,origin==destination else {return}
            if !append && replace==nil && !make {
                guard !changes.isEmpty else {return}
                chooseCard(nil)
                allPhotos.query="";allPhotos.filterRaw=false;allPhotos.editedOnly=false;allPhotos.cameraModel=nil
                allPhotos.selectAll(changes.map(\.url))
                visit(.area(.gallery))
            }
            if make { start(photos) }
            else if (replace != nil || append) && (target != library.active || !editing) {
                info="已导入相片库。当前作品已切换，未改动作品。"
            } else if let slot=replace, target == library.active {
                edit { p in
                    guard p.photos.indices.contains(slot) else { return }
                    p.photos[slot]=photos[0]
                    p.cameraIDs[slot] = CameraBack.match(photos[0].model)
                }
            } else if append && target==library.active {
                edit { p in
                    let first=p.photos.count
                    p.photos += photos; p.grades += photos.map { _ in Grade() }
                    p.cameraIDs += photos.map { CameraBack.match($0.model) }
                    if p.template=="原幅" {
                        var extra = Project.originals(photos)
                        for i in extra.indices { extra[i].items[0].source=first+i }
                        p.pages += extra
                    }
                }
            }
            saveSoon()
        }
    }
    func importPresets(_ urls:[URL]? = nil, apply:Bool = false) {
        guard progress==nil,!readOnly else {return}
        let input:[URL]
        if let urls = urls { input=urls } else {
            let panel=NSOpenPanel()
            panel.allowsMultipleSelection=true
            panel.allowedContentTypes=["cube","vlt","s5l"].compactMap { UTType(filenameExtension:$0) }
            panel.prompt="导入 LUT"
            guard panel.runModal() == .OK else { return }
            input=panel.urls
        }
        let location=files, target=library.active, previous=library.presets
        progress="正在校验 LUT"
        Task {
            let (valid,messages) = await Task.detached(priority:.userInitiated) { () -> ([Preset],[String]) in
                var valid:[Preset]=[], messages:[String]=[]
                var known=[String:Preset]()
                for preset in previous {
                    if let digest=preset.snapshotKey {known[digest]=preset}
                }
                for file in input {
                    do {
                        let dst=try location.storeLUT(file)
                        if let match=known[dst.lastPathComponent] {valid.append(match);continue}
                        let name = file.pathExtension.lowercased()=="s5l" ? try Slot.read(dst).name : file.stem
                        let item=Preset(name:name,url:dst)
                        known[dst.lastPathComponent]=item
                        valid.append(item)
                    } catch { messages.append(file.lastPathComponent+" · "+error.localizedDescription) }
                }
                return (valid,messages)
            }.value
            var known=Set(library.presets.map(\.id))
            let additions=valid.filter {known.insert($0.id).inserted}
            library.presets.append(contentsOf:additions)
            let skipped=valid.count-additions.count
            if !apply && batch==nil && !valid.isEmpty {
                if additions.isEmpty {info="LUT 已在本地"}
                else if skipped>0 {info="新增 \(additions.count) 个 LUT · 已跳过 \(skipped) 个重复文件"}
                else if section == .camera {info="已加入 \(additions.count) 个 LUT"}
            }
            progress=nil
            if !messages.isEmpty { error=messages.prefix(6).joined(separator:"\n") }
            if batch != nil,let preset=valid.first {use(preset)}
            else if apply, editing, target==library.active, let preset = valid.first { use(preset) }
            else if !apply,let preset=additions.first,section != .camera {
                looks.tab="本地预设"; looks.favorites=false;looks.query="";looks.filter=nil;looks.selection=preset.id
                visit(.area(.looks))
            }
            saveSoon()
        }
    }
    var slot:Int {
        guard let p=current else { return 0 }
        if let i=activeLayer, p.page.items.indices.contains(i),let n=p.page.items[i].source { return n }
        return p.page.items.first(where: { $0.source != nil })?.source ?? 0
    }
    func use(_ preset:Preset) {
        if !editing,let id=library.active {open(id)}
        applyLUT(preset)
        session.inspectorVisible=true
    }
    func applyLUT(_ preset:Preset?,allPages:Bool=false) {
        clearPreview()
        func applying(_ old:Grade)->Grade {
            guard let preset=preset else {return Grade()}
            var next=old
            next.look=preset.name;next.lut=preset.url
            return next
        }
        if let draft=batch {
            objectWillChange.send()
            var jobs=draft.results
            for i in jobs.indices {jobs[i].grades[0]=applying(jobs[i].grades[0])}
            draft.commit(jobs,newGroup:true)
            endGesture()
        } else {
            let source=slot
            edit {project in
                for i in project.grades.indices where allPages || source==i {
                    project.grades[i]=applying(project.grades[i])
                }
            }
        }
        if preset==nil {session.compare=false}
    }
    func apply(_ layout:Layout?) {
        clearPreview();session.compare=false
        session.pan = .zero
        session.zoom=1
        let source=slot
        activeLayer=nil
        let kit=modelSession.kit,renderBacks=backs.isEmpty
        if let draft=batch {
            var jobs=draft.results
            for i in jobs.indices {
                jobs[i].apply(layout)
                jobs[i].setDevice(kit,renderBacks:renderBacks)
            }
            draft.commit(jobs,newGroup:true)
            endGesture()
            return
        }
        edit {
            $0.apply(layout)
            $0.setDevice(kit,renderBacks:renderBacks)
            if layout==nil || layout?.category=="智能模板" || layout?.category=="摄影排版" { $0.index=min(source,$0.pages.count-1) }
        }
    }
    func export(_ format:Output,_ scale:Int) {
        guard let p=current else {return}
        let panel=NSSavePanel()
        panel.allowedContentTypes=[format.type]
        panel.nameFieldStringValue=p.name.replacingOccurrences(of:"/",with:"-")+"."+format.rawValue
        guard panel.runModal() == .OK, let url=panel.url else {return}
        progress="正在导出"
        Task {
            defer { progress=nil }
            do {
                var sources=Set(library.photos.map(\.url))
                for work in library.projects { sources.formUnion(work.photos.map(\.url)) }
                guard !sources.contains(url) && url != files.manifest else { throw failure("请另选文件名，不能覆盖原片或相片库。") }
                try await Task.detached { try format.export(p,at:url,scale:scale) }.value
                NSWorkspace.shared.activateFileViewerSelecting([url])
            } catch { self.error=error.localizedDescription }
        }
    }
    func importFromHome() {
        let panel=NSOpenPanel()
        panel.allowsMultipleSelection=true
        panel.canChooseDirectories=true
        panel.allowedContentTypes=[.image,.rawImage,.json]+["cube","vlt","s5l"].compactMap{UTType(filenameExtension:$0)}
        panel.prompt="导入"
        guard panel.runModal() == .OK else {return}
        let urls=panel.urls
        let groups=Dictionary(grouping:urls) { url -> String in
            if url.hasDirectoryPath {return "image"}
            switch url.pathExtension.lowercased() {
            case "json":return "design"
            case "cube","vlt","s5l":return "preset"
            default:return "image"
            }
        }
        guard groups.count==1 else {error="请分别导入相片、LUT 和设计文件。";return}
        if let designs=groups["design"] {for url in designs {readDesign(url)}}
        else if let colors=groups["preset"] {importPresets(colors)}
        else {importPictures(urls:urls)}
    }
    func openDesign() {
        let panel=NSOpenPanel()
        panel.allowedContentTypes=[.json]
        guard panel.runModal() == .OK,let url=panel.url else {return}
        readDesign(url)
    }
    private func readDesign(_ url:URL) {
        do {
            var p=try JSONDecoder().decode(Project.self,from:Data(contentsOf:url))
            try p.validate()
            p.id=UUID()
            library.projects.insert(p,at:0)
            open(p.id)
        } catch { self.error="无法打开设计文件。"+error.localizedDescription }
    }
}
