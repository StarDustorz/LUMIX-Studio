import SwiftUI

struct Editor:View {
    @EnvironmentObject var store:Store
    @Environment(\.colorScheme) var scheme
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    let p:Project
    private var sideColor:Color {Color(white:scheme == .dark ? 0.168:0.989)}
    private var focused:Bool {store.session.focusMode}
    var body:some View {
        GeometryReader {geo in
            let columns=EditorColumns(width:geo.size.width)
            workspace(columns)
        }
    }
    private func workspace(_ columns:EditorColumns)->some View {
        VStack(spacing:0) {
            if !focused {
                EditBar(p:p,columns:columns).background(sideColor)
                Divider()
            }
            HStack(spacing:0) {
                if !focused && store.session.layersVisible {
                    LayerBrowser(p:p).frame(width:columns.layers).background(sideColor)
                    Divider()
                }
                if let index=store.framing,p.page.items.indices.contains(index),
                   let back=store.backs.first(where:{$0.id==p.cameraIDs[store.slot]}) {
                    ScreenCrop(back:back,photo:p.photos[store.slot],grade:store.session.compare ? Grade():p.grades[store.slot],
                               item:p.page.items[index],index:index,stage:true)
                } else {
                    VStack(spacing:0) {
                        Artboard(p:p)
                        if !focused,let draft=store.batch,draft.count>1 {SelectionStrip(draft:draft)}
                    }
                }
                if !focused && store.session.inspectorVisible {
                    Divider()
                    Inspector(p:p).frame(width:columns.inspector).background(sideColor)
                }
            }
        }.background {
            if focused {Color(white:scheme == .dark ? 0.07:0.93)}
            else {StudioDesk()}
        }
            .animation(reduceMotion ? nil:.easeOut(duration:0.16),value:store.framing)
            .animation(reduceMotion ? nil:.easeInOut(duration:0.16),value:store.session.layersVisible)
            .animation(reduceMotion ? nil:.easeInOut(duration:0.16),value:store.session.inspectorVisible)
    }
}

struct StudioLine:View {
    var vertical=false
    var body:some View {
        Rectangle().fill(Color.primary.opacity(0.1)).frame(width:vertical ? 1:nil,height:vertical ? nil:1)
    }
}

struct PageActions:View {
    @EnvironmentObject var store:Store
    let p:Project
    var body:some View {
                Button("复制当前页") { store.activeLayer=nil;store.edit { project in
                    project.pages.insert(project.page,at:project.index+1)
                    if !project.alternate.isEmpty { project.alternate.insert(project.alternate[project.index],at:project.index+1) }
                    project.index += 1
                } }
                Button("移除当前页") { store.activeLayer=nil;store.edit { project in
                    project.pages.remove(at:project.index)
                    if !project.alternate.isEmpty {project.alternate.remove(at:project.index)}
                    project.index=min(project.index,project.pages.count-1)
                } }.disabled(p.pages.count<2)
    }
}

struct Inspector:View {
    @EnvironmentObject var store:Store
    let p:Project
    @State private var modelQuery=""
    @State private var split:CGFloat?
    @State private var splitStart:CGFloat?
    @State private var overDivider=false
    @State private var savedOnly=false
    @AppStorage("studio.savedLayouts") private var savedLayouts=""
    @State private var changingCamera=false
    @FocusState private var editingTitle:Bool
    private var n:Int {store.slot}
    private var photo:Photo {p.photos[n]}
    private var selected:Int? {store.activeLayer.flatMap {p.page.items.indices.contains($0) ? $0:nil}}
    private let grid=[GridItem(.flexible(),spacing:12),GridItem(.flexible())]
    private func field<T>(_ path:WritableKeyPath<Project,T>) -> Binding<T> {
        let slot=n
        return Binding(get:{p[keyPath:path]},set:{value in
            guard store.current?.id==p.id,store.current?.index==p.index,store.slot==slot,
                  store.current?.photos.indices.contains(slot)==true else {return}
            store.edit(group:(store.cropping ? "gesture-":"")+"\(path)"){ $0[keyPath:path]=value }
        })
    }
    var body:some View {
        ZStack {
            browser.opacity(selected==nil ? 1:0)
                .allowsHitTesting(selected==nil).accessibilityHidden(selected != nil)
            if let i=selected {
                ScrollView {
                    VStack(alignment:.leading,spacing:15) {
                        HStack {
                            Text(p.page.items[i].role=="text" ? (p.page.items[i].binding ?? "文字"):p.page.items[i].label).font(TypeRamp.section).lineLimit(1)
                            Spacer()
                            Button("收起"){store.activeLayer=nil}.buttonStyle(Quiet())
                        }
                        if p.page.items[i].role=="camera" {cameraTools}
                        attributes(i)
                    }.frame(maxWidth:.infinity,alignment:.leading).padding(16)
                }.id(i)
            }
        }.onChange(of:selected){_ in changingCamera=false;modelQuery=""}
    }
    private var browser:some View {
        GeometryReader {area in
            let count=store.library.presets.count
            let rows=min(2,(count+1)/2)
            let height=CGFloat(rows)*((area.size.width-44)/3+36)+52
            VStack(spacing:0) {
                if count>0 || p.grades[n] != Grade() {
                    let proposed=split.map{$0*area.size.height} ?? min(area.size.height*0.47,count>4 ? 344:height)
                    let current=min(max(142,proposed),max(142,area.size.height-204))
                    LocalLUTGrid(p:p,n:n).frame(height:current)
                    Divider().padding(.horizontal,16).frame(height:9)
                        .overlay(Capsule().fill(Color.secondary.opacity(overDivider || splitStart != nil ? 0.65:0.25)).frame(width:32,height:3))
                        .contentShape(Rectangle())
                        .onHover{overDivider=$0}
                        .onTapGesture(count:2){split=nil}
                        .gesture(DragGesture(minimumDistance:2,coordinateSpace:.global).onChanged {event in
                            if splitStart==nil {splitStart=current}
                            split=((splitStart ?? current)+event.translation.height)/max(1,area.size.height)
                        }.onEnded{_ in splitStart=nil;split=current/max(1,area.size.height)})
                        .help("调整分区高度，双击还原")
                }
                HStack {
                    Text("版式").font(TypeRamp.section)
                    if !savedLayouts.isEmpty {
                        Icon(savedOnly ? "star.fill":"star","只看收藏版式"){savedOnly.toggle()}
                            .foregroundColor(savedOnly ? .accentColor:.secondary)
                    }
                    Spacer()
                    if let title=p.page.titleIndex,p.page.items[title].value?.isEmpty==true {
                        Button("添加题名"){store.selectLayer(title)}.buttonStyle(Quiet())
                    }
                    if p.template != "原幅" {
                        Button("还原原幅"){store.apply(nil)}.buttonStyle(Quiet())
                    }
                }.frame(height:48).padding(.horizontal,16)
                ScrollView {
                    TemplateBrowser(p:p,savedOnly:savedOnly && !savedLayouts.isEmpty).padding(.horizontal,16).padding(.bottom,16)
                }.accessibilityIdentifier("editor.layouts").onChange(of:savedLayouts){if $0.isEmpty {savedOnly=false}}
            }
        }
    }
    @ViewBuilder private var cameraTools:some View {
        if store.backs.isEmpty {
            Text("没有安装可用的原始机背图。").foregroundStyle(.secondary)
        } else {
            let body=store.backs.first { $0.id==p.cameraIDs[n] }
            let slot=selected.flatMap {p.page.items[$0].role=="camera" ? $0:nil}
                ?? p.page.items.firstIndex(where:{$0.role=="camera" && ($0.source ?? 0)==n})
            if let back=body,!changingCamera {
                HStack {
                    Text(back.model).font(TypeRamp.section)
                    Button("更换"){store.framing=nil;changingCamera=true}.buttonStyle(Quiet()).foregroundStyle(.secondary)
                    Spacer()
                    if let i=slot,p.page.items[i].hidden != true {
                        Button {
                            if store.framing==nil {store.viewfinder(i)} else {store.framing=nil}
                        } label:{
                            HStack(spacing:4) {
                                StudioGlyph(store.framing==nil ? "viewfinder":"checkmark",13,weight:.medium)
                                Text(store.framing==nil ? "取景":"完成").font(TypeRamp.control)
                            }.padding(.horizontal,9).frame(height:29)
                                .background(Color.primary.opacity(0.055),in:RoundedRectangle(cornerRadius:8))
                        }.buttonStyle(Quiet()).help(store.framing==nil ? "放大机背，拖动调整屏幕画面":"返回作品  Esc")
                    }
                }
                if let i=slot {
                    let item=p.page.items[i]
                    ScreenCrop(back:back,photo:photo,grade:store.session.compare ? Grade():p.grades[n],item:item,index:i)
                        .id("\(p.id)-\(p.index)-\(i)-\(back.model)")
                } else {
                    let show=store.backs.first(where:{$0.id==store.previewBack}) ?? back
                    BackImage(back:show).frame(maxWidth:.infinity).frame(height:148).padding(10)
                        .background(Color.primary.opacity(0.055),in:RoundedRectangle(cornerRadius:10))
                }
                let variants=store.backs.filter{$0.model==back.model}
                if variants.count>1 {
                    Divider()
                    BodySwatches(variants:variants,chosen:back,slot:n)
                }
            } else {
                HStack {
                    SearchBox(prompt:"机型",text:$modelQuery)
                    if body != nil {Button("取消"){changingCamera=false;modelQuery=""}.buttonStyle(Quiet())}
                }
                LazyVGrid(columns:grid,spacing:12) {
                    ForEach(store.backs.filter { ($0.color.isEmpty || $0.id=="s9-black") && (modelQuery.isEmpty || $0.model.localizedCaseInsensitiveContains(modelQuery)) }) { choice in backButton(choice) }
                }
            }
            if slot==nil {
                Button("添加机背到当前页") {
                    store.edit { $0.page.add("camera",$0.page.w*0.2,$0.page.h*0.2,$0.page.w*0.6,$0.page.w*0.44,source:n) }
                    store.activeLayer=p.page.items.count
                }.disabled(body==nil)
            }
        }
        Divider()
        DisclosureGroup("拍摄信息") {
            VStack(alignment:.leading,spacing:10) {
                TextField("镜头型号",text:field(\.photos[n].lens))
                TextField("焦距、光圈、快门与 ISO",text:field(\.photos[n].exposure))
                TextField("YYYY.MM.DD  HH:mm",text:field(\.photos[n].date))
            }.padding(.top,8)
        }.font(TypeRamp.control)
    }
    private func selectBack(_ back:CameraBack?) {
        store.previewBack=nil
        modelQuery="";changingCamera=false
        store.edit { $0.cameraIDs[n]=back?.id }
    }
    private func backButton(_ back:CameraBack) -> some View {
        let chosen=p.cameraIDs[n]==back.id
        return Button { selectBack(back) } label: {
            VStack(spacing:5) {
                BackImage(back:back).frame(height:54)
                Text(back.model).font(TypeRamp.caption)
            }.frame(maxWidth:.infinity).padding(.vertical,8)
                .overlay(RoundedRectangle(cornerRadius:9).strokeBorder(chosen ? Color.accentColor:.clear,lineWidth:1.7))
                .contentShape(Rectangle())
        }.buttonStyle(Quiet()).help(back.title).accessibilityAddTraits(chosen ? .isSelected:[])
        .onHover { over in
            if over && !chosen {store.previewBack=back.id}
            else if store.previewBack==back.id {store.previewBack=nil}
        }.onDisappear {if store.previewBack==back.id {store.previewBack=nil}}
    }
    private func adjustment(_ title:String,_ value:Binding<Double>,_ bounds:ClosedRange<Double>) -> some View {
        let reset:Double
        switch title {
        case "水平位置","垂直位置","旋转":reset=0
        case "字号":reset=16
        default:reset=1
        }
        return Adjustment(title:title,value:value,range:bounds,reset:reset)
            .id("\(p.id)-\(p.index)-\(n)-\(selected ?? -1)-\(title)")
    }
    @ViewBuilder private func attributes(_ i:Int) -> some View {
        let item=p.page.items[i]
        if item.role=="image" || item.role=="camera" {
            if p.photos.count>1 {
                ScrollView(.horizontal,showsIndicators:false) {
                    LazyHStack(spacing:6) {
                        ForEach(p.photos.indices,id:\.self){source in
                            Button {if valid(i) {store.edit{$0.page.items[i].source=source}}} label:{
                                Thumbnail(photo:p.photos[source],limit:160).frame(width:54,height:54).clipped().padding(3)
                                    .overlay(RoundedRectangle(cornerRadius:5).strokeBorder((item.source ?? 0)==source ? Color.accentColor:.clear,lineWidth:2))
                            }.buttonStyle(Quiet()).help(p.photos[source].name)
                        }
                    }.frame(height:62)
                }
            }
            adjustment("裁切倍率",element(i,\.crop,1),1...4)
            adjustment("水平位置",element(i,\.panX,0),-1...1)
            adjustment("垂直位置",element(i,\.panY,0),-1...1)
        }
        if item.role=="text" || item.role=="heading" {
            TextField(item.binding ?? "文字",text:Binding(get:{item.value ?? ""},set:{ value in guard valid(i) else {return};store.edit(group:"text"){ $0.page.items[i].binding=nil;$0.page.items[i].value=value }}),axis:.vertical).lineLimit(1...6)
                .focused($editingTitle)
                .onAppear {if i==p.page.titleIndex && item.value?.isEmpty==true {editingTitle=true}}
            FaceChoices(selected:item.font) {face in
                guard valid(i) else {return}
                store.edit{$0.page.items[i].font=face.rawValue}
            }
            adjustment("字号",element(i,\.size,16),6...max(180,p.page.w/4))
        }
        DisclosureGroup("变换与透明度") {
            VStack(spacing:15) {
                HStack(spacing:10) {
                    sizeField("宽",dimension(i,\.w))
                    sizeField("高",dimension(i,\.h))
                }
                adjustment("旋转",element(i,\.turn,0),-180...180)
                adjustment("不透明度",element(i,\.opacity,1),0...1)
            }.padding(.top,10)
        }.font(TypeRamp.control)
        if !store.session.layersVisible {
            HStack {
                Icon("arrow.up","上移一层"){store.shiftLayer(1)}.disabled(!store.canShift(1))
                Icon("arrow.down","下移一层"){store.shiftLayer(-1)}.disabled(!store.canShift(-1))
                Spacer()
                Icon("trash","移除图层"){store.removeLayer()}
            }
        }
    }
    private func sizeField(_ label:String,_ value:Binding<Double>)->some View {
        HStack(spacing:6) {
            Text(label).font(TypeRamp.control).foregroundStyle(.secondary)
            TextField(label,value:value,format:.number.precision(.fractionLength(0)))
                .textFieldStyle(.plain).font(TypeRamp.reading).multilineTextAlignment(.trailing)
            Text("px").font(TypeRamp.detail).foregroundStyle(.secondary)
        }.padding(.horizontal,10).frame(height:32).background(Color.primary.opacity(0.055),in:RoundedRectangle(cornerRadius:8))
    }
    private func dimension(_ i:Int,_ key:WritableKeyPath<Element,Double>)->Binding<Double> {
        Binding(get:{p.page.items[i][keyPath:key]},set:{ value in
            guard valid(i),value.isFinite, (1...100000).contains(value) else { return }
            store.edit { $0.page.items[i][keyPath:key] = value }
        })
    }
    private func valid(_ i:Int)->Bool {
        guard let current=store.current,current.id==p.id,current.index==p.index,current.template==p.template,
              current.portrait==p.portrait,current.page.items.indices.contains(i),store.activeLayer==i else {return false}
        return current.page.items[i].role==p.page.items[i].role
    }
    private func element(_ i:Int,_ path:WritableKeyPath<Element,Double?>,_ fallback:Double)->Binding<Double>{
        Binding(get:{p.page.items[i][keyPath:path] ?? fallback},set:{ v in guard valid(i) else {return};store.edit(group:(store.cropping ? "gesture-":"")+"\(i)\(path)"){ $0.page.items[i][keyPath:path]=v }})
    }
}
