import SwiftUI

struct SearchBox:View {
    let prompt:String
    @Binding var text:String
    @FocusState private var focused:Bool
    var body:some View {
        HStack(spacing:6) {
            StudioGlyph("magnifyingglass",13).foregroundStyle(.secondary)
            TextField(prompt,text:$text).textFieldStyle(.plain).focused($focused)
                .onExitCommand {if text.isEmpty {focused=false} else {text=""}}
                .onSubmit {focused=false}
            if !text.isEmpty {
                Button {text=""} label:{Image(systemName:"xmark.circle.fill").foregroundStyle(.secondary)}
                    .buttonStyle(.plain).help("清除搜索")
            }
        }.padding(.horizontal,9).frame(height:31)
            .background(Color.primary.opacity(0.05),in:RoundedRectangle(cornerRadius:8))
            .overlay(RoundedRectangle(cornerRadius:8).stroke(focused ? Color.accentColor.opacity(0.75):.clear,lineWidth:1.5))
    }
}

struct LibraryView:View {
    @EnvironmentObject var store:Store
    @Environment(\.displayScale) private var scale
    @State private var initialWidth:Double?
    private final class Prefetch {
        var previousRow=0
        var job:Task<Void,Never>?
    }
    @State private var ahead=Prefetch()
    @State private var position=TimelinePosition()
    var body:some View {
        let library=store.galleryLibrary
        let model=store.modelSession.kit.body == .s5 ? "s5":"s9-silver"
        if store.browsingCard && library.sources.isEmpty {
            if store.cardReading {ProgressView().controlSize(.small)}
            else {Text(store.cardError ?? "存储卡中没有相片").foregroundStyle(.secondary)}
        } else if library.sources.isEmpty,let body=store.backs.first(where:{$0.id==model}) {
            PhotoIntake(back:body)
        } else if library.sources.isEmpty {
            EmptyLibrary {
                Button("选择相片…"){store.importPictures()}.buttonStyle(Primary())
            }
        }
        else {
            let result=store.galleryResults
            let photos=result.list
            let urls=result.urls
            let selection=Dictionary(store.gallery.selected.enumerated().map{($0.element,$0.offset+1)},uniquingKeysWith:min)
            VStack(spacing:0) {
                HStack(spacing:6) {
                    HStack(spacing:2) {
                        gridMode(false,symbol:"square.grid.2x2.fill",name:"填满网格")
                        gridMode(true,symbol:"rectangle.inset.filled",name:"显示完整相片")
                    }.segmentRail()
                    HStack(spacing:2) {
                        forTime(true,"时间轴")
                        forTime(false,"文件名")
                    }.segmentRail().fixedSize()
                    if library.models.count>1 || store.gallery.cameraModel != nil {
                        CameraFilter(models:library.models,selection:$store.gallery.cameraModel)
                    }
                    if store.browsingCard {
                        filter("未导入",$store.gallery.onlyNew)
                    } else {filter("作品",$store.gallery.editedOnly)}
                    filter("RAW",$store.gallery.filterRaw)
                    if selection.isEmpty {
                        Button("\(photos.count) 张"){store.gallery.selectAll(urls)}.buttonStyle(Quiet())
                            .disabled(photos.isEmpty).help("全选  ⌘A")
                    } else {
                        Button("已选 \(selection.count) / \(photos.count)"){store.gallery.clear()}
                            .buttonStyle(Quiet()).help("取消选择  Esc")
                    }
                    Spacer()
                    if !store.browsingCard {MissingPhotos(status:store.availability)}
                    else if let problem=store.cardError {Image(systemName:"exclamationmark.triangle").help(problem)}
                    Slider(value:$store.gallery.width,in:128...360).frame(minWidth:42,idealWidth:80,maxWidth:90).controlSize(.small)
                        .simultaneousGesture(TapGesture(count:2).onEnded{store.gallery.width=195}).help("缩略图大小，双击复原")
                    SearchBox(prompt:"搜索相片",text:$store.gallery.query).frame(minWidth:92,idealWidth:165,maxWidth:202)
                }.lineLimit(1).padding(.horizontal,24).frame(height:40)
                browser(result,library,selection)
            }.task(id:store.volumeGeneration) {if !store.browsingCard {await store.checkOriginals()}}
            .allowsHitTesting(!store.gallery.preview).accessibilityHidden(store.gallery.preview)
            .overlay {
                if store.gallery.preview {
                    let shots=store.gallery.selected.count>1 ? store.selectedPhotos:photos
                    if let cursor=store.gallery.cursor,let index=store.gallery.selected.count>1 ? shots.firstIndex(where:{$0.url==cursor}):result.index[cursor] {
                        QuickPhoto(photo:shots[index],index:index,urls:store.gallery.selected.count>1 ? shots.map(\.url):urls,photos:shots)
                    }
                }
            }
        }
    }
    private func forTime(_ time:Bool,_ label:String)->some View {
        Button {store.gallery.newest=time} label:{
            Text(label).font(TypeRamp.control).lineLimit(1).padding(.horizontal,8)
                .frame(height:25).modifier(SegmentFace(active:store.gallery.newest==time))
        }.buttonStyle(Quiet()).accessibilityAddTraits(store.gallery.newest==time ? .isSelected:[])
    }
    private func browser(_ result:GalleryResults,_ library:PhotoLibrary,_ selection:[URL:Int])->some View {
        let timeline=result.timeline
        let urls=result.urls
        return GeometryReader { g in
            let width=g.size.width-(timeline.grouped ? 74:0)
            let count=max(1,Int((width-30)/(store.gallery.width+10)))
            let limit=Int(ceil(max(1,width-48-CGFloat(count-1)*10)/CGFloat(count)*scale))
            ScrollViewReader { proxy in
                HStack(spacing:0) {
                    ScrollView {
                        LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:10),count:count),spacing:14) {
                            if timeline.grouped {
                                ForEach(timeline.months) {month in
                                    Section(header:GalleryHeading(month:month) {
                                        var state=store.gallery
                                        state.selectAll(Array(urls[month.range]))
                                        state.cursor=state.anchor
                                        store.gallery=state
                                    }.id(month.id)) {
                                        tiles(result.list[month.range],result,library,selection,count,limit,month:month.id)
                                    }
                                }
                            } else {
                                tiles(result.list[...],result,library,selection,count,limit)
                            }
                        }.padding(.horizontal,24).padding(.vertical,18)
                    }.frame(width:max(1,width)).coordinateSpace(name:"photoGrid")
                        .onPreferenceChange(GalleryMonthPositions.self){position.update($0)}
                        .overlay {if urls.isEmpty {emptySearch}}
                    if timeline.grouped {
                        TimelineRail(timeline:timeline,position:position) {id in
                            position.month=id
                            proxy.scrollTo(id,anchor:.top)
                        }
                    }
                }.onAppear {
                    store.gallery.columns=count
                    if let url=store.gallery.cursor {proxy.scrollTo(url,anchor:.center)}
                }
                .simultaneousGesture(MagnificationGesture().onChanged {amount in
                    if initialWidth==nil {initialWidth=store.gallery.width}
                    store.gallery.width=max(128,min(360,(initialWidth ?? 195)*amount))
                }.onEnded {_ in initialWidth=nil})
                .onDisappear {ahead.job?.cancel()}
                .onChange(of:count){store.gallery.columns=$0;if let url=store.gallery.cursor {proxy.scrollTo(url)}}
                .onChange(of:store.gallery.cursor){if let url=$0 {proxy.scrollTo(url)}}
                .onChange(of:urls){order in
                    store.gallery.prune(order)
                    position.month=nil
                    if let url=store.gallery.cursor {proxy.scrollTo(url,anchor:.center)}
                    else if let id=timeline.months.first?.id,timeline.grouped {proxy.scrollTo(id,anchor:.top)}
                    else if let first=order.first {proxy.scrollTo(first,anchor:.top)}
                }
            }
        }
    }
    private func tiles(_ shots:ArraySlice<Photo>,_ result:GalleryResults,_ library:PhotoLibrary,
                       _ selection:[URL:Int],_ count:Int,_ limit:Int,month:Int?=nil)->some View {
        ForEach(shots) {photo in
            PhotoTile(photo:photo,project:library.cover(photo,query:store.gallery.query),versions:library.versions[photo.url] ?? [],order:selection[photo.url],limit:limit).id(photo.url)
                .background {
                    if let month=month,let index=result.index[photo.url],(index-shots.startIndex)%count==0 {
                        GalleryMarker(month:month)
                    }
                }
                .onAppear {
                    guard result.list.count>count,let index=result.index[photo.url],(index-shots.startIndex)%count==0 else {return}
                    let direction=index>=ahead.previousRow ? 1:-1
                    ahead.previousRow=index
                    let next=index+direction*count
                    guard result.list.indices.contains(next) else {return}
                    ahead.job?.cancel()
                    ahead.job=Task {
                        try? await Task.sleep(nanoseconds:55_000_000)
                        for shot in result.list[next..<min(next+count,result.list.count)] {
                            guard !Task.isCancelled else {return}
                            _=await PhotoPreviews.shared.load(PreviewRequest(shot,limit:limit,project:library.cover(shot)),prefetch:true)
                        }
                    }
                }
        }
    }
    @ViewBuilder private var emptySearch:some View {
        if store.gallery.onlyNew || store.gallery.editedOnly || store.gallery.filterRaw || !store.gallery.query.isEmpty || store.gallery.cameraModel != nil {
            VStack(spacing:12) {
                Text("没有匹配的相片")
                Button("清除筛选"){store.gallery.onlyNew=false;store.gallery.query="";store.gallery.cameraModel=nil;store.gallery.filterRaw=false;store.gallery.editedOnly=false}
            }
        } else {Text("还没有加星相片").foregroundStyle(.secondary)}
    }
    private func filter(_ name:String,_ enabled:Binding<Bool>)->some View {
        Button {enabled.wrappedValue.toggle()} label:{
            Text(name).font(TypeRamp.control)
                .foregroundColor(enabled.wrappedValue ? .accentColor:.secondary)
                .padding(.horizontal,7).frame(height:26)
                .background(Color.accentColor.opacity(enabled.wrappedValue ? 0.10:0),in:RoundedRectangle(cornerRadius:6))
                .contentShape(Rectangle())
        }.buttonStyle(Quiet()).accessibilityAddTraits(enabled.wrappedValue ? .isSelected:[])
    }
    private func gridMode(_ value:Bool,symbol:String,name:String)->some View {
        let active=store.gallery.uncropped==value
        return Button {store.gallery.uncropped=value} label:{
            StudioGlyph(symbol,14).frame(width:34,height:25).modifier(SegmentFace(active:active))
        }.buttonStyle(Quiet()).help(name).accessibilityLabel(name).accessibilityAddTraits(active ? .isSelected:[])
    }
}

private struct PhotoTile:View {
    @EnvironmentObject var store:Store
    let photo:Photo
    let project:Project?
    let versions:[Project]
    let order:Int?
    let limit:Int
    private var selected:Bool {order != nil}
    @FocusState private var starFocused:Bool
    @State private var hovered=false
    @State private var choosingVersion=false
    var body:some View {
        VStack(spacing:5) {
            Color.primary.opacity(0.04).aspectRatio(1.33,contentMode:.fit)
                .overlay {
                    if let project=project {
                        BrowsePreview(photo:photo,project:store.cameraProof(for:project),limit:limit,fit:store.gallery.uncropped || project.template != "原幅")
                    } else {BrowsePreview(photo:photo,limit:limit,fit:store.gallery.uncropped)}
                }.clipped().cornerRadius(7)
                .overlay(alignment:.bottomLeading) {
                    if photo.raw != nil { Text("RAW + JPG").font(.caption).padding(4).foregroundColor(.white).background(.black.opacity(0.5),in:Capsule()).padding(6) }
                }
                .overlay(RoundedRectangle(cornerRadius:7).strokeBorder(selected ? Color.accentColor:hovered ? .primary.opacity(0.25):.clear,lineWidth:selected ? 2:1))
                .overlay(alignment:.topTrailing) {
                    if !store.browsingCard,let order=order,store.gallery.selected.count>1 {
                        Text("\(order)").font(TypeRamp.reading).foregroundColor(.white)
                            .padding(.horizontal,5).frame(minWidth:20,minHeight:20)
                            .background(Color.accentColor,in:Capsule()).padding(8)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    NSApp.keyWindow?.makeFirstResponder(nil)
                    store.selectPhoto(photo,modifiers:NSEvent.modifierFlags)
                }
                .simultaneousGesture(TapGesture(count:2).onEnded {
                    store.selectPhoto(photo)
                    store.gallery.preview=true
                })
                .accessibilityElement(children:.ignore)
                .accessibilityAddTraits(selected ? [.isButton,.isSelected]:.isButton)
                .accessibilityLabel(photo.name).accessibilityAction{store.selectPhoto(photo)}
            HStack {
                if versions.count>1 {
                    Button {
                        choosingVersion=true
                    } label:{
                        HStack(spacing:3) {
                            Image(systemName:"slider.horizontal.3")
                            Text("\(versions.count)").monospacedDigit()
                        }.font(.system(size:12)).frame(minWidth:21,minHeight:24)
                    }.buttonStyle(Quiet()).foregroundColor(.secondary)
                        .help("查看各个版本")
                        .accessibilityLabel("查看各个版本")
                        .popover(isPresented:$choosingVersion) {
                            VersionStrip(versions:versions) {version in
                                choosingVersion=false
                                store.open(version.id)
                            }
                        }
                }
                Text(project?.name ?? photo.name).lineLimit(1).truncationMode(.middle).font(TypeRamp.detail).foregroundColor(selected ? .primary:.secondary)
                    .frame(maxWidth:.infinity,minHeight:24,alignment:.leading).contentShape(Rectangle())
                    .onTapGesture {store.selectPhoto(photo,modifiers:NSEvent.modifierFlags)}
                if store.browsingCard {
                    if store.cardImported.contains(photo.url) {
                        Text("已导入").font(TypeRamp.detail).foregroundStyle(.secondary).fixedSize()
                    } else {
                        Button {store.selectPhoto(photo,modifiers:.command)} label:{
                            Image(systemName:selected ? "checkmark.circle.fill":"circle")
                                .font(.system(size:15)).foregroundColor(selected ? .accentColor:.secondary)
                                .frame(width:24,height:24).contentShape(Rectangle())
                        }.buttonStyle(Quiet()).focused($starFocused)
                            .opacity(hovered || starFocused || selected || !store.cardState.selected.isEmpty ? 1:0)
                            .accessibilityLabel(selected ? "取消选择":"选择相片")
                    }
                } else {
                    Button {store.toggleStar(photo)} label:{Image(systemName:photo.favorite ? "star.fill":"star").foregroundColor(photo.favorite ? .orange:.secondary).frame(width:24,height:24)}
                        .buttonStyle(Quiet()).focused($starFocused).opacity(hovered || starFocused || photo.favorite ? 1:0).help(photo.favorite ? "取消星标":"加星")
                }
            }.padding(.horizontal,3)
        }.contentShape(Rectangle()).onHover {hovered=$0}.contextMenu {
            let targets=order != nil ? store.selectedPhotos:[photo]
            if store.browsingCard {
                let n=targets.filter{!store.cardImported.contains($0.url)}.count
                Button(n==0 ? "已导入":"导入 \(n) 张…"){store.importCardSelection(targets)}
                    .disabled(n==0 || store.progress != nil || store.readOnly)
                Button("查看相片"){store.selectPhoto(photo);store.gallery.preview=true}
            } else {
                if targets.count>1 {
                    let allStars=targets.allSatisfy(\.favorite)
                    Button(allStars ? "取消所选星标":"所选加星"){store.setStars(targets,!allStars)}
                    Button("导出 \(targets.count) 张…"){store.exportSelection(targets)}
                    Button("从相片库移除所选，保留原片"){store.removeUnedited(targets)}
                    Divider()
                }
                Button("快速查看"){if selected {store.gallery.cursor=photo.url} else {store.selectPhoto(photo)};store.gallery.preview=true}
                Button("编辑"){store.editPhotos(targets)}
                Button("在相机屏幕上显示"){
                    Task {
                        do {
                            try await store.modelSession.loadScreen(photo.url,fill:false)
                            if store.modelSession.screenPhoto==photo.url {store.visit(.area(.home))}
                        } catch {store.error=error.localizedDescription}
                    }
                }
                if let project=project {
                    Divider()
                    ForEach(Array(versions.enumerated()),id:\.element.id) {index,version in
                        Button("\(index+1)  \(version.name) · \(version.template)"){store.open(version.id)}
                    }
                    Button("复制作品") {
                        var copy=project
                        copy.id=UUID();copy.name += " 副本"
                        store.library.projects.insert(copy,at:0);store.open(copy.id)
                    }
                    Button("从原片新建"){store.editPhotos([photo],original:true)}
                }
            }
            Button("在访达中显示"){NSWorkspace.shared.activateFileViewerSelecting([photo.url])}
            if project == nil && targets.count==1 {
                Button("从相片库移除，保留原片"){store.removeUnedited([photo])}
            }
        }
    }
}

private struct VersionStrip:View {
    @EnvironmentObject private var store:Store
    let versions:[Project]
    let open:(Project)->Void
    var body:some View {
        ScrollView {
            LazyVGrid(columns:[GridItem(.fixed(132)),GridItem(.fixed(132))],spacing:12) {
                ForEach(versions) {version in
                    Button {open(version)} label:{
                        VStack(alignment:.leading,spacing:5) {
                            RenderPreview(project:store.cameraProof(for:version),limit:350,miniature:true)
                                .frame(width:124,height:92)
                            Text(version.name).font(TypeRamp.detail).lineLimit(1).truncationMode(.middle)
                                .frame(width:124,alignment:.leading)
                        }.padding(4).contentShape(Rectangle())
                    }.buttonStyle(Quiet()).help(version.template)
                }
            }.padding(12)
        }.frame(width:300,height:min(408,CGFloat((versions.count+1)/2)*135+22))
    }
}

struct QuickPhoto:View {
    @EnvironmentObject var store:Store
    let photo:Photo
    let index:Int
    let urls:[URL]
    let photos:[Photo]
    @State private var information=false
    private var original:Bool {store.reviewOriginal}
    private var page:Int? {store.reviewPage}
    private var home:Bool {store.section == .home}
    private var multiple:Bool {!home && store.gallery.selected.count>1}
    private func move(_ step:Int) {
        if home {store.moveHomePreview(step)}
        else {store.gallery.move(step,in:urls,extend:false)}
    }
    private func select(_ shot:Photo) {
        if home {store.homePreview=shot.url}
        else if multiple {store.gallery.cursor=shot.url}
        else {store.selectPhoto(shot)}
    }
    var body:some View {
        let library=store.galleryLibrary
        let cover=library.cover(photo,query:home ? "":store.gallery.query)
        let preview:Project?=cover.map { item in
            var copy=item
            if let page=page,copy.pages.indices.contains(page) {copy.index=page}
            return copy
        }
        let shots=multiple ? store.selectedPhotos:[photo]
        let details=[photo.model,photo.lens,photo.exposure].filter{!$0.isEmpty}.joined(separator:"  ·  ")
        VStack(spacing:0) {
            HStack(spacing:12) {
                Icon("chevron.left","返回  Esc"){
                    if home {store.homePreview=nil} else {store.gallery.preview=false}
                }
                Text(original ? photo.name:cover?.name ?? photo.name).font(TypeRamp.control).lineLimit(1).truncationMode(.middle)
                if photos.count>1 {
                    Text("\(index+1) / \(urls.count)").font(TypeRamp.detail).monospacedDigit().foregroundStyle(.secondary)
                }
                Spacer(minLength:12)
                if let p=preview {
                    if p.pages.count>1 && !original {
                        Icon("chevron.left","上一页"){store.reviewPage=p.index-1}.disabled(p.index==0)
                        Text("\(p.index+1) / \(p.pages.count)").monospacedDigit()
                        Icon("chevron.right","下一页"){store.reviewPage=p.index+1}.disabled(p.index+1==p.pages.count)
                    }
                    if p.template != "原幅" || p.grades.contains(where:{$0 != Grade()}) || p.page != Project.originals(p.photos).first || !p.signature.isEmpty {
                        Button(original ? "查看调整":"查看原片"){store.reviewOriginal.toggle()}.buttonStyle(Quiet())
                    }
                }
                Icon("info.circle","相片信息  I"){information.toggle()}
                    .keyboardShortcut("i",modifiers:[])
                    .popover(isPresented:$information,arrowEdge:.bottom){
                        ShotDetails(photo:photo,edit:original ? nil:preview,versions:library.versions[photo.url]?.count ?? 0)
                    }
                if store.browsingCard {
                    CardImportButton(shots:shots)
                } else {
                    Icon(photo.favorite ? "star.fill":"star","切换星标"){store.toggleStar(photo)}
                    Button("导出"){
                        if multiple {store.exportSelection(shots)}
                        else {store.exportPhotos([original ? Project(photos:[photo]):preview ?? Project(photos:[photo])])}
                    }.buttonStyle(Quiet()).disabled(store.outputCount>0)
                    Button("编辑"){store.editPhotos(shots,original:original,page:page)}.buttonStyle(Primary())
                }
            }.frame(height:store.showSidebar ? 47:56)
                .padding(.leading,store.showSidebar ? 16:82).padding(.trailing,18)
            Group {
                if let p=preview,!original {BrowsePreview(photo:photo,project:store.cameraProof(for:p),limit:2560,fit:true).id(p.id)}
                else {PhotoLoupe(photo:photo).id(photo.url.absoluteString+String(store.volumeGeneration))}
            }.frame(maxWidth:.infinity,maxHeight:.infinity).padding(.horizontal,20).padding(.vertical,12)
             .onChange(of:photo.url){_ in store.reviewPage=nil;store.reviewOriginal=false}
            if !details.isEmpty && (original || preview==nil || preview?.template=="原幅") {
                Text(details).font(TypeRamp.detail).lineLimit(1).truncationMode(.middle)
                    .foregroundStyle(.secondary).padding(.horizontal,24).padding(.bottom,10)
            }
            if photos.count>1 {
              HStack(spacing:8) {
                Icon("chevron.left","上一张"){move(-1)}.disabled(index==0)
                GeometryReader { bar in
                    ScrollViewReader {proxy in
                        ScrollView(.horizontal,showsIndicators:false) {
                            LazyHStack(spacing:5) {
                                ForEach(photos) {shot in
                                    Button {select(shot)} label:{
                                        Color.clear.frame(width:60,height:44).overlay {
                                            if let edited=library.cover(shot,query:home ? "":store.gallery.query) {
                                                BrowsePreview(photo:shot,project:store.cameraProof(for:edited),limit:150,fit:edited.template != "原幅")
                                            } else {BrowsePreview(photo:shot,limit:150)}
                                        }
                                            .clipShape(RoundedRectangle(cornerRadius:5))
                                            .padding(3)
                                            .overlay(RoundedRectangle(cornerRadius:7).strokeBorder(shot.url==photo.url ? Color.accentColor:.clear,lineWidth:2))
                                            .opacity(shot.url==photo.url ? 1:0.63)
                                    }.buttonStyle(Quiet()).id(shot.url).help(shot.name)
                                }
                            }.padding(.horizontal,4).frame(minWidth:bar.size.width)
                        }.frame(height:52)
                            .onChange(of:photo.url){proxy.scrollTo($0,anchor:.center)}
                            .onAppear{proxy.scrollTo(photo.url,anchor:.center)}
                    }
                }.frame(height:52)
                Icon("chevron.right","下一张"){move(1)}.disabled(index+1==urls.count)
              }.padding(.horizontal,16).padding(.bottom,14)
            }
        }.background(PhotoSurfaceColor())
            .onDisappear{store.reviewOriginal=false;store.reviewPage=nil}
    }
}

private struct ShotDetails:View {
    let photo:Photo
    let edit:Project?
    let versions:Int
    private func field(_ name:String,_ value:String)->some View {
        Group {
            if !value.isEmpty {
                HStack(alignment:.firstTextBaseline,spacing:10) {
                    Text(name).foregroundStyle(.secondary).frame(width:54,alignment:.leading)
                    Text(value).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
                }
            }
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:9) {
            Text(photo.url.lastPathComponent).font(TypeRamp.section).lineLimit(2).truncationMode(.middle).textSelection(.enabled)
            let bytes=(try? photo.url.resourceValues(forKeys:[.fileSizeKey]))?.fileSize
            let size=bytes.map{"  ·  "+ByteCountFormatter.string(fromByteCount:Int64($0),countStyle:.file)} ?? ""
            field("尺寸","\(photo.width) × \(photo.height)"+size)
            field("拍摄",photo.date)
            field("机身",photo.model)
            field("镜头",photo.lens)
            field("参数",photo.exposure)
            if let raw=photo.raw {field("RAW",raw.lastPathComponent)}
            if versions>0 {
                Divider()
                field("作品","\(versions) 个版本")
                if let edit=edit {
                    if edit.template != "原幅" {field("版式",edit.template)}
                    field("LUT",edit.grades.filter{$0.lut != nil}.map(\.look).joined(separator:"、"))
                }
            }
            Button("在访达中显示"){NSWorkspace.shared.activateFileViewerSelecting([photo.url]+[photo.raw].compactMap{$0})}
                .buttonStyle(.link).padding(.top,3)
        }.font(TypeRamp.control).padding(18).frame(width:297,alignment:.leading)
    }
}
