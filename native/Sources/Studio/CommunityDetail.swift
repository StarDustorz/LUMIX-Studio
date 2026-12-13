import SwiftUI

struct LUTDetailLayout<ImageView:View,Inspector:View>:View {
    @ViewBuilder let image:ImageView
    @ViewBuilder let inspector:Inspector
    var body:some View {
        GeometryReader {geo in
            let compact=geo.size.width<850
            let inset:CGFloat=compact ? 20:30
            HStack(alignment:.top,spacing:compact ? 22:32) {
                image
                ScrollView {
                    VStack(alignment:.leading,spacing:20) {
                        inspector
                    }.frame(maxWidth:.infinity,alignment:.leading).padding(.top,4).padding(.bottom,12)
                }.frame(width:min(355,max(245,geo.size.width*0.295)))
            }.padding(.horizontal,inset).padding(.top,12).padding(.bottom,22)
        }
    }
}

struct LookDetail:View {
    @EnvironmentObject private var store:Store
    let look:LookItem
    let downloading:String?
    let download:(CommunityEntry)->Void
    var fallback:Photo?=nil
    @State private var picker:LUTPhotoTarget?
    @State private var full:CommunityEntry?
    @State private var error:String?
    @State private var attempt=0
    @State private var canApply=false
    @State private var bytes=""
    @State private var dimension:Int?
    @State private var declaration:String?
    private var source:CommunityEntry? {full ?? look.entry}
    private var preset:Preset? {
        guard let p=look.preset else {return nil}
        return store.library.presets.first{$0.id==p.id} ?? p
    }

    var body:some View {
        LUTDetailLayout {
            LUTDetailImage(art:store.artwork(local:preset,source:source,fallback:fallback),ready:$canApply)
        } inspector: {
            heading
            actions
            if let overview=source?.overview {
                Text(overview).font(.system(size:14)).lineSpacing(5).textSelection(.enabled)
                    .fixedSize(horizontal:false,vertical:true)
            }
            facts
            if error != nil {
                Button("重新载入详情"){attempt+=1}.buttonStyle(.link).help(error ?? "")
            } else if source != nil && full==nil && source?.overview==nil && store.looks.tab != "离线" {ProgressView().controlSize(.small)}
        }
        .sheet(item:$picker){LUTPhotoPicker(target:$0).environmentObject(store)}
        .task(id:look.id) {
            guard let p=preset else {return}
            bytes=await localSize(p.url)
            if p.url.pathExtension.lowercased()=="cube" {
                declaration=await Task.detached {
                    guard let file=try? FileHandle(forReadingFrom:p.url) else {return "无法读取"}
                    defer {try? file.close()}
                    let meta=CubeStyle((try? file.read(upToCount:65536)) ?? Data())
                    return meta.issue ?? meta.declared ?? "未声明"
                }.value
            }
            dimension=await Task.detached(priority:.utility){try? colorCube(p.url).size}.value
        }
        .task(id:attempt) {
            guard let entry=look.entry,store.looks.tab != "离线" else {return}
            error=nil
            do {
                let detail=try await Community.detail(entry)
                guard !Task.isCancelled,store.looks.inspected?.id==look.id else {return}
                full=detail
                store.looks.browsing[store.looks.position].entry=detail
                store.cacheDetail(detail)
            } catch {if !Task.isCancelled {self.error=error.localizedDescription}}
        }
    }

    private var heading:some View {
        VStack(alignment:.leading,spacing:12) {
            Text(preset?.name ?? source?.name ?? look.name).font(.system(size:23,weight:.semibold)).textSelection(.enabled)
                .fixedSize(horizontal:false,vertical:true)
            if let item=source,!item.author.isEmpty {
                HStack(spacing:8) {
                    if let url=item.avatar {
                        CommunityImage(url:url){phase in
                            if let image=phase.image {
                                image.resizable().scaledToFill().frame(width:26,height:26).clipShape(Circle())
                            } else {Color.clear.frame(width:0,height:0)}
                        }.id(url)
                    }
                    Text(item.author).font(TypeRamp.row).foregroundStyle(.secondary).textSelection(.enabled)
                }
            }
        }
    }
    @ViewBuilder private var actions:some View {
        if let p=preset {
            HStack(spacing:8) {
                if store.artwork(local:p,source:source,fallback:fallback).photo != nil {
                    Button(store.looks.target==nil ? "创建作品":"应用到作品"){
                        if store.looks.target==nil,let photo=store.library.sharedPreview(p) {store.start([photo]);store.use(p)}
                        else {store.applyPreview(p)}
                    }
                        .buttonStyle(Primary()).disabled(!canApply)
                } else {
                    Button("选择预览相片…"){picker = .local(p)}.buttonStyle(Primary()).disabled(store.readOnly)
                }
                Icon(p.favorite ? "heart.fill":"heart",p.favorite ? "取消收藏":"收藏"){store.favoritePreset(p)}
                    .foregroundColor(p.favorite ? .pink:.primary)
            }
            if store.looks.target==nil,let photo=store.library.sharedPreview(p) {
                HStack {
                    Button(photo.name){picker = .local(p)}.buttonStyle(.link).lineLimit(1).truncationMode(.middle).help("更换预览相片")
                    Spacer()
                    Icon("xmark.circle","恢复默认预览"){store.setLUTPhoto(nil,for:.local(p))}
                }.disabled(store.readOnly)
            } else if let photo=store.looks.reference {
                HStack(spacing:6) {
                    Button(photo.name){store.chooseReference(focus:true)}
                        .buttonStyle(.link).lineLimit(1).truncationMode(.middle).help("更换相片")
                    Spacer(minLength:0)
                    Icon("xmark.circle","结束相片预览"){canApply=false;store.clearReference()}
                }
            }
        } else if let item=source {remoteActions(item)}
    }
    private func remoteActions(_ item:CommunityEntry)->some View {
        let saved=store.isSaved(item)
        return HStack(spacing:10) {
            if downloading==item.key {
                ProgressView().controlSize(.small).frame(height:29)
            } else if let preset=store.localPreset(item) {
                Button("在本地预设中查看") {
                    store.looks.closeDetail()
                    store.openHomePreset(preset)
                }.buttonStyle(Primary()).contextMenu {
                    Button("重新下载"){download(item)}.disabled(downloading != nil)
                    Button("在访达中显示"){NSWorkspace.shared.activateFileViewerSelecting([preset.url])}
                }
            } else {
                Button(store.downloaded(item)==nil ? "下载 LUT":"重新下载"){download(item)}
                    .buttonStyle(Primary()).disabled(downloading != nil)
            }
            Icon(saved ? "heart.fill":"heart",saved ? "取消收藏":"收藏"){store.toggleSaved(item)}
                .foregroundColor(saved ? .pink:.primary)
        }
    }

    private var facts:some View {
        VStack(spacing:12) {
            Divider().padding(.bottom,3)
            if let item=source {
                fact("来源",item.source)
                if let topic=item.topic {fact("专题",topic)}
                if let style=item.style {fact("社区格调",["STD":"标准 (STD)","VLOG":"V-Log"][style] ?? style)}
                if let grids=item.grids,!grids.isEmpty {fact(preset==nil ? "网格":"提供的网格",grids.map{"\($0)³"}.joined(separator:"、"))}
                if let count=item.downloads {fact("下载量",count.formatted())}
                if let url=item.page,url.host=="www.panasonicshuma.cn",url.scheme=="https" {
                    Link("查看原专题",destination:url).frame(maxWidth:.infinity,alignment:.leading)
                }
            }
            if let p=preset {
                if source != nil {Divider()}
                fact("格式",p.url.pathExtension.uppercased())
                if let declaration=declaration {fact("文件格调",declaration)}
                if let author=p.author {fact("作者",author)}
                if let collection=p.collection {fact("集合",collection)}
                if let family=p.family {fact("版本组",family)}
                if let tags=p.tags {fact("标签",tags.joined(separator:" · "))}
                if let n=dimension {fact("本地网格","\(n)³")}
                if !bytes.isEmpty {fact("大小",bytes)}
                Button("在访达中显示"){NSWorkspace.shared.activateFileViewerSelecting([p.url])}
                    .buttonStyle(.link).frame(maxWidth:.infinity,alignment:.leading)
            } else if let item=source,let local=store.localPreset(item) {
                fact("本地格式",local.url.pathExtension.uppercased())
            }
        }
    }
    private func fact(_ name:String,_ value:String)->some View {
        HStack(alignment:.firstTextBaseline) {
            Text(name).foregroundStyle(.secondary)
            Spacer()
            Text(value).multilineTextAlignment(.trailing).textSelection(.enabled)
        }.font(.system(size:13))
    }
}

struct SampleComparison:View {
    @EnvironmentObject private var store:Store
    let entry:CommunityEntry?
    var photo:Photo?
    var grade:Grade?
    @Binding var ready:Bool
    var independent=false
    @State private var ownComparison=false
    @State private var images:(CGImage,CGImage)?
    @State private var issue:String?
    @State private var remoteSplit=0.5
    @State private var raw=false
    @State private var retry=0
    @GestureState private var pressed=false
    private var comparing:Bool {
        get {independent ? ownComparison:photo==nil ? store.looks.comparing:store.looks.compare}
        nonmutating set {
            if independent {ownComparison=newValue} else if photo==nil {store.looks.comparing=newValue} else {store.looks.compare=newValue}
        }
    }
    private var split:Double {
        get {independent || photo==nil ? remoteSplit:store.looks.split}
        nonmutating set {
            if independent || photo==nil {remoteSplit=newValue} else {store.looks.split=newValue}
        }
    }
    private var mode:Int {comparing ? 1:raw ? 0:2}
    var body:some View {
        VStack(spacing:12) {
            ZStack {
                Color.clear
                if photo != nil {
                    if let pair=images {
                        Image(decorative:pair.1,scale:1).resizable().scaledToFit()
                            .overlay {comparison(Image(decorative:pair.0,scale:1))}
                    } else if let issue=issue {
                        VStack {Text(issue).foregroundStyle(.secondary);reload}
                    } else {ProgressView().controlSize(.small)}
                } else if let entry=entry,let url=entry.image {
                    CommunityImage(url:url) {phase in
                        if let effect=phase.image {
                            effect.resizable().scaledToFit()
                                .overlay {
                                    if let before=entry.original {
                                        CommunityImage(url:before) {source in
                                            if let original=source.image {comparison(original)}
                                            else if mode != 2 {
                                                if source.error != nil {reload} else {ProgressView()}
                                            } else {Color.clear}
                                        }
                                    }
                                }
                        } else if phase.error != nil {reload}
                        else {ProgressView().controlSize(.small)}
                    }.id(retry)
                } else {Text("暂无样片").foregroundStyle(.secondary)}
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
            if photo != nil || entry?.original != nil {
                HStack(spacing:2) {
                    ForEach(0..<3,id:\.self) {index in
                        Button {
                            comparing=index==1
                            raw=index==0
                            if index==1 {split=0.5}
                        } label:{
                            Text(["原图","对比","效果"][index]).font(TypeRamp.control)
                                .frame(width:58,height:26).modifier(SegmentFace(active:mode==index))
                        }.buttonStyle(Quiet())
                    }
                }.segmentRail().disabled(photo != nil && images==nil)
            }
        }.task(id:retry) {
            guard let photo=photo,let grade=grade else {return}
            issue=nil;images=nil;ready=false
            let job=Task.detached(priority:.userInitiated) { () throws -> (CGImage,CGImage) in
                try Task.checkCancellation()
                let base=try Renderer.photograph(photo,grade:Grade(),limit:1920)
                try Task.checkCancellation()
                return (base,try Renderer.photograph(photo,grade:grade,limit:1920))
            }
            do {
                let loaded=try await withTaskCancellationHandler(operation:{try await job.value},onCancel:{job.cancel()})
                try Task.checkCancellation()
                images=loaded;ready=true
            } catch {if !Task.isCancelled {issue=error.localizedDescription}}
        }
    }
    private var reload:some View {
        Button("重新加载样片"){retry+=1}.buttonStyle(.bordered)
    }
    private func comparison(_ original:Image)->some View {
        GeometryReader {geo in
            let size=geo.size
            let x=split*size.width
            ZStack(alignment:.leading) {
                original.resizable().scaledToFill().frame(width:size.width,height:size.height).clipped()
                    .mask(alignment:.leading){Rectangle().frame(width:mode==1 ? x:mode==0 || pressed ? size.width:0)}
                if mode==1 {
                    Rectangle().fill(.white).frame(width:1.5).position(x:x,y:size.height/2)
                    Image(systemName:"arrow.left.and.right").font(.caption.weight(.medium)).foregroundColor(.black)
                        .frame(width:25,height:25).background(.white,in:Circle()).shadow(color:.black.opacity(0.16),radius:2)
                        .position(x:max(13,min(size.width-13,x)),y:size.height/2)
                }
            }.frame(width:size.width,height:size.height).contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance:0)
                    .updating($pressed){_,state,_ in state=true}
                    .onChanged{event in
                        guard size.width>0 else {return}
                        if abs(event.translation.width)>3 && !comparing {comparing=true}
                        if mode==1 {split=min(1,max(0,event.location.x/size.width))}
                    })
                .simultaneousGesture(TapGesture(count:2).onEnded{comparing=true;split=0.5})
                .overlay {if mode==1 {CursorArea(.resizeLeftRight).allowsHitTesting(false)}}
        }
    }
}

extension Store {
    func cacheDetail(_ entry:CommunityEntry) {
        library.remember([entry])
        var changed=true
        if let i=library.savedLooks.firstIndex(where:{$0.key==entry.key}) {
            var saved=entry
            saved.id=library.savedLooks[i].id
            saved.files=library.savedLooks[i].files
            if library.savedLooks[i] != saved {library.savedLooks[i]=saved;changed=true}
        }
        if let i=library.downloads.firstIndex(where:{$0.key==entry.key}) {
            var copy=entry
            copy.files=library.downloads[i].files
            if library.downloads[i] != copy {library.downloads[i]=copy;changed=true}
        }
        if changed {saveSoon()}
    }
}
