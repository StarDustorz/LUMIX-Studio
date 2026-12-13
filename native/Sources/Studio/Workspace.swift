import SwiftUI

struct Workspace:View {
    var detectMedia:@Sendable ()->[MountedMedia]={MountedMedia.discover()}
    var showDirect=true
    @EnvironmentObject var store:Store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("sidebarWidth") private var width=244.0
    @AppStorage("recentExpanded") private var expanded=true
    @GestureState private var drag=0.0
    private var sidebarWidth:Double { min(282,max(184,width+drag)) }
    private var transition:Animation? {reduceMotion ? nil:.easeInOut(duration:0.17)}
    @AppStorage("darkEditor") private var darkEditor=false
    @Environment(\.colorScheme) private var scheme
    var body:some View {
        Group {
            if store.batch==nil,store.editing,let project=store.current {
                Editor(p:project).id(project.id)
                    .environment(\.colorScheme,darkEditor ? .dark:scheme)
                    .modifier(StudioDrop())
            } else {
                ZStack {
                    browser.opacity(store.batch==nil ? 1:0).allowsHitTesting(store.batch==nil).accessibilityHidden(store.batch != nil)
                    if let draft=store.batch {
                        Editor(p:draft.current).environment(\.colorScheme,darkEditor ? .dark:scheme)
                    }
                }
            }
        }
        .background(WorkspaceKeys(store:store))
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for:NSWorkspace.didMountNotification)){_ in store.volumeGeneration+=1}
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for:NSWorkspace.didUnmountNotification)){_ in store.volumeGeneration+=1}
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for:NSWorkspace.didRenameVolumeNotification)){_ in store.volumeGeneration+=1}
        .task(id:store.volumeGeneration) {
            let detect=detectMedia
            for delay:UInt64 in [0,850_000_000] {
                if delay>0 {try? await Task.sleep(nanoseconds:delay)}
                guard !Task.isCancelled else {return}
                let cards=await Task.detached(priority:.utility){detect()}.value
                guard !Task.isCancelled else {return}
                store.updateMedia(cards)
            }
        }
        .task {await Task.detached(priority:.background){PreviewDisk.shared.trim()}.value}
        .onAppear {store.modelSession.reduced=reduceMotion}
        .onChange(of:reduceMotion){value in
            store.modelSession.reduced=value
            if value {store.modelSession.finish()}
        }
        .onReceive(NotificationCenter.default.publisher(for:NSWindow.didResignKeyNotification)) {_ in
            if store.session.held {store.session.held=false}
            if store.spaceHeld {store.spaceHeld=false}
            if store.previewBack != nil || store.hoverLayout != nil {store.clearPreview()}
            if store.modelSession.pointedUnit != nil {store.modelSession.pointedUnit=nil}
            if store.modelSession.hover != nil {store.modelSession.hover=nil}
        }
        .ignoresSafeArea()
        .sheet(isPresented:$store.organizeLUTs){LookOrganizer().environmentObject(store)}
        .sheet(isPresented:$store.showExport) {ExportView()}
        .alert("LUMIX Studio",isPresented:Binding(get:{store.error != nil},set:{if !$0 {store.error=nil}})) {
            Button("好"){store.error=nil}
        } message: {Text(store.error ?? "")}
        .overlay(alignment:.bottom) {
            if store.outputCount>0 {
                HStack(spacing:12) {
                    Text("导出 \(store.outputDone) / \(store.outputCount)").monospacedDigit()
                    ProgressView(value:Double(store.outputDone),total:Double(store.outputCount)).frame(width:140)
                    Button("取消"){store.outputTask?.cancel()}.buttonStyle(Quiet())
                }.padding(12).background(.regularMaterial,in:RoundedRectangle(cornerRadius:10)).padding(18)
            } else if let status=store.importStatus {
                HStack(spacing:14) {
                    ProgressView().controlSize(.small)
                    Text(status).monospacedDigit()
                    Button("取消"){store.importTask?.cancel()}.buttonStyle(Quiet())
                }.padding(12).background(.regularMaterial,in:RoundedRectangle(cornerRadius:10)).padding(18)
            } else if let status=store.info {
                Button {store.info=nil} label:{
                    HStack(spacing:12) {Text(status);Image(systemName:"xmark").foregroundStyle(.secondary)}
                }.buttonStyle(.plain).padding(12).background(.regularMaterial,in:Capsule()).padding(24)
                    .task(id:status){do {try await Task.sleep(nanoseconds:3_200_000_000)} catch {return}; if store.info==status{store.info=nil}}
            }
        }
    }
    private var browser:some View {
        HStack(spacing:0) {
            if store.showSidebar {
                sidebar.frame(width:sidebarWidth).overlay(alignment:.trailing){resizer}
                    .transition(.move(edge:.leading).combined(with:.opacity))
            }
            VStack(spacing:0) {
                if store.homePreview==nil && !(store.section == .gallery && store.gallery.preview) {
                    header
                }
                Group {
                    switch store.destination {
                    case .area(.home):
                        if let url=store.homePreview {
                            let photos=store.homePhotos
                            if let i=photos.firstIndex(where:{$0.url==url}) {
                                QuickPhoto(photo:photos[i],index:i,urls:photos.map(\.url),photos:photos)
                            }
                        } else {S9Home(session:store.modelSession)}
                    case .starred,.area(.gallery):
                        LibraryView().task(id:store.cardRefresh){await store.readCardPhotos()}
                            .id(store.browsingCard ? store.photoCard?.token:"local")
                    case .project: EmptyView()
                    case .area(.looks): Looks()
                    case .area(.camera):
                        ZStack {
                            CameraPanel(showDirect:showDirect).opacity(store.cameraSource==nil ? 1:0)
                                .allowsHitTesting(store.cameraSource==nil).accessibilityHidden(store.cameraSource != nil)
                            if let source=store.cameraSource {
                                CameraCompareView(source:source).id(source.id).transition(.opacity)
                            }
                        }.animation(reduceMotion ? nil:.easeOut(duration:0.12),value:store.cameraSource?.id)
                    }
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
                    .id(store.starOnly ? "stars":store.section.rawValue)
                    .transition(reduceMotion ? .identity:.opacity)
            }
            .animation(reduceMotion ? nil:.easeOut(duration:0.12),value:store.destination)
            .modifier(StudioDrop())
            .background(PhotoSurfaceColor())
            .clipShape(RoundedRectangle(cornerRadius:store.showSidebar ? 14:0,style:.continuous))
            .overlay(RoundedRectangle(cornerRadius:14,style:.continuous).strokeBorder(Color.primary.opacity(store.showSidebar ? 0.055:0),lineWidth:0.75))
            .padding([.top,.bottom,.trailing],store.showSidebar ? 8:0)
        }
        .background(Color(white:scheme == .dark ? 0.125:0.95))
        .animation(transition,value:store.showSidebar)
    }
    private var resizer:some View {
        Rectangle().fill(drag==0 ? Color.clear:Color.secondary.opacity(0.16))
            .frame(width:6).contentShape(Rectangle())
            .background(CursorArea(.resizeLeftRight))
            .onTapGesture(count:2) {width=244}
            .gesture(DragGesture(minimumDistance:2,coordinateSpace:.global)
                .updating($drag){v,d,_ in d=v.translation.width}
                .onEnded {width=min(282,max(184,width+$0.translation.width))})
            .help("拖动调整侧栏宽度，双击还原")
    }
    private var sidebar:some View {
        VStack(alignment:.leading,spacing:2) {
            HStack { Spacer(); Icon("sidebar.left","收起侧栏  ⌘\\"){store.showSidebar=false} }
                .padding(.trailing,1).frame(height:60)
            ForEach(Array(SectionID.allCases.enumerated()),id:\.offset){ i,s in
                row(s.rawValue,s.icon,.area(s)).help(s.rawValue+(s == .home ? "  ⇧⌘H":"  ⌘\(i>1 ? i+1:i)"))
            }
            ScrollView {
                VStack(alignment:.leading,spacing:2) {
                    let stars=store.library.photos.filter(\.favorite).count
                    if stars>0 || store.starOnly {row("已加星","star",.starred,count:stars)}
                    let recent=store.library.projects.isEmpty ? []:store.photoLibrary.recentEdits
                    if !recent.isEmpty {
                        Button {
                            withAnimation(transition) {expanded.toggle()}
                        } label:{
                            HStack {
                                Text("最近编辑").font(TypeRamp.caption)
                                Spacer()
                                Image(systemName:"chevron.right").rotationEffect(.degrees(expanded ? 90:0)).font(.caption.bold())
                            }.font(.callout.weight(.medium)).foregroundStyle(.secondary)
                                .padding(.horizontal,10).frame(height:29).contentShape(Rectangle())
                        }.buttonStyle(Quiet()).padding(.top,stars>0 ? 17:0)
                            .accessibilityValue(expanded ? "已展开":"已收起")
                        if expanded {
                            ForEach(recent) { p in
                                Button {store.open(p.id)} label:{
                                    HStack(spacing:10){
                                        RenderPreview(project:store.cameraProof(for:p),limit:96,miniature:true)
                                            .frame(width:32,height:33).clipShape(RoundedRectangle(cornerRadius:4))
                                        Text(p.name).font(.system(size:13)).lineLimit(1).truncationMode(.middle)
                                        Spacer(minLength:0)
                                        if p.pages.count>1 {Text("\(p.pages.count)").foregroundStyle(.secondary).font(.caption.monospacedDigit())}
                                    }.padding(.horizontal,10).frame(height:42).contentShape(Rectangle())
                                }.buttonStyle(Quiet()).help("\(p.name) · \(p.template) · \(p.pages.count) 页")
                            }
                        }
                    }
                }.padding(.top,12)
            }
        }.padding(.horizontal,10).padding(.bottom,4)
    }
    private func row(_ name:String,_ icon:String,_ target:Destination,count:Int?=nil)->some View {
        let active=store.destination==target
        return Button {store.visit(target)} label:{
            HStack(spacing:10) {
                StudioGlyph(icon,16).foregroundColor(.primary.opacity(active ? 0.93:0.66)).frame(width:20)
                Text(name).font(TypeRamp.row);Spacer()
                if target == .area(.camera) {CameraConnectionLabel(showDirect:showDirect)}
                if let count=count,count>0 {Text("\(count)").font(.callout.monospacedDigit()).foregroundStyle(.secondary)}
            }.padding(.horizontal,10).frame(height:34).contentShape(Rectangle())
        }.buttonStyle(Quiet()).background {
            if active {
                RoundedRectangle(cornerRadius:6,style:.continuous)
                    .fill(Color.primary.opacity(scheme == .dark ? 0.125:0.072))
                    .allowsHitTesting(false)
            }
        }.animation(reduceMotion ? nil:.easeOut(duration:0.10),value:store.destination)
            .accessibilityAddTraits(active ? .isSelected:[])
    }
    private func selectionAction(_ title:String,_ action:@escaping ()->Void)->some View {
        Button(action:action) {
            Text(title).font(TypeRamp.control).padding(.horizontal,10).frame(height:29).contentShape(Rectangle())
        }.buttonStyle(Quiet())
    }
    private var header:some View {
        HStack(spacing:10) {
            if !store.showSidebar {Icon("sidebar.left","展开侧栏  ⌘\\"){store.showSidebar=true}.padding(.leading,66)}
            if store.section == .camera,let source=store.cameraSource {
                Button {store.cameraSource=nil} label:{
                    HStack(spacing:5) {
                        StudioGlyph("chevron.left",15)
                        Text(source.live ? "机内 LUT":"相机").font(TypeRamp.control)
                    }.padding(.trailing,9).frame(height:30).contentShape(Rectangle())
                }.buttonStyle(Quiet()).help("返回列表  Esc")
            } else if store.section == .looks && store.looks.inspected != nil {
                Button {store.looks.closeDetail()} label:{
                    HStack(spacing:5) {
                        StudioGlyph("chevron.left",15)
                        Text(store.looks.local ? "本地":store.looks.tab=="收藏" ? "社区收藏":store.looks.tab).font(TypeRamp.control)
                    }.padding(.trailing,9).frame(height:30).contentShape(Rectangle())
                }.buttonStyle(Quiet()).help("返回列表  Esc")
            } else if store.section == .home {HomeHistory(session:store.modelSession)}
            else if store.navigation.canGoBack || store.navigation.canGoForward {
                HStack(spacing:2) {
                    Icon("chevron.left","返回  ⌘["){store.navigate(forward:false)}.disabled(!store.navigation.canGoBack)
                    Icon("chevron.right","前进  ⌘]"){store.navigate(forward:true)}.disabled(!store.navigation.canGoForward)
                }
            }
            if (!store.showSidebar || store.starOnly) && store.looks.inspected==nil && store.section != .home && store.cameraSource==nil {
                Text(store.starOnly ? "已加星":store.section.rawValue).font(.system(size:15,weight:.semibold))
            }
            if store.section == .gallery && !store.starOnly && !store.photoCards.isEmpty {
                CardSourcePicker()
                if store.browsingCard {
                    if store.cardReading {ProgressView().controlSize(.small).help("读取相片并检查已导入项目")}
                    else {Icon("arrow.clockwise","重新读取存储卡"){store.cardRefresh=UUID()}.disabled(store.progress != nil)}
                }
            }
            if store.section == .looks && store.cameraSelection != nil {
                TransferStatus()
            }
            Spacer()
            if let progress=store.progress,store.importStatus==nil { ProgressView().controlSize(.small).help(progress) }
            switch store.section {
            case .home: EmptyView()
            case .gallery:
                if store.browsingCard {
                    CardImportButton(shots:store.selectedPhotos)
                } else if !store.library.photos.isEmpty || !store.library.projects.isEmpty {
                    if !store.gallery.selected.isEmpty && !store.gallery.preview {
                        HStack(spacing:3) {
                            selectionAction("导出"){store.exportSelection(store.selectedPhotos)}.disabled(store.outputCount>0)
                            selectionAction("编辑"){store.editPhotos(store.selectedPhotos)}.help("编辑  回车")
                        }
                        Divider().frame(height:16)
                    }
                    Button("导入"){store.importPictures()}.buttonStyle(Quiet()).help("导入相片  ⌘I")
                }
            case .looks:
                if store.looks.inspected != nil {
                    HStack(spacing:5) {
                        Icon("chevron.left","上一个 LUT  ←"){store.looks.step(-1)}.disabled(store.looks.position==0)
                        Text("\(store.looks.position+1) / \(store.looks.browsing.count)").font(TypeRamp.reading).foregroundStyle(.secondary)
                        Icon("chevron.right","下一个 LUT  →"){store.looks.step(1)}.disabled(store.looks.position+1==store.looks.browsing.count)
                    }
                } else if !store.looks.local || !store.library.presets.isEmpty {
                    LookSearch().padding(.trailing,8)
                }
            case .camera:
                if let source=store.cameraSource,let i=source.index {
                    HStack(spacing:5) {
                        Icon("chevron.left","上一个 LUT  ←"){store.stepCameraLUT(-1)}.disabled(i==0)
                        Text("\(i+1) / \(source.order.count)").font(TypeRamp.reading).foregroundStyle(.secondary)
                        Icon("chevron.right","下一个 LUT  →"){store.stepCameraLUT(1)}.disabled(i+1==source.order.count)
                    }
                }
            }
        }.padding(.horizontal,16).frame(height:store.showSidebar ? 47:56)
        .overlay {
            if store.section == .looks && store.looks.inspected==nil && store.cameraSelection==nil {LookScope()}
        }
    }
}

// 保持当前页面和选片，只在侧栏原有的相机行反馈 USB 挂载状态。
private struct CameraConnectionLabel:View {
    let showDirect:Bool
    @ObservedObject var usb=DirectCamera.shared
    @EnvironmentObject var store:Store
    var body:some View {
        let count=store.media.count+(!showDirect || usb.model==nil ? 0:1)
        Text(count>1 ? "\(count) 台设备":(showDirect ? usb.model:nil) ?? store.media.first?.title ?? "")
            .font(TypeRamp.detail).foregroundStyle(.secondary).lineLimit(1)
    }
}
