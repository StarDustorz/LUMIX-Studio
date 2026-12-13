import SwiftUI
import UniformTypeIdentifiers

struct CameraSource:Identifiable {
    let url:URL
    var id:URL {url}
    var temporary=false
    var initial:Int?
    var reference:Photo?
    var live=false
    var order=[Int]()
    var index:Int? {initial.flatMap{order.firstIndex(of:$0)}}
}
extension Store {
    func stepCameraLUT(_ delta:Int) {
        guard var source=cameraSource,let i=source.index,source.order.indices.contains(i+delta) else {return}
        source.initial=source.order[i+delta]
        cameraSource=source
    }
    func openCameraArchive() {
        let panel=NSOpenPanel()
        panel.canChooseDirectories=true;panel.canChooseFiles=false;panel.prompt="打开备份"
        guard panel.runModal() == .OK,let folder=panel.url else {return}
        visit(.area(.camera))
        cameraSource=CameraSource(url:folder)
    }
    func importCameraLooks(_ selection:[CameraLook]) async throws->Int {
        guard !readOnly,progress==nil else {throw failure("资料库正忙或只读")}
        let existing=library.presets,files=files
        progress="正在加入本地 LUT"
        defer {progress=nil}
        let additions=try await Task.detached(priority:.userInitiated) {
            try CameraComparison.additions(selection,existing:existing,files:files)
        }.value
        guard library.presets==existing else {throw failure("本地预设已变化，请重新比对")}
        if !additions.isEmpty {
            var updated=library
            for var preset in additions {
                if let source=selection.first(where:{$0.digest==preset.url.stem}) {
                    preset.previewPhoto=updated.previewPhoto(for:source)
                    preset.sample=updated.localSource(source)?.sample
                    if updated.localSource(source)==nil {updated.linkCover(source,local:preset.url)}
                }
                updated.presets.append(preset)
            }
            try updated.save(files)
            library=updated
        }
        return additions.count
    }
}

struct CameraCompareView:View {
    let source:CameraSource
    @EnvironmentObject private var store:Store
    private func dismiss() {if store.cameraSource?.id==source.id {store.cameraSource=nil}}
    @ObservedObject private var usb=DirectCamera.shared
    @State private var items=[CameraLook]()
    @State private var photo:Photo?
    @State private var focus:Int?
    @State private var picker:LUTPhotoTarget?
    @State private var selected=Set<Int>()
    @State private var query=""
    @State private var loading=true
    @State private var writing=false
    @State private var problem:String?
    @State private var split:CGFloat=0.5
    @State private var withLocal=true
    @State private var comparing=true
    @State private var ready=false
    @State private var fileSize=""
    private var visible:[CameraLook] {
        items.filter {query.isEmpty || [$0.name,$0.style ?? "",$0.status.rawValue,$0.local?.name ?? ""].joined(separator:" ").localizedCaseInsensitiveContains(query)}
    }
    private var current:CameraLook? {
        if let id=source.initial {
            if source.live {return usb.sourceURL==source.url ? usb.preview(id):nil}
            return items.first{$0.id==id}
        }
        return visible.first{$0.id==focus} ?? visible.first
    }
    private var targets:[CameraLook] {
        if source.initial != nil {return current.map{[$0]} ?? []}
        return items.filter{selected.contains($0.id)}
    }
    private var chosen:[CameraLook] {targets.filter{$0.status != .same}}
    private func load() async {
        if source.live {
            if usb.sourceURL != source.url {dismiss()}
            loading=false
            return
        }
        let local=store.localPresets,folder=source.url
        let job=Task.detached(priority:.userInitiated){try CameraComparison.inspect(folder,against:local)}
        do {
            items=try await withTaskCancellationHandler(operation:{try await job.value},onCancel:{job.cancel()})
            focus=source.initial ?? items.first?.id
            if let focus=focus,items.count==1 || source.initial != nil {selected.insert(focus)}
        } catch {if !Task.isCancelled {problem=error.localizedDescription}}
        loading=false
    }
    private func add() {
        writing=true
        let batch=chosen
        Task {
            defer {writing=false}
            do {
                let count=try await store.importCameraLooks(batch)
                store.info="已加入 \(count) 个 LUT"+(batch.count>count ? "，跳过 \(batch.count-count) 个重复项":"")
                dismiss()
            } catch {problem=error.localizedDescription}
        }
    }
    private func exportSelection() {
        let picker=NSOpenPanel()
        picker.canChooseDirectories=true;picker.canChooseFiles=false;picker.canCreateDirectories=true
        picker.prompt="保存所选 LUT"
        guard picker.runModal() == .OK,let folder=picker.url else {return}
        let batch=targets
        writing=true
        Task {
            defer {writing=false}
            do {
                let output=try await Task.detached(priority:.userInitiated) {
                    try CameraComparison.export(batch,to:folder)
                }.value
                problem=nil
                NSWorkspace.shared.activateFileViewerSelecting([output])
            } catch {problem=error.localizedDescription}
        }
    }
    private func choosePhoto() {
        let panel=NSOpenPanel()
        panel.allowedContentTypes=[.image,.rawImage]
        if panel.runModal() == .OK,let url=panel.url {
            do {photo=try Photo.read(url);problem=nil} catch {problem=error.localizedDescription}
        }
    }
    private func property(_ label:String,_ value:String)->some View {
        HStack(alignment:.firstTextBaseline) {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(value).textSelection(.enabled).multilineTextAlignment(.trailing)
        }.font(TypeRamp.control)
    }
    private func detail(_ item:CameraLook)->some View {
        LUTDetailLayout {
            LUTDetailImage(art:store.cameraArtwork(item,fallback:photo),ready:$ready,independent:true)
        } inspector: {
            let local=store.library.localSource(item)
            let entry=local.flatMap{store.localSources[$0.url]}
            VStack(alignment:.leading,spacing:10) {
                Text(item.name).font(.system(size:23,weight:.semibold)).textSelection(.enabled)
                    .fixedSize(horizontal:false,vertical:true)
                if let author=local?.author ?? entry?.author,!author.isEmpty {
                    Text(author).font(TypeRamp.row).foregroundStyle(.secondary)
                }
            }
            HStack(spacing:12) {
                if local==nil && item.status != .same {
                    Button("加入本地"){add()}.buttonStyle(Primary()).disabled(store.readOnly)
                }
                Button("另存…"){exportSelection()}.buttonStyle(Quiet())
            }.disabled(item.file.pathExtension=="lumixtexture")
            VStack(alignment:.leading,spacing:10) {
                Button("选择预览相片…"){picker = .camera(item)}.buttonStyle(.link)
                if store.library.previewPhoto(for:item) != nil {
                    Button("恢复默认预览"){store.setLUTPhoto(nil,for:.camera(item))}.buttonStyle(.link)
                }
            }.disabled(store.readOnly)
            if let overview=entry?.overview {
                Text(overview).font(.system(size:14)).lineSpacing(5).textSelection(.enabled)
            }
            Divider()
            VStack(spacing:12) {
                property("机内位置",String(format:"%02d",item.id))
                property("文件格调",item.style ?? "未声明")
                property("网格","CUBE  ·  \(item.grid)³")
                if !fileSize.isEmpty && item.file.pathExtension != "lumixtexture" {property("大小",fileSize)}
                if let p=item.local,local==nil {property(item.status.rawValue,p.name)}
            }
            if let error=problem {Text(error).foregroundColor(.red).lineLimit(3)}
        }.disabled(writing).id(item.id)
            .task(id:item.file) {
                fileSize=""
                if item.file.pathExtension != "lumixtexture" {
                    let size=await localSize(item.file)
                    if !Task.isCancelled {fileSize=size}
                }
            }
    }
    var body:some View {
        Group {
            if let id=source.initial {
                if let item=current {detail(item)}
                else if let error=problem {Text(error).foregroundStyle(.secondary)}
                else if loading || (source.live && usb.busy) {ProgressView().controlSize(.small)}
                else {Text("预览不可用").foregroundStyle(.secondary).id(id)}
            } else {comparisonList}
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
        .task(id:source.initial) {
            if source.live,let id=source.initial {DirectCamera.shared.prioritize(id)}
        }
        .task {
            photo=source.reference
            await load()
            if photo==nil {photo=await store.cameraPreview(preferred:nil)}
        }
        .sheet(item:$picker){LUTPhotoPicker(target:$0).environmentObject(store)}
        .onChange(of:usb.sourceURL) {url in
            if source.live && url != source.url {dismiss()}
        }
    }
    private var comparisonList:some View {
        VStack(spacing:0) {
            HStack {
                Text(source.temporary || source.live ? "机内 LUT":"LUT 备份").font(TypeRamp.title)
                if !items.isEmpty {Text("\(items.count)").foregroundStyle(.secondary)}
                Spacer()
                SearchBox(prompt:"名称、格调或状态",text:$query).frame(width:210)
            }.padding(.horizontal,20).frame(height:58)
            Divider()
            if loading {ProgressView().controlSize(.small).frame(maxWidth:.infinity,maxHeight:.infinity)}
            else if let active=current {
                HStack(spacing:0) {
                    sidebar.frame(width:292)
                    Divider()
                    preview(active)
                }
            } else {
                Text(problem ?? "没有匹配的 LUT").foregroundStyle(.secondary)
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
            }
            Divider()
            HStack(spacing:12) {
                if !items.isEmpty {
                    Button("选择新增项"){selected=Set(visible.filter{$0.status == .new}.map(\.id))}
                        .disabled(!visible.contains{$0.status == .new})
                    if !selected.isEmpty {
                        Button("清空"){selected=[]}.buttonStyle(.link)
                        Button("另存所选…"){exportSelection()}
                    }
                }
                if let error=problem,!items.isEmpty {Text(error).lineLimit(2).foregroundColor(.red)}
                Spacer()
                Button("关闭"){dismiss()}.keyboardShortcut(.cancelAction)
                Button(chosen.isEmpty ? "加入本地":"加入本地（\(chosen.count)）"){add()}
                    .keyboardShortcut(.defaultAction).disabled(chosen.isEmpty || store.readOnly)
            }.padding(.horizontal,20).frame(height:54).disabled(writing)
        }
    }
    private var sidebar:some View {
        ScrollViewReader {proxy in
        List(selection:$focus) {
            ForEach(visible) {item in
                HStack(spacing:10) {
                    Toggle(item.name,isOn:Binding(get:{selected.contains(item.id)},set:{isOn in
                        if isOn {selected.insert(item.id)} else {selected.remove(item.id)}
                        focus=item.id
                    })).labelsHidden().disabled(writing)
                    if let photo=photo {
                        Thumbnail(photo:photo,grade:Grade(look:item.name,lut:item.file),limit:150)
                            .frame(width:54,height:36).clipShape(RoundedRectangle(cornerRadius:4))
                    } else {PresetChip(url:item.file,width:40)}
                    VStack(alignment:.leading,spacing:3) {
                        Text(item.name).lineLimit(1).truncationMode(.middle)
                        Text([String(format:"%02d",item.id),item.style ?? "",item.status.rawValue].filter{!$0.isEmpty}.joined(separator:" · "))
                            .font(TypeRamp.detail).foregroundStyle(.secondary).lineLimit(1)
                    }
                }.frame(height:42).tag(item.id).id(item.id)
            }
        }.listStyle(.inset)
        .onAppear {if let initial=source.initial {proxy.scrollTo(initial,anchor:.center)}}
        }
    }
    private func preview(_ item:CameraLook)->some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Text(item.name).font(TypeRamp.section).lineLimit(1)
                Text("\(item.grid)³").foregroundStyle(.secondary)
                Spacer()
                Button(photo==nil ? "选择相片…":"换相片…"){choosePhoto()}
            }
            if let photo=photo {
                let reference=withLocal && item.status != .same ? item.local:nil
                GeometryReader {g in
                    let x=g.size.width*split
                    ZStack(alignment:.leading) {
                        Thumbnail(photo:photo,grade:Grade(look:item.name,lut:item.file),limit:1140,fit:true)
                        if comparing {
                            Thumbnail(photo:photo,grade:reference.map{Grade(look:$0.name,lut:$0.url)} ?? Grade(),limit:1140,fit:true)
                                .mask(alignment:.leading){Rectangle().frame(width:x)}
                            Rectangle().fill(.white).frame(width:1.5).shadow(radius:1)
                                .overlay {Image(systemName:"chevron.left.chevron.right").font(.system(size:11)).foregroundColor(.black).frame(width:26,height:26).background(.white,in:Circle())}
                                .offset(x:x-0.75)
                            Color.clear.contentShape(Rectangle()).overlay(CursorArea(.resizeLeftRight))
                                .gesture(DragGesture(minimumDistance:0).onChanged {v in
                                    split=min(1,max(0,v.location.x/max(1,g.size.width)))
                                }).onTapGesture(count:2){split=0.5}
                        }
                    }.clipped()
                }.id(item.id)
                HStack {
                    if let pair=item.local,item.status != .same {
                        Picker("对照",selection:$withLocal) {
                            Text("原片").tag(false);Text(pair.name).tag(true)
                        }.labelsHidden().pickerStyle(.segmented).frame(maxWidth:260).disabled(!comparing)
                    } else if comparing {Text("原片").foregroundStyle(.secondary)}
                    Spacer()
                    Toggle("分屏对比",isOn:$comparing).toggleStyle(.checkbox)
                }
            } else {
                PresetSwatch(preset:item.preset).frame(maxWidth:.infinity,maxHeight:.infinity)
            }
        }.padding(20).frame(maxWidth:.infinity,maxHeight:.infinity)
    }
}
