import SwiftUI
import ImageCaptureCore

// 被动监听设备。相机页短时读取预览，写入前重新打开并核对设备和目录。
final class DirectCamera:NSObject,ObservableObject,ICDeviceBrowserDelegate {
    static let shared=DirectCamera()
    private let browser=ICDeviceBrowser()
    @Published private var camera:ICCameraDevice?
    @Published private(set) var firmware:String?
    @Published private(set) var status:String?
    @Published private(set) var rows:[Entry]?
    @Published private(set) var busy=false
    @Published private(set) var saved:URL?
    @Published private(set) var progress:String?
    @Published private(set) var grid=[Int:CameraLook]()
    @Published private(set) var snapshot:URL?
    @Published private(set) var writing=false
    private weak var selecting:Store?
    private var writer:S9Writer?
    @Published private(set) var previewParent:URL?
    @Published private(set) var streaming=false
    @Published private(set) var textures=[Int:CameraLook]()
    private var textureCache:CameraTexture.Cache?
    private var prioritySlot:Int?
    private var preferredSlots=[Int]()
    func visibleSlot(_ slot:Int,visible:Bool) {
        preferredSlots.removeAll{$0==slot}
        if visible {preferredSlots.append(slot)}
    }
    func preview(_ slot:Int)->CameraLook? {grid[slot] ?? textures[slot]}
    private var loadedVersion:String?
    private var showing=false
    private weak var comparisonStore:Store?
    private var singleEntry:Entry?
    private var temporaryFolder:URL?
    private var destination:URL?
    private var job:S9Backup?
    private var hashes=[String]()
    private var transaction=0
    private var runID=UUID()
    private var attached=[ICCameraDevice]()
    private static func identify(_ device:ICCameraDevice)->CameraConnection? {
        CameraConnection.identify(vendor:Int(device.usbVendorID),product:Int(device.usbProductID),name:device.name ?? "")
    }
    private var connection:CameraConnection? {camera.flatMap(Self.identify)}
    var connectionID:ObjectIdentifier? {camera.map(ObjectIdentifier.init)}
    var model:String? {connection?.model}
    var mode:String {connection?.mode.rawValue ?? ""}
    var canRead:Bool {connection.map{$0.mode != .unknown} ?? false}
    override init() {
        super.init()
        browser.delegate=self
        browser.start()
    }
    func deviceBrowser(_ browser:ICDeviceBrowser,didAdd device:ICDevice,moreComing:Bool) {
        guard let cam=device as? ICCameraDevice else {return}
        DispatchQueue.main.async {
            guard Self.identify(cam) != nil,!self.attached.contains(where:{$0===cam}) else {return}
            self.attached.append(cam)
            if self.camera==nil || (!self.canRead && Self.identify(cam)?.mode != .unknown) {self.camera=cam}
        }
    }
    func deviceBrowser(_ browser:ICDeviceBrowser,didRemove device:ICDevice,moreGoing:Bool) {
        DispatchQueue.main.async {
            self.attached.removeAll{$0===device}
            guard self.camera===device else {return}
            self.runID=UUID();self.camera=nil;self.firmware=nil;self.status=nil;self.rows=nil;self.busy=false
            self.destination=nil;self.job=nil;self.progress=nil;self.saved=nil
            if self.writing {self.selecting?.error="相机已断开，传输已停止。请重连查看机内 LUT"}
            self.selecting?.endCameraSelection();self.selecting=nil
            self.writer?.interrupt();self.writer=nil;self.writing=false
            self.discardGrid()
            self.clearTemporary()
            self.camera=self.attached.first(where:{Self.identify($0)?.mode != .unknown}) ?? self.attached.first
        }
    }
    private static var cache:URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("LUMIX-S9-Compare",isDirectory:true)
    }
    static func removeTemporary(_ folder:URL) {
        let parent=folder.deletingLastPathComponent().resolvingSymlinksInPath()
        guard UUID(uuidString:parent.lastPathComponent) != nil,
              parent.deletingLastPathComponent().path==cache.resolvingSymlinksInPath().path else {return}
        try? FileManager.default.removeItem(at:parent)
    }
    private func clearTemporary() {
        if let parent=temporaryFolder {Self.removeTemporary(parent.appendingPathComponent("snapshot"))}
        temporaryFolder=nil;comparisonStore=nil;singleEntry=nil
    }
    func compare(_ store:Store,entry:Entry?=nil) {
        if let entry=entry,(!entry.exportable || rows?.contains(entry) != true) {return}
        guard let cam=camera,!busy,!cam.hasOpenSession,rows?.contains(where:\.exportable)==true else {return}
        do {
            let parent=Self.cache.appendingPathComponent(UUID().uuidString,isDirectory:true)
            try FileManager.default.createDirectory(at:parent,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
            temporaryFolder=parent;comparisonStore=store;singleEntry=entry
            read(backupTo:parent)
        } catch {status=error.localizedDescription}
    }
    func pickFolder() {
        let panel=NSOpenPanel()
        panel.canChooseDirectories=true;panel.canChooseFiles=false;panel.canCreateDirectories=true
        panel.prompt="备份";panel.allowsMultipleSelection=false
        guard panel.runModal() == .OK,let url=panel.url else {return}
        read(backupTo:url)
    }
    func read(backupTo parent:URL?=nil) {
        guard canRead,let cam=camera,!busy else {return}
        guard !cam.hasOpenSession else {status="相机正在使用中";return}
        guard parent==nil || rows?.contains(where:\.exportable)==true else {return}
        destination=parent;job=nil;hashes=[];transaction=0
        if temporaryFolder==nil {saved=nil}
        busy=true;status=nil;progress=nil
        if parent==nil {firmware=nil}
        let id=UUID();runID=id
        cam.requestOpenSession(options:nil){err in DispatchQueue.main.async {
            guard self.runID==id else {if err==nil {cam.requestCloseSession()};return}
            if let err=err {self.clearTemporary();self.busy=false;self.runID=UUID();self.status=err.localizedDescription;return}
            guard cam.capabilities.contains(ICDeviceCapability.cameraDeviceCanAcceptPTPCommands.rawValue) else {
                self.finish(cam,"系统未提供 PTP 访问");return
            }
            self.fetch(cam,id,.info)
        }}
        DispatchQueue.main.asyncAfter(deadline:.now()+18) {
            if self.runID==id && self.busy && self.transaction==0 {self.finish(cam,"读取超时")}
        }
    }
    private func finish(_ cam:ICCameraDevice,_ problem:String?) {
        if temporaryFolder != nil {clearTemporary()}
        else if problem != nil,let backup=job {saved=backup.directory}
        status=problem;runID=UUID();destination=nil;job=nil;progress=nil
        if cam.hasOpenSession {cam.requestCloseSession(options:nil){_ in }}
        busy=false
    }
    private func fetch(_ cam:ICCameraDevice,_ id:UUID,_ request:Read) {
        transaction+=1
        let tid=transaction
        DispatchQueue.main.asyncAfter(deadline:.now()+60) {
            if self.runID==id && self.transaction==tid {self.finish(cam,"读取超时")}
        }
        guard let cmd=try? request.command(tid) else {finish(cam,"不支持的请求");return}
        cam.requestSendPTPCommand(cmd,outData:nil) {a,b,error in DispatchQueue.main.async {
            guard self.runID==id,self.camera===cam,self.transaction==tid else {return}
            do {
                if let error=error {throw error}
                let data=try Read.payload(a,b)
                switch request {
                case .info:
                    self.firmware=try Read.identity(data).1
                    guard self.connection?.permitsCatalog(self.firmware)==true else {self.finish(cam,"当前固件和连接模式不支持读取机内 LUT");return}
                    self.fetch(cam,id,.catalog)
                case .catalog:
                    let latest=try Read.entries(data)
                    if let job=self.job {
                        guard self.rows==latest else {
                            self.rows=latest
                            self.finish(cam,"机内目录已更新，请重新读取")
                            return
                        }
                        try job.finalize(self.hashes,current:self.singleEntry.map{[$0]} ?? latest)
                        if let store=self.comparisonStore {
                            self.comparisonStore=nil;self.temporaryFolder=nil;self.singleEntry=nil
                            store.cameraSource=CameraSource(url:job.directory,temporary:true)
                        } else if self.temporaryFolder==nil {self.saved=job.directory}
                        self.finish(cam,nil)
                    } else if let parent=self.destination {
                        guard self.rows==latest else {
                            self.rows=latest
                            self.finish(cam,"机内目录已更新，请确认后重新备份")
                            return
                        }
                        let backup=try S9Backup(self.singleEntry.map{[$0]} ?? latest,parent:parent)
                        self.job=backup
                        self.nextFile(cam,id,backup)
                    } else {
                        self.rows=latest
                        self.finish(cam,nil)
                    }
                case .file(let entry):
                    guard let job=self.job else {throw Fault.unsupported}
                    let bytes=try Read.fileData(data)
                    Task { @MainActor in
                        do {
                            let line=try await Task.detached(priority:.userInitiated) {
                                try job.save(bytes,entry:entry)
                            }.value
                            guard self.runID==id,self.camera===cam else {return}
                            self.hashes.append(line)
                            self.nextFile(cam,id,job)
                        } catch {
                            if self.runID==id {self.finish(cam,"备份中断 · "+error.localizedDescription)}
                        }
                    }
                }
            } catch Fault.rejected(let code) {
                self.finish(cam,String(format:"%@ · 0x%04X",self.job != nil ? "备份中断":(tid==1 ? "未能读取机身信息":"机身未返回 LUT 目录"),code))
            } catch is Fault {self.finish(cam,"未能读取相机响应")}
            catch {self.finish(cam,error.localizedDescription)}
        }}
    }
    private func nextFile(_ cam:ICCameraDevice,_ id:UUID,_ job:S9Backup) {
        progress="\(hashes.count) / \(job.users.count)"
        if hashes.count==job.users.count {fetch(cam,id,.catalog)}
        else {fetch(cam,id,.file(job.users[hashes.count]))}
    }
}


extension DirectCamera {
    var lab:Bool {connection?.mode == .lab}
    var sourceURL:URL? {previewParent?.appendingPathComponent("grid",isDirectory:true)}
    var writable:Bool {lab && firmware=="2.1" && !writing && ((!busy && snapshot != nil) || streaming)}
    func prioritize(_ slot:Int) {if grid[slot]==nil {prioritySlot=slot}}
    func discardGrid() {
        if let root=sourceURL {Self.removeTemporary(root)}
        previewParent=nil;grid=[:];snapshot=nil;prioritySlot=nil;streaming=false;loadedVersion=nil
        textureCache=nil;textures=[:]
    }
    @MainActor func showGrid() {
        showing=true
        if lab && !busy && snapshot==nil {refreshGrid(force:false)}
    }
    func hideGrid() {
        showing=false
        // 相机仍在线时保留本次连接的预览。再次进入先取目录，不重复读取未变化的文件。
        snapshot=nil
    }
    private func previewDirectory() throws->URL {
        if let folder=sourceURL {return folder}
        let parent=Self.cache.appendingPathComponent(UUID().uuidString,isDirectory:true)
        let folder=parent.appendingPathComponent("grid",isDirectory:true)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        previewParent=parent
        return folder
    }
    private func updateGrid(_ entries:[Entry],explicitMove:Bool=false) {
        var next=[Int:CameraLook]()
        for row in entries where row.exportable {
            let match=grid[row.position]
            if let value=match,value.entry==row {next[row.position]=value}
            else if explicitMove {
                let matches=grid.values.filter{$0.name==row.name && $0.entry.style==row.style}
                if matches.count==1,let value=matches.first {next[row.position]=value.relabel(row)}
            }
        }
        let keep=Set(next.values.map(\.file))
        for old in grid.values where !keep.contains(old.file) {try? FileManager.default.removeItem(at:old.file)}
        let present=Set(entries.filter(\.exportable).map(\.position))
        for slot in Set(grid.keys).union(textures.keys).subtracting(present) {textureCache?.remove(slot)}
        textures=textures.filter {entries.contains($0.value.entry)}
        grid=next;rows=entries
    }
    private func put(_ item:CameraLook) {
        let old=grid[item.id]
        grid[item.id]=item
        if textures[item.id] != nil {textures[item.id]=nil}
        if let old=old,old.file != item.file {try? FileManager.default.removeItem(at:old.file)}
    }
    @MainActor func refreshGrid(notice:String?=nil,force:Bool=true) {
        guard canRead,let cam=camera,!busy,!writing else {return}
        showing=true
        let id=UUID();runID=id
        let session=S9Writer(cam){[weak self] in self?.camera===cam && self?.runID==id}
        writer=session;status=notice;busy=true;snapshot=nil
        Task {
            defer {
                session.close()
                if runID==id {busy=false;writer=nil;progress=nil;streaming=false}
            }
            do {
                for _ in 0..<30 where cam.hasOpenSession {try? await Task.sleep(nanoseconds:50_000_000)}
                guard showing,runID==id else {return}
                let version=try await session.previewSession()
                guard runID==id else {return}
                firmware=version
                guard connection?.permitsCatalog(version)==true else {throw failure("当前固件和连接模式不支持读取机内 LUT")}
                let entries=try Read.entries(try await session.read(.catalog))
                guard runID==id else {return}
                if version != loadedVersion {discardGrid();loadedVersion=version}
                let folder=try previewDirectory()
                updateGrid(entries)
                let identity=[cam.serialNumberString,cam.persistentIDString].compactMap{$0}.first{!$0.isEmpty}
                let cache=CameraTexture.Cache(device:identity,version:version)
                textureCache=cache
                let pending=entries.filter{$0.exportable && grid[$0.position]==nil}
                if !pending.isEmpty,let cache=cache {
                    let hits=await Task.detached(priority:.userInitiated) {
                        pending.compactMap {cache.read($0)}
                    }.value
                    guard runID==id else {return}
                    textures=Dictionary(uniqueKeysWithValues:hits.map{($0.id,$0)})
                }
                var remaining=entries.filter{$0.exportable && (force || grid[$0.position]==nil)}
                let total=remaining.count
                streaming = !force && total>0
                while !remaining.isEmpty {
                    guard showing,runID==id,!writing else {return}
                    let wanted=Set(preferredSlots)
                    let index=remaining.firstIndex{$0.position==prioritySlot}
                        ?? remaining.firstIndex{wanted.contains($0.position) && textures[$0.position]==nil}
                        ?? remaining.firstIndex{textures[$0.position]==nil}
                        ?? remaining.firstIndex{wanted.contains($0.position)} ?? 0
                    prioritySlot=nil
                    let row=remaining.remove(at:index)
                    progress="\(total-remaining.count) / \(total)"
                    let bytes=try await session.file(row)
                    guard runID==id else {return}
                    let item=try await CameraLook.preview(row,bytes:bytes,folder:folder)
                    guard runID==id else {return}
                    let unchanged=textures[row.position]?.digest == item.digest
                    put(item)
                    if !unchanged,let cache=cache {
                        await Task.detached(priority:.utility){cache.store(item)}.value
                    }
                }
                guard showing,runID==id,!writing else {return}
                if total>0 {
                    let result=try Read.entries(try await session.read(.catalog))
                    guard runID==id else {return}
                    guard result==entries else {
                        updateGrid(result)
                        throw failure("机内目录已变化，请刷新")
                    }
                }
                if showing && !writing {snapshot=folder}
            } catch {
                if runID==id {status=[notice,Self.reason(error)].compactMap{$0}.joined(separator:" · ")}
            }
        }
    }
    static func reason(_ error:Error)->String {
        switch error {
        case Fault.malformed:return "相机响应不完整，请重新读取"
        case Fault.unsupported:return "该设备或模式暂不支持"
        case Fault.protectedEntry:return "不能修改固定项"
        case Fault.rejected(let code):return String(format:"相机返回 0x%04X，请刷新",code)
        default:return error.localizedDescription
        }
    }
    // 只从当前相机的已核验目录发起选择。提交前重新核对槽位。
    @MainActor func selectLocal(_ store:Store) {
        guard writable,!store.readOnly,store.section == .camera,let entries=rows else {return}
        selecting=store
        if streaming {showing=false}
        store.beginCameraSelection(entries)
    }
    @MainActor func sendSelected(_ store:Store) {
        guard let selection=store.cameraSelection,!selection.urls.isEmpty,selecting===store,
              !store.readOnly,lab,!busy,firmware=="2.1",let cam=camera else {return}
        let presets=store.localPresets
        let id=UUID();runID=id
        writing=true;busy=true;progress="正在检查"
        Task {
            do {
                let edits=try await Task.detached {try selection.plan(presets)}.value
                guard runID==id else {return}
                guard store.cameraSelection?.urls==selection.urls else {throw failure("选项已变化，未写入")}
                await perform(edits,expected:selection.rows,cam:cam,id:id,store:store,fromLocal:true)
            } catch {
                guard runID==id else {return}
                busy=false;writing=false;progress=nil;store.error=Self.reason(error)
                if showing && snapshot==nil {refreshGrid(force:false)}
            }
        }
    }
    @MainActor func apply(_ edit:S9Change,source:URL,store:Store) {
        guard writable,source==sourceURL,let cam=camera,let expected=rows,!store.readOnly else {
            status="预览已失效，请重新读取";return
        }
        do {_=try edit.packets(expected)} catch {status=Self.reason(error);return}
        let prior=runID
        let observed=textures.merging(grid){_,live in live}.mapValues(\.digest)
        writing=true;status=nil;selecting=store
        Task {
            // 当前 USB 请求结束后立即让出会话，不等待所有预览。
            while runID==prior && busy {try? await Task.sleep(nanoseconds:20_000_000)}
            guard runID==prior,camera===cam else {return}
            let id=UUID();runID=id;busy=true
            await perform([edit],expected:expected,cam:cam,id:id,store:store,fromLocal:false,hashes:observed)
        }
    }
    @MainActor private func perform(_ edits:[S9Change],expected:[Entry],cam:ICCameraDevice,id:UUID,store:Store,fromLocal:Bool,hashes:[Int:String]=[:]) async {
        let session=S9Writer(cam){[weak self] in self?.camera===cam && self?.runID==id}
        writer=session
        selecting=store
        var completed=0,current=expected
        var issue:String?
        do {
            for _ in 0..<30 where cam.hasOpenSession {try? await Task.sleep(nanoseconds:50_000_000)}
            try await session.open()
            for edit in edits {
                guard runID==id else {throw Fault.unsupported}
                let count=edits.count>1 ? " \(completed+1) / \(edits.count)":""
                var upload:(Entry,Data)?
                current=try await session.commit(edit,expected:current,known:hashes,progress:{[weak self] text in
                    if self?.runID==id {self?.progress=text+count}
                },received:{upload=($0,$1)})
                guard runID==id else {return}
                completed+=1
                let oldEntries=rows ?? []
                if case let .rename(pos,_)=edit,let entry=current.first(where:{$0.position==pos}),let old=preview(pos) {
                    store.library.relabelCover(old,to:entry.name)
                    store.saveSoon()
                }
                if case let .rename(pos,_)=edit,let entry=current.first(where:{$0.position==pos}),let cached=grid[pos] {
                    grid[pos]=cached.relabel(entry)
                }
                if case .move=edit {updateGrid(current,explicitMove:true)}
                else {updateGrid(current)}
                if let (row,bytes)=upload {
                    let folder=try previewDirectory()
                    let item=try await CameraLook.preview(row,bytes:bytes,folder:folder)
                    guard runID==id else {return}
                    loadedVersion=firmware
                    if case let .upload(input,_,_)=edit,
                       store.library.presets.contains(where:{$0.url==input.source}) {
                        store.library.linkCover(item,local:input.source)
                        store.saveSoon()
                    }
                    put(item)
                }
                if let cache=textureCache {
                    var changed=current.filter{!oldEntries.contains($0)}.compactMap{grid[$0.position]}
                    if let slot=upload?.0.position,let item=grid[slot],!changed.contains(where:{$0.id==slot}) {changed.append(item)}
                    let updates=changed
                    await Task.detached(priority:.utility){for item in updates {cache.store(item)}}.value
                }
            }
        } catch {
            issue=(completed>0 ? "已完成 \(completed) 项。":"")+Self.reason(error)
        }
        session.close()
        guard runID==id else {return}
        // 目录已逐项回读成功。删除只移除目标缓存，改名和排序复用原预览。
        snapshot=nil
        if fromLocal {store.endCameraSelection()}
        if let issue=issue {
            if store.section != .camera {store.error=issue}
        } else {store.info=fromLocal ? "已写入 \(completed) 个 LUT":"机内 LUT 已更新"}
        writer=nil;writing=false;progress=nil;busy=false
        if issue != nil {discardGrid()}
        guard showing || store.section == .camera else {return}
        if issue != nil || grid.count != current.filter(\.exportable).count || sourceURL==nil {
            refreshGrid(notice:issue,force:issue != nil)
        } else {snapshot=sourceURL}
    }
}

extension CameraLook {
    func relabel(_ row:Entry)->CameraLook {
        CameraLook(entry:row,file:file,digest:digest,grid:grid,style:style,status:status,local:local,effectID:effectID)
    }
    static func preview(_ row:Entry,bytes:Data,folder:URL) async throws->CameraLook {
        try await Task.detached(priority:.userInitiated) {
            let url=folder.appendingPathComponent(UUID().uuidString+".cube")
            try bytes.write(to:url,options:.withoutOverwriting)
            do {
                let cube=try colorCube(url)
                return CameraLook(entry:row,file:url,digest:contentHash(bytes),grid:cube.size,
                                  style:CubeStyle(bytes).declared,status:.new,local:nil,effectID:cube.effectID)
            } catch {try? FileManager.default.removeItem(at:url);throw error}
        }.value
    }
}
