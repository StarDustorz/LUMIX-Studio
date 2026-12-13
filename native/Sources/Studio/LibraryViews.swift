import SwiftUI

struct CameraPanel:View {
    @EnvironmentObject var store:Store
    @ObservedObject var usb=DirectCamera.shared
    var showDirect=true
    @State private var selected:String?
    private var direct:String? {showDirect ? usb.model:nil}
    private var active:MountedMedia? {
        MountedMedia.active(in:store.media,selected:selected,hasDirect:direct != nil)
    }
    private var root:URL? {active?.root}
    private var model:String? {active?.target.device}
    @State private var slots:[Slot]=[]
    @State private var exchange:[URL]=[]
    @State private var revision=UUID()
    @State private var bad:[String]=[]
    @State private var working=false
    @State private var exportTarget:CardTarget?
    @State private var cardIdentity:CardTarget?
    private func archive(_ volume: URL, restore: Bool) {
        guard let expected=cardIdentity,expected.root==volume else {store.error="存储卡已更换";return}
        let panel=NSOpenPanel()
        panel.canChooseFiles=false;panel.canChooseDirectories=true
        panel.prompt=restore ? "选择备份目录":"选择保存位置"
        guard panel.runModal() == .OK, let folder=panel.url else { return }
        if restore {
            let alert=NSAlert()
            alert.messageText="将备份恢复到 "+volume.lastPathComponent+"？"
            alert.informativeText="恢复到 "+volume.path+"。仅新增根目录 LUT 文件和 LUT、MODS 目录，已有同名目录时将中止。"
            alert.addButton(withTitle:"确认恢复");alert.addButton(withTitle:"取消")
            guard alert.runModal() == .alertFirstButtonReturn else {return}
        }
        working=true;store.progress=restore ? "校验并恢复备份":"正在备份"
        Task {
            defer {working=false;store.progress=nil}
            do {
                let output=try await Task.detached { () throws -> URL? in
                    try expected.check()
                    guard Card.mounted.contains(volume) else {throw failure("存储卡已移除")}
                    let card=Card(root:volume)
                    if restore {try CardArchive.restore(from:folder,to:card,identity:expected);return nil}
                    return try CardArchive.create(from:card,in:folder)
                }.value
                if let backup=output {NSWorkspace.shared.activateFileViewerSelecting([backup])}
                store.info=restore ? "已恢复并校验":"已备份并校验"
                refresh()
            } catch {store.error=error.localizedDescription}
        }
    }
    private func refresh() {
        let target=active?.target
        if cardIdentity != target || active?.writable != true {
            exportTarget=nil
        }
        cardIdentity=target
        slots=[];bad=[];exchange=[];revision=UUID()
        guard let root=root,let target=target else {return}
        do {try target.check()} catch {store.volumeGeneration+=1;return}
        let card=Card(root:root)
        do {exchange=try card.exchangeFiles()} catch {store.error=error.localizedDescription}
        do {
            for file in try card.files() {
                if !file.isLink, let slot=try? Slot.read(file) {slots.append(slot)}
                else {bad.append(file.lastPathComponent)}
            }
        } catch {bad=["LUT"];store.error=error.localizedDescription}
    }
    private func activate() {
        selected=active?.id
        refresh()
        guard showDirect,store.section == .camera else {return}
        if active==nil && direct != nil {usb.showGrid()} else {usb.hideGrid()}
    }
    private var multiple:Bool {store.media.count+(direct==nil ? 0:1)>1}
    private var picker:some View {
        ScrollView(.horizontal,showsIndicators:false) {
            HStack(spacing:6) {
                if let name=direct {
                    Button {selected=nil} label:{Text(name).padding(.horizontal,10).frame(height:30)}
                        .buttonStyle(Quiet(selected:active==nil))
                }
                ForEach(store.media) {item in
                    Button {selected=item.id} label:{Text(item.label).padding(.horizontal,10).frame(height:30)}
                        .buttonStyle(Quiet(selected:active==item)).help(item.root.path)
                }
            }.font(TypeRamp.control).lineLimit(1)
        }.frame(maxWidth:340).frame(height:32).disabled(showDirect && usb.writing)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:16) {
            if let item=active,let root=root {
                HStack(spacing:10) {
                    if multiple {picker}
                    else {Text(item.title).font(TypeRamp.title).lineLimit(1).help(root.path)}
                    if model != nil {Text("PC（存储）").foregroundStyle(.secondary)}
                    if !item.writable {Text("只读").foregroundStyle(.secondary)}
                    Spacer()
                    if (item.canExport && !store.library.presets.isEmpty) ||
                        (item.canUseLuminol && (!slots.isEmpty || !store.library.presets.isEmpty || !bad.isEmpty)) {
                        Button(store.library.presets.isEmpty ? "管理槽位…":"导出 LUT…") {
                            do {try item.target.check();exportTarget=item.target} catch {store.error=error.localizedDescription}
                        }.buttonStyle(Quiet())
                    }
                    if item.photos {
                        Button("浏览相片") {
                            do {try item.target.check();store.browseCard(item.target)}
                            catch {store.error=error.localizedDescription}
                        }.buttonStyle(Quiet()).padding(.horizontal,6)
                    }
                    Icon("arrow.clockwise","刷新"){store.volumeGeneration+=1;refresh()}
                }
                CardContents(slots:slots,bad:bad,presets:store.library.presets,exchange:exchange,model:model ?? store.cardModels.saved(item.target),
                             add:{store.importPresets($0)}).id(revision)
                Divider()
                HStack(spacing:16) {
                    Text(root.path).font(TypeRamp.detail).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Button("备份 LUT 与 MODS…"){archive(root,restore:false)}
                    if item.writable {Button("恢复到空卡…"){archive(root,restore:true)}}
                }
            } else if direct != nil {
                DirectPanel(usb:usb,multiple:multiple,devices:picker).id(usb.connectionID)
            } else {
                EmptyLibrary(title:"未连接相机或存储卡") {
                    Button("重新检测"){store.volumeGeneration+=1}
                }
            }
        }.frame(maxWidth:.infinity,alignment:.leading).padding(28).disabled(working || store.progress != nil)
        .onAppear {
            if let url=store.requestedCard {selected=store.media.first{$0.root==url}?.id}
            store.requestedCard=nil
            activate()
        }
        .onChange(of:active){_ in activate()}
        .onChange(of:usb.connectionID){_ in
            if showDirect && store.cameraSource?.live==true {store.cameraSource=nil}
            if active==nil {activate()}
        }
        .sheet(item:$exportTarget) {target in
            CardExportSheet(target:target,done:{refresh()},preferSlots:!slots.isEmpty || !bad.isEmpty ||
                FileManager.default.fileExists(atPath:target.root.appendingPathComponent("MODS/lut17.s5p").path)).environmentObject(store)
        }
    }
}
