import SwiftUI
import UniformTypeIdentifiers

struct DirectPanel<Devices:View>:View {
    @ObservedObject var usb:DirectCamera
    let multiple:Bool
    let devices:Devices
    @EnvironmentObject private var store:Store
    @State private var query=""
    @State private var selected=Set<Int>()
    @State private var choosing=false
    @State private var replacement:Entry?
    @State private var loading=false
    @State private var picker:LUTPhotoTarget?
    @State private var marking=false
    @State private var dropping=false
    @State private var sample:Photo?
    private var entries:[Entry] {(usb.rows ?? []).filter(\.exportable)}
    private var canEdit:Bool {usb.writable && !loading && !store.readOnly}
    private var eligible:[Preset] {store.localPresets.filter{$0.url.pathExtension.lowercased()=="cube" && $0.matchesSearch(query)}}
    private var visible:[Entry] {
        entries.filter {row in
            query.isEmpty || [row.name,usb.grid[row.position]?.style ?? "",String(format:"%02d",row.position)]
                .joined(separator:" ").localizedCaseInsensitiveContains(query)
        }
    }
    private var unlinked:[CameraLook] {
        let names=Set(store.library.presets.map{CameraLook.lookupName($0.name)})
        let hashes=Set(store.library.presets.map{$0.url.stem})
        return entries.compactMap {row in
            guard let item=usb.preview(row.position),!names.isDisjoint(with:item.possibleNames) || hashes.contains(item.digest),
                  store.library.cameraCovers?[item.coverKey]?.local==nil else {return nil}
            return item
        }
    }
    var body:some View {
        let candidates=unlinked
        VStack(alignment:.leading,spacing:12) {
            header
            if let error=usb.status {Text(error).font(TypeRamp.control).foregroundStyle(.secondary).textSelection(.enabled)}
            if usb.lab || usb.rows != nil || usb.busy {
                if usb.rows != nil || usb.busy {
                    controls
                    grid.frame(maxHeight:.infinity)
                } else if !usb.busy {
                    Button("重新读取"){usb.refreshGrid()}
                }
            } else if usb.canRead {otherMode}
            else {Text("当前 USB 模式不支持机内 LUT").foregroundStyle(.secondary)}
        }.frame(maxWidth:.infinity,alignment:.leading)
            .task(id:store.lutPreviewKey) {
                let next=await store.cameraPreview(preferred:nil)
                guard !Task.isCancelled else {return}
                sample=next
            }
            .sheet(item:$picker){LUTPhotoPicker(target:$0).environmentObject(store)}
            .task(id:candidates.map(\.coverKey)) {await store.reconcileCovers(candidates)}
            .onChange(of:usb.sourceURL){_ in reset()}
            .onChange(of:usb.mode){_ in reset()}
            .onChange(of:query){_ in selected.formIntersection(visible.map(\.position))}
            .onChange(of:usb.rows){_ in selected=[];marking=false}
            .dropDestination(for:URL.self){urls,_ in
                guard canEdit,urls.count==1,let url=urls.first,url.isFileURL else {return false}
                upload(url,name:url.stem)
                return true
            } isTargeted:{dropping=$0}
            .overlay {if dropping && canEdit {RoundedRectangle(cornerRadius:10).strokeBorder(Color.accentColor,lineWidth:2).allowsHitTesting(false)}}
    }
    private func reset() {
        selected=[];marking=false;query="";replacement=nil;choosing=false
    }
    private var header:some View {
        HStack(spacing:12) {
            if multiple {devices} else {Text(usb.model ?? "").font(TypeRamp.title)}
            Text(usb.mode).foregroundStyle(.secondary)
            if let fw=usb.firmware {Text(fw).foregroundStyle(.secondary)}
            Spacer(minLength:4)
            if (usb.busy && !usb.streaming) || loading || usb.writing {
                if let progress=usb.progress {Text(progress).font(TypeRamp.detail.monospacedDigit()).foregroundStyle(.secondary)}
                ProgressView().controlSize(.small)
            } else if usb.lab || usb.rows != nil {
                Icon("arrow.clockwise","重新读取"){usb.refreshGrid()}.disabled(usb.busy)
                if canEdit && !choosing && !marking {
                    Button("添加 LUT"){
                        if store.library.presets.isEmpty {store.importPresets()}
                        else {usb.selectLocal(store)}
                    }.buttonStyle(Quiet())
                        .disabled(entries.count>=39)
                }
            }
        }.frame(height:32).lineLimit(1)
    }
    private var controls:some View {
        HStack(spacing:10) {
            if choosing {
                Icon("chevron.left","返回机内 LUT"){reset()}
                Text(replacement.map{"替换「"+$0.name+"」"} ?? "本地 LUT").font(TypeRamp.section).lineLimit(1)
                Button("选择文件…"){pickFile()}.buttonStyle(Quiet())
            } else {
                Text("机内 LUT").font(TypeRamp.section)
                Text("\(entries.count)").font(TypeRamp.control.monospacedDigit()).foregroundStyle(.secondary)
                if marking {
                    Button("完成"){marking=false;selected=[]}.buttonStyle(Quiet())
                    if !selected.isEmpty {
                        Button("加入本地"){add(selected)}.buttonStyle(Quiet()).disabled(!selected.allSatisfy{usb.grid[$0] != nil})
                        Button("删除 \(selected.count) 项",role:.destructive){remove(selected)}.buttonStyle(Quiet()).foregroundColor(.red)
                    }
                } else if canEdit && !entries.isEmpty {
                    Button("选择"){marking=true}.buttonStyle(Quiet())
                }
            }
            Spacer(minLength:2)
            SearchBox(prompt:choosing ? "搜索本地 LUT":"搜索名称或格调",text:$query).frame(width:182)
        }.frame(height:32).disabled(usb.writing || loading)
    }
    private var grid:some View {
        GeometryReader {area in
            let layout=CommunityGrid(area.size.width+48)
            let shot=sample
            let rows=visible
            let local=eligible
            ScrollView {
                if choosing {
                    LazyVGrid(columns:Array(repeating:GridItem(.fixed(layout.width),spacing:layout.gap),count:layout.columns),spacing:22) {
                        ForEach(local) {p in
                            LUTGridTile(title:p.name,metadata:p.collection ?? "CUBE",layout:layout,selected:false,
                                        open:{upload(p.url,name:p.name)},cover:LUTGridImage(art:store.artwork(local:p,source:store.localSources[p.url],fallback:shot)),tools:EmptyView())
                        }
                    }.padding(.vertical,6).frame(width:area.size.width)
                } else {
                    LUTReorder(ids:rows.map(\.position),layout:layout,enabled:canEdit && !marking,move:move) {position in
                        if let row=rows.first(where:{$0.position==position}) {tile(row,layout,shot)}
                    }.padding(.vertical,6).frame(width:area.size.width)
                }
                if !choosing && query.isEmpty && !usb.busy {
                    let fixed=(usb.rows ?? []).filter{!$0.exportable}
                    if !fixed.isEmpty {
                        HStack {
                            Text("固定项")
                            Text(fixed.map(\.name).joined(separator:"   ·   ")).lineLimit(1)
                            Spacer()
                        }.font(TypeRamp.detail).foregroundStyle(.secondary).padding(.vertical,15)
                    }
                }
            }.id(choosing).overlay {
                if !usb.busy && (choosing ? local.isEmpty:rows.isEmpty) {
                    Text(query.isEmpty ? (choosing ? "本地暂无 CUBE":"暂无用户 LUT"):"没有匹配的 LUT").foregroundStyle(.secondary)
                }
            }
        }
    }
    @ViewBuilder private func tile(_ row:Entry,_ layout:CommunityGrid,_ photo:Photo?)->some View {
        let pos=row.position
        let item=usb.preview(pos)
        let active=selected.contains(pos)
        let metadata=[String(format:"%02d",pos),item?.style,item.map{"\($0.grid)³"}].compactMap{$0}.joined(separator:"   ·   ")
        LUTGridTile(title:row.name,metadata:metadata,layout:layout,selected:active,open:{
            if marking || NSEvent.modifierFlags.contains(.command) {
                marking=true
                if !selected.insert(pos).inserted {selected.remove(pos)}
            } else {detail(pos)}
        },cover:Group {
            if let item=item {LUTGridImage(art:store.cameraArtwork(item,fallback:photo))}
            else if !usb.busy {Text("预览不可用").foregroundStyle(.secondary)}
            else {Color.primary.opacity(0.035)}
        },tools:Group {
            if marking {
                Image(systemName:active ? "checkmark.circle.fill":"circle").font(.title3)
                    .foregroundColor(active ? .accentColor:.white).shadow(radius:2).allowsHitTesting(false)
            }
        })
        .contentShape(Rectangle())
        .contextMenu {
            Button("查看详情"){detail(pos)}
            if let item=item {
                Button("选择预览相片…"){picker = .camera(item)}.disabled(store.readOnly)
                if store.library.previewPhoto(for:item) != nil {
                    Button("恢复默认预览"){store.setLUTPhoto(nil,for:.camera(item))}.disabled(store.readOnly)
                }
            }
            Button("加入本地"){add([pos])}.disabled(store.readOnly || usb.grid[pos]==nil)
            Divider()
            Button("重命名…"){rename(row)}.disabled(!canEdit)
            Button("替换…"){choose(row)}.disabled(!canEdit)
            if let index=entries.firstIndex(of:row) {
                Button("上移"){move(pos,entries[index-1].position)}.disabled(!canEdit || index==0)
                Button("下移"){move(pos,entries[index+1].position)}.disabled(!canEdit || index+1==entries.count)
            }
            Divider()
            Button("删除",role:.destructive){remove([pos])}.disabled(!canEdit)
        }
        .onAppear {usb.visibleSlot(pos,visible:true)}
        .onDisappear {usb.visibleSlot(pos,visible:false)}
        .onHover {if $0 {usb.prioritize(pos)}}
        .allowsHitTesting(item != nil && !usb.writing && !loading)
        .accessibilityHidden(item==nil || usb.writing || loading)
    }
    private func detail(_ position:Int) {
        guard let url=usb.sourceURL else {return}
        usb.prioritize(position)
        store.cameraSource=CameraSource(url:url,initial:position,reference:sample,live:true,order:visible.map(\.position))
    }
    private func add(_ ids:Set<Int>) {
        let list=ids.sorted().compactMap{usb.grid[$0]}
        loading=true
        Task {
            defer {loading=false}
            do {
                let count=try await store.importCameraLooks(list)
                store.info=count==0 ? "本地已有所选 LUT":"已加入 \(count) 个 LUT"
                marking=false;selected=[]
            } catch {store.error=error.localizedDescription}
        }
    }
    private func choose(_ row:Entry) {
        reset();replacement=row;choosing=true
        if eligible.isEmpty {pickFile()}
    }
    private func pickFile() {
        let panel=NSOpenPanel()
        panel.allowedContentTypes=[UTType(filenameExtension:"cube") ?? .data]
        if panel.runModal() == .OK,let file=panel.url {upload(file,name:file.stem)}
    }
    private func confirm(_ title:String,_ action:String,initial:String?=nil,note:String="")->String? {
        let alert=NSAlert()
        alert.messageText=title
        alert.informativeText=note
        var field:NSTextField?
        if let initial=initial {
            let text=NSTextField(frame:NSRect(x:0,y:0,width:302,height:25))
            text.stringValue=initial;alert.accessoryView=text;alert.window.initialFirstResponder=text;field=text
        }
        alert.addButton(withTitle:action)
        alert.addButton(withTitle:"取消").keyEquivalent="\u{1b}"
        if action=="替换" {
            alert.buttons[0].hasDestructiveAction=true
            alert.window.defaultButtonCell=alert.buttons[1].cell as? NSButtonCell
        }
        guard alert.runModal() == .alertFirstButtonReturn else {return nil}
        return field?.stringValue ?? ""
    }
    private func upload(_ url:URL,name:String) {
        guard canEdit,let source=usb.sourceURL else {return}
        let replace=replacement
        guard let slot=replace?.position ?? (2...40).first(where:{n in !entries.contains{$0.position==n}}) else {
            store.error="没有空槽位";return
        }
        let title=replace.map{"替换机内「"+$0.name+"」？"} ?? "写入相机 · "+String(format:"%02d",slot)
        let style=store.localSources[url]?.style
        let expected=usb.rows
        loading=true
        Task {
            defer {loading=false}
            do {
                var input=try await Task.detached {try S9Upload(url,name:name,automatic:true,community:style)}.value
                guard usb.sourceURL==source,usb.rows==expected,store.section == .camera,
                      let text=confirm(title,replace==nil ? "写入":"替换",initial:input.name) else {return}
                guard usb.sourceURL==source,usb.rows==expected else {throw failure("相机目录已变化，请重新选择")}
                input.name=text
                usb.apply(.upload(input,slot,replace:replace != nil),source:source,store:store)
            } catch {store.error=error.localizedDescription}
        }
    }
    private func rename(_ entry:Entry) {
        guard let source=usb.sourceURL,let name=confirm("重命名机内 LUT","重命名",initial:entry.name),name != entry.name else {return}
        usb.apply(.rename(entry.position,name),source:source,store:store)
    }
    private func move(_ a:Int,_ b:Int) {
        guard canEdit,let source=usb.sourceURL,a != b,usb.preview(a) != nil,
              entries.contains(where:{$0.position==b}) else {return}
        usb.apply(.move(a,b),source:source,store:store)
    }
    private func remove(_ ids:Set<Int>) {
        guard canEdit,let source=usb.sourceURL,!ids.isEmpty,
              ids.allSatisfy({usb.preview($0)?.entry.exportable==true}) else {return}
        selected=[];marking=false
        usb.apply(.delete(ids),source:source,store:store)
    }
    private var otherMode:some View {
        Button("读取机内 LUT"){usb.refreshGrid()}.disabled(usb.busy)
    }
}
