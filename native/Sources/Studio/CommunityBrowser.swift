import SwiftUI

extension Store {
    func revealS5L(_ preset:Preset) {
        let files=files,community=localSources[preset.url]?.style
        Task {
            do {
                let output=try await Task.detached(priority:.userInitiated) {try files.preparedS5L(preset,community:community)}.value
                NSWorkspace.shared.activateFileViewerSelecting([output])
            } catch {self.error=error.localizedDescription}
        }
    }
    func isSaved(_ entry:CommunityEntry)->Bool {
        library.favorites.contains(entry.key) || library.savedLooks.contains{$0.key==entry.key}
    }
    func toggleSaved(_ entry:CommunityEntry) {
        let saved=isSaved(entry)
        let ids=library.savedLooks.filter{$0.key==entry.key}.map(\.id)
        library.favorites.subtract(ids+[entry.key,entry.id])
        library.savedLooks.removeAll{$0.key==entry.key}
        if !saved {library.favorites.insert(entry.key);library.savedLooks.insert(entry,at:0)}
        saveSoon()
    }
    func downloaded(_ entry:CommunityEntry)->CommunityEntry? {
        library.downloads.first{$0.key==entry.key}
    }
    func localPreset(_ entry:CommunityEntry)->Preset? {
        guard let copy=downloaded(entry) else {return nil}
        if let files=copy.files {return library.presets.first{files.contains($0.url)}}
        guard library.downloads.filter({$0.files==nil && $0.name==copy.name}).count==1 else {return nil}
        let matches=library.presets.filter{$0.name==copy.name}
        return matches.count==1 ? matches.first:nil
    }
}

struct CommunityGrid {
    let columns:Int
    let width:CGFloat
    let gap:CGFloat=16
    init(_ available:CGFloat) {
        let space=max(1,available-48)
        columns=max(1,Int((space+gap)/(204+gap)))
        width=max(1,floor((space-gap*CGFloat(columns-1))/CGFloat(columns)))
    }
    var height:CGFloat {floor(width*2/3)}
}

struct LookScope:View {
    @EnvironmentObject private var store:Store
    var body:some View {
        HStack(spacing:1) {
            scope("本地",local:true)
            scope("发现",local:false)
        }.segmentRail()
    }
    private func scope(_ title:String,local:Bool)->some View {
        let selected=store.looks.local==local
        return Button {store.looks.chooseScope(local:local)} label:{
            Text(title).font(.system(size:13,weight:selected ? .medium:.regular))
                .frame(width:68,height:25).modifier(SegmentFace(active:selected))
        }.buttonStyle(Quiet())
    }
}

struct TransferStatus:View {
    @EnvironmentObject private var store:Store
    @ObservedObject private var usb=DirectCamera.shared
    var body:some View {
        if let selection=store.cameraSelection {
            HStack(spacing:9) {
                if usb.busy {
                    ProgressView().controlSize(.small)
                    if let label=usb.progress {Text(label).font(TypeRamp.detail.monospacedDigit()).foregroundStyle(.secondary)}
                } else {
                    Button("取消"){store.endCameraSelection()}.buttonStyle(Quiet())
                    Text("DC-S9").font(TypeRamp.section)
                    Text("可用 \(selection.free.count)").foregroundStyle(.secondary).font(TypeRamp.detail)
                }
            }.lineLimit(1)
        }
    }
}

struct LookSearch:View {
    @ObservedObject private var usb=DirectCamera.shared
    @EnvironmentObject private var store:Store
    var body:some View {
        let local=store.looks.local
        HStack(spacing:9) {
            SearchBox(prompt:"搜索名称或作者",text:local ? $store.looks.query:$store.looks.communityQuery)
                .id(local).frame(width:182)
            if let selection=store.cameraSelection {
                Button(selection.urls.isEmpty ? "写入":"写入 \(selection.urls.count) 项"){usb.sendSelected(store)}
                    .buttonStyle(Primary()).disabled(usb.busy || selection.urls.isEmpty || selection.urls.count>selection.free.count)
            }
        }
    }
}

struct Looks:View {
    @EnvironmentObject var store:Store
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var items:[CommunityEntry]=[]
    @State private var loading=false
    @State private var problem:String?
    @State private var downloading:String?
    @State private var retry=0
    @State private var fallback:Photo?
    private var tab:String {store.looks.tab}
    private var requestID:String {"\(tab)-\(store.looks.topic)-\(store.looks.offset)-\(retry)"}
    var body:some View {
        let inspecting=store.looks.inspected != nil
        ZStack {
            VStack(spacing:0) {
                if !store.looks.local {discovery}
                else if let photo=store.looks.reference {
                    HStack(spacing:10) {
                        Button(photo.name){store.chooseReference()}.buttonStyle(.link).lineLimit(1).truncationMode(.middle).help("更换相片")
                        Button("结束预览"){store.clearReference()}.buttonStyle(.plain)
                        Spacer()
                    }.font(TypeRamp.control).padding(.horizontal,24).frame(height:32)
                }
                if store.looks.local {LookFilters()}
                if tab=="本地预设" && store.library.presets.isEmpty {
                    EmptyLibrary {
                        Button("导入 LUT…"){store.importPresets()}.buttonStyle(Primary()).help("选择 .cube、.vlt 或 .S5L 文件")
                    }
                }
                else {grid.padding(.top,store.looks.local ? 12:0)}
            }.opacity(inspecting ? 0:1).allowsHitTesting(!inspecting).accessibilityHidden(inspecting)
            if let item=store.looks.inspected {
                LookDetail(look:item,downloading:downloading,download:download,fallback:fallback)
                    .id(item.id).transition(.opacity)
            }
        }.animation(reduced ? nil:.easeOut(duration:0.12),value:inspecting)
            .task(id:requestID){await refresh()}
            .task(id:store.lutPreviewKey) {
                let next=await store.cameraPreview(preferred:nil)
                if !Task.isCancelled {fallback=next}
            }
    }

    private var discovery:some View {
        HStack(spacing:5) {
            if tab=="收藏" {
                Button("返回"+store.looks.lastSource){store.looks.filterFavorites()}.buttonStyle(Quiet())
                Text("社区收藏").font(TypeRamp.control).foregroundStyle(.secondary)
                Spacer()
            } else {
                source("LUMIX Lab")
                source("排行")
                source("松影俱乐部")
                if store.library.discoveryIndex?.isEmpty==false {source("离线")}
                Spacer(minLength:4)
                if loading {ProgressView().controlSize(.small)}
                if tab=="LUMIX Lab" {
                    Icon("chevron.left","上一页"){store.looks.offset-=30}.disabled(store.looks.offset==0 || loading)
                    Text("\(store.looks.offset/30+1)").font(TypeRamp.reading).frame(minWidth:19)
                        .accessibilityLabel("第 \(store.looks.offset/30+1) 页")
                    Icon("chevron.right","下一页"){store.looks.offset+=30}.disabled(items.count<30 || loading)
                } else if tab=="松影俱乐部" {
                    ForEach(Community.categories.indices,id:\.self) {index in
                        Button {store.looks.topic=index} label:{
                            Text(Community.categories[index]).font(TypeRamp.control).padding(.horizontal,7).frame(height:28)
                        }.buttonStyle(Quiet(selected:store.looks.topic==index))
                    }
                }
            }
        }.frame(height:32).padding(.horizontal,16).padding(.top,7).padding(.bottom,14)
    }
    private func source(_ name:String)->some View {
        let active=tab==name
        return Button {store.looks.tab=name} label:{
            Text(name).font(.system(size:13,weight:active ? .semibold:.regular))
                .foregroundColor(active ? .primary:.secondary).padding(.horizontal,8)
                .frame(height:29).contentShape(Rectangle())
        }.buttonStyle(Quiet()).accessibilityAddTraits(active ? .isSelected:[])
    }
    private var grid:some View {
        GeometryReader {geo in
            let layout=CommunityGrid(geo.size.width)
            let results=entries
            ScrollViewReader {proxy in
                ScrollView {
                    if let problem=problem {
                        Text(problem).foregroundStyle(.secondary).padding(.top,104)
                        Button("重新加载"){retry+=1}
                    } else if !loading && results.isEmpty {
                        Text("暂无匹配的预设").foregroundStyle(.secondary).padding(.top,104)
                    }
                    let ids=results.map(\.id)
                    let tiles=Dictionary(results.map{($0.id,$0)},uniquingKeysWith:{a,_ in a})
                    LUTReorder(ids:ids,layout:layout,enabled:store.looks.local && store.cameraSelection==nil && !store.readOnly,move:{a,b in
                        guard let from=tiles[a]?.preset?.url,let to=tiles[b]?.preset?.url else {return}
                        if store.library.reorderPresets(from,to:to,visible:results.compactMap{$0.preset?.url}) {store.saveSoon()}
                    }) {key in
                        if let item=tiles[key] {
                            LookTile(item:item,layout:layout,downloading:downloading,fallback:fallback,open:{
                                NSApp.keyWindow?.makeFirstResponder(nil)
                                store.looks.inspect(item,in:results)
                            },download:download)
                        }
                    }.padding(.bottom,26).frame(width:geo.size.width)
                }.id(requestID+"|"+(tab=="本地预设" ? store.looks.query:store.looks.communityQuery))
                .onAppear {if tab=="本地预设",let url=store.looks.selection {proxy.scrollTo(url.absoluteString)}}
                .onChange(of:store.looks.selection) {url in
                    if tab=="本地预设",let url=url {proxy.scrollTo(url.absoluteString)}
                }
            }
        }
    }
    private var entries:[LookItem] {
        if tab=="本地预设" {return store.localLooks}
        let results=tab=="收藏" ? store.library.savedLooks:(tab=="离线" ? store.library.discoveryIndex ?? []:items)
        let query=store.looks.communityQuery.trimmingCharacters(in:.whitespacesAndNewlines)
        let words=query.split(whereSeparator:\.isWhitespace).map(String.init)
        return results.filter {item in
            guard !words.isEmpty else {return true}
            let fields:[String?]=[item.name,item.author,item.topic,item.style,item.source,item.overview,item.grids?.map(String.init).joined(separator:" ")]
            let text=fields.compactMap{$0}.joined(separator:" ")
            return words.allSatisfy{text.localizedCaseInsensitiveContains($0)}
        }.map(LookItem.init)
    }
    private func refresh() async {
        problem=nil;items=[];loading=false
        guard ["LUMIX Lab","排行","松影俱乐部"].contains(tab) else{return}
        loading=true
        do {
            let list = try await (tab=="松影俱乐部" ? Community.song(store.looks.topic) : Community.lab(top:tab=="排行",offset:store.looks.offset))
            if !Task.isCancelled {items=list;loading=false;store.library.remember(list);store.saveSoon()}
        } catch {if !Task.isCancelled {problem=error.localizedDescription;loading=false}}
    }
    private func download(_ entry:CommunityEntry) {
        guard downloading==nil else {return}
        downloading=entry.key
        Task {
            defer {downloading=nil}
            do {
                let download=try await Community.download(entry,files:store.files)
                let presets=download.presets
                for preset in presets where !store.library.presets.contains(where:{$0.url==preset.url}) {store.library.presets.append(preset)}
                var record=entry
                record.style=download.communityStyle
                record.files=presets.map(\.url)
                store.library.downloads.removeAll{$0.key==entry.key}
                store.library.downloads.insert(record,at:0)
                store.saveSoon()
                store.info=download.warnings.first.map{"已保留 CUBE，未生成 S5L · "+$0} ?? "已加入本地 LUT 库"
            } catch {store.error=error.localizedDescription}
        }
    }
}

private struct TransferTile<Cover:View>:View {
    @EnvironmentObject private var store:Store
    @ObservedObject private var usb=DirectCamera.shared
    let preset:Preset
    let metadata:String
    let selection:S9Selection
    let layout:CommunityGrid
    let cover:Cover
    @State private var machineName:String?
    var body:some View {
        let selected=selection.urls.contains(preset.url)
        let conflict=selection.conflict(preset,title:machineName)
        let blocked = !selected && (conflict != nil || selection.urls.count>=selection.free.count)
        LUTGridTile(title:machineName ?? preset.name,metadata:conflict ?? metadata,layout:layout,selected:selected,open:{
            guard !usb.busy,!blocked else {return}
            if selected {store.cameraSelection?.urls.remove(preset.url)}
            else {store.cameraSelection?.urls.insert(preset.url)}
        },cover:cover.opacity(blocked ? 0.72:1),tools:Group {
            if conflict==nil {
                Image(systemName:selected ? "checkmark.circle.fill":"circle").font(.title3)
                    .symbolRenderingMode(.palette).foregroundStyle(Color.white,selected ? Color.accentColor:Color.clear)
                    .shadow(radius:1).allowsHitTesting(false)
            }
        },actionLabel:selected ? "取消选择":"选择")
        .allowsHitTesting(!blocked)
        .disabled(usb.busy)
        .accessibilityAddTraits(selected ? .isSelected:[])
        .task(id:preset) {
            let source=preset,style=selection.styles[preset.url]
            let title=await Task.detached(priority:.userInitiated) {CameraTitle.preview(source,community:style)}.value
            if !Task.isCancelled {machineName=title}
        }
    }
}

private struct LookTile:View {
    @Environment(\.lutDrag) private var drag
    @EnvironmentObject var store:Store
    let item:LookItem
    @State private var picker:LUTPhotoTarget?
    let layout:CommunityGrid
    let downloading:String?
    let fallback:Photo?
    let open:()->Void
    let download:(CommunityEntry)->Void
    @State private var over=false
    @State private var size=""
    @FocusState private var focused:Bool
    @Environment(\.accessibilityReduceMotion) private var reduced
    private var selected:Bool {
        guard let p=item.preset else {return false}
        return store.cameraSelection?.urls.contains(p.url) ?? (store.looks.selection==p.id)
    }
    private var saved:Bool {item.preset?.favorite ?? item.entry.map(store.isSaved) ?? false}
    private var metadata:String {
        if let p=item.preset,let author=p.author {
            return [author,p.collection ?? ""].filter{!$0.isEmpty}.joined(separator:"  ·  ")
        }
        if let entry=item.entry {
            return [entry.author,entry.subtitle ?? ""].filter{!$0.isEmpty}.joined(separator:"  ·  ")
        }
        guard let p=item.preset else {return ""}
        return [p.url.pathExtension.uppercased(),size].filter{!$0.isEmpty}.joined(separator:"  ·  ")
    }
    private func favorite() {
        if let p=item.preset {store.favoritePreset(p)}
        else if let e=item.entry {store.toggleSaved(e)}
    }
    private var cover:some View {
        LUTGridImage(art:store.artwork(local:item.preset,source:item.entry,fallback:fallback))
    }
    var body:some View {
        let active=over || focused
        if let selection=store.cameraSelection,let p=item.preset {
            TransferTile(preset:p,metadata:metadata,selection:selection,layout:layout,cover:cover)
        } else {
        LUTGridTile(title:item.name,metadata:metadata,layout:layout,selected:selected,open:open,
                    cover:cover,tools:actions(active).focused($focused))
            .contentShape(Rectangle()).onHover{over=$0}
            .animation(reduced ? nil:.easeOut(duration:0.1),value:active)
            .contextMenu {
                Button("查看详情",action:open)
                Button(saved ? "取消收藏":"收藏",action:favorite)
                if let p=item.preset {
                    Button("选择预览相片…"){picker = .local(p)}.disabled(store.readOnly)
                    if store.library.sharedPreview(p) != nil {
                        Button("恢复默认预览"){store.setLUTPhoto(nil,for:.local(p))}.disabled(store.readOnly)
                    }
                    if ["cube","vlt"].contains(p.url.pathExtension.lowercased()) {
                        Button("显示 S5L 文件…") {store.revealS5L(p)}
                    }
                    Button("在访达中显示"){NSWorkspace.shared.activateFileViewerSelecting([p.url])}
                } else if let e=item.entry {
                    Button(store.downloaded(e)==nil ? "下载并加入 LUT 库":"重新下载"){download(e)}.disabled(downloading != nil)
                }
            }
            .sheet(item:$picker){LUTPhotoPicker(target:$0).environmentObject(store)}
            .task(id:item.id) {
                guard let p=item.preset,item.entry==nil else {return}
                size=await localSize(p.url)
            }
        }
    }
    private func actions(_ active:Bool)->some View {
        let remote=item.preset==nil ? item.entry:nil
        let done=remote.flatMap(store.downloaded) != nil
        return HStack(spacing:3) {
            if done {favoriteButton(active)}
            if let entry=remote {
                if downloading==entry.key {
                    ProgressView().controlSize(.small).frame(width:29,height:29).background(.regularMaterial,in:Circle())
                } else if done {
                    tool("checkmark","已下载，查看详情",visible:true,filled:false,action:open)
                } else {
                    tool("arrow.down","下载并加入 LUT 库",visible:active,filled:false){download(entry)}.disabled(downloading != nil)
                }
            }
            if !done {favoriteButton(active)}
        }
    }
    private func favoriteButton(_ active:Bool)->some View {
        tool("heart",saved ? "取消收藏":"收藏",visible:active || saved,filled:saved,action:favorite)
    }
    private func tool(_ symbol:String,_ title:String,visible:Bool,filled:Bool,action:@escaping ()->Void)->some View {
        Button(action:{if drag?.moving != true {action()}}) {
            Image(systemName:filled ? symbol+".fill":symbol)
                .font(.system(size:13,weight:.medium)).foregroundColor(filled ? .pink:.primary)
                .frame(width:29,height:29).background(.regularMaterial,in:Circle()).contentShape(Circle())
        }.buttonStyle(.plain).accessibilityLabel(title).help(title)
            .opacity(visible ? 1:0).allowsHitTesting(visible)
    }
}

func localSize(_ url:URL) async ->String {
    guard let bytes=try? url.resourceValues(forKeys:[.fileSizeKey]).fileSize else {return "不可用"}
    return ByteCountFormatter.string(fromByteCount:Int64(bytes),countStyle:.file)
}

private struct LookFilters:View {
    @EnvironmentObject var store:Store
    var body:some View {
        let presets=store.library.presets
        let choices=LookFilter.choices(presets).filter {choice in
            choice==store.looks.filter || !presets.allSatisfy(choice.includes)
        }
        if !choices.isEmpty || store.looks.filter != nil || store.looks.favorites {
            HStack(spacing:12) {
                if !choices.isEmpty || store.looks.filter != nil {
                    Button("全部"){store.looks.filter=nil;store.looks.favorites=false}.buttonStyle(Quiet())
                        .foregroundColor(store.looks.filter==nil && !store.looks.favorites ? .accentColor:.secondary)
                }
                if store.looks.favorites {
                    Button("已收藏 ×"){store.looks.favorites=false}.buttonStyle(Quiet()).foregroundStyle(Color.accentColor)
                }
                ScrollView(.horizontal,showsIndicators:false) {
                    HStack(spacing:14) {
                        ForEach(choices,id:\.self) {choice in
                            let active=store.looks.filter==choice
                            Button(choice.label){store.looks.filter=active ? nil:choice}
                                .buttonStyle(Quiet()).foregroundColor(active ? .accentColor:.primary)
                                .accessibilityAddTraits(active ? .isSelected:[])
                        }
                    }
                }
            }.font(TypeRamp.control).frame(height:29).padding(.horizontal,24)
            .onChange(of:choices) {list in
                if let current=store.looks.filter,!list.contains(current) {store.looks.filter=nil}
            }
        }
    }
}

struct LUTGridTile<Cover:View,Tools:View>:View {
    let title:String
    let metadata:String
    let layout:CommunityGrid
    let selected:Bool
    let open:()->Void
    let cover:Cover
    let tools:Tools
    @Environment(\.lutDrag) private var drag
    private func activate(){if drag?.moving != true {open()}}
    var actionLabel:String="查看详情"
    var body:some View {
        let shape=RoundedRectangle(cornerRadius:7,style:.continuous)
        VStack(alignment:.leading,spacing:9) {
            Button(action:activate) {
                Color.primary.opacity(0.055)
                    .frame(width:layout.width,height:layout.height)
                    .overlay {cover}
                    .clipShape(shape).contentShape(Rectangle())
                    .overlay {if selected {shape.strokeBorder(Color.accentColor,lineWidth:2)}}
            }.buttonStyle(Quiet(image:true)).accessibilityLabel(title+"，"+actionLabel)
             .overlay(alignment:.topTrailing) {tools.padding(7)}
            Button(action:activate) {
                VStack(alignment:.leading,spacing:4) {
                    Text(title).font(.system(size:14,weight:.medium))
                    Text(metadata).font(TypeRamp.detail).foregroundStyle(.secondary)
                }.lineLimit(1).frame(maxWidth:.infinity,alignment:.leading).frame(height:39).contentShape(Rectangle())
            }.buttonStyle(.plain).help(title+"  "+metadata)
        }.frame(width:layout.width)
    }
}
