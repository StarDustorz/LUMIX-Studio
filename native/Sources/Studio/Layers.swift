import SwiftUI

extension Store {
    func selectLayer(_ index:Int, inspect:Bool=true) {
        guard let p=current,p.page.items.indices.contains(index) else {return}
        NSApp.keyWindow?.makeFirstResponder(nil)
        activeLayer=index
        if inspect {
            clearPreview();session.compare=false
            session.inspectorVisible=true
        }
    }
    func canShift(_ delta:Int)->Bool {
        guard editing,let i=activeLayer,let p=current else {return false}
        return p.page.items.indices.contains(i) && p.page.items.indices.contains(i+delta)
    }
    func shiftLayer(_ delta:Int) {
        guard canShift(delta),let i=activeLayer else {return}
        edit {$0.page.items.swapAt(i,i+delta)}
        activeLayer=i+delta
    }
    func duplicateLayer() {
        guard let i=activeLayer,canShift(0) else {return}
        edit {work in
            var copy=work.page.items[i]
            copy.x+=work.page.w*0.025;copy.y+=work.page.h*0.025
            work.page.items.insert(copy,at:i+1)
        }
        activeLayer=i+1
    }
    func removeLayer() {
        guard let i=activeLayer,canShift(0) else {return}
        activeLayer=nil
        edit {$0.page.items.remove(at:i)}
    }
    func addLayer(_ role:String) {
        guard let work=current else {return}
        let n=slot
        edit {project in
            let w=project.page.w
            var item=Element(role:role,x:w*0.12,y:project.page.h*0.2,w:w*0.7,h:w*(role=="image" ? 0.42:0.09),source:n)
            if role=="text" {item.value="新文字";item.size=w*0.044}
            if role=="camera" {item.h=w*0.48}
            project.page.items.append(item)
        }
        selectLayer(work.page.items.count)
    }
}

struct AddLayerMenu:View {
    @EnvironmentObject var store:Store
    var body:some View {
        Menu {
            Button("文字"){store.addLayer("text")}
            Button("相片"){store.addLayer("image")}
            Button("机背"){store.addLayer("camera")}
            Button("色卡"){store.addLayer("palette")}
        } label:{Image(systemName:"plus").font(.system(size:14,weight:.medium)).frame(width:22,height:25)}
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("添加图层")
    }
}

struct LayerBrowser:View {
    @EnvironmentObject var store:Store
    let p:Project
    var body:some View {
        VStack(spacing:0) {
            HStack {
                Text("图层").font(TypeRamp.section)
                Text("\(p.page.items.count)").font(TypeRamp.reading).foregroundStyle(.secondary)
                Spacer()
                AddLayerMenu()
            }.padding(.horizontal,16).frame(height:48)
            ScrollViewReader {proxy in
                ScrollView {
                    LazyVStack(spacing:3) {
                        ForEach(Array(p.page.items.indices.reversed()),id:\.self) {index in
                            LayerRow(p:p,index:index).id(index)
                        }
                    }.padding(.horizontal,9)
                }.onChange(of:store.activeLayer) {index in if let i=index {proxy.scrollTo(i)}}
            }
            if store.activeLayer != nil {
            HStack(spacing:5) {
                Icon("arrow.up","上移一层"){store.shiftLayer(1)}.disabled(!store.canShift(1))
                Icon("arrow.down","下移一层"){store.shiftLayer(-1)}.disabled(!store.canShift(-1))
                Spacer()
                Icon("plus.square.on.square","复制图层  ⌘D"){store.duplicateLayer()}.disabled(!store.canShift(0))
                Icon("trash","移除图层"){store.removeLayer()}.disabled(!store.canShift(0))
            }.padding(.horizontal,12).frame(height:43)
            }
            StudioLine().padding(.horizontal,14)
            HStack {
                Text(p.template).font(TypeRamp.section).lineLimit(1)
                Spacer()
                Menu {PageActions(p:p)} label:{Image(systemName:"ellipsis").frame(width:24,height:24)}
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("页面操作")
            }.padding(.horizontal,16).padding(.top,12)
            if !p.alternate.isEmpty {
                PageOrientation(p:p).frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,16).padding(.vertical,6)
            }
            if p.pages.count>1 {
                ScrollViewReader {proxy in
                    ScrollView(.horizontal,showsIndicators:false) {
                        LazyHStack(spacing:8) {
                            ForEach(p.pages.indices,id:\.self) {i in
                                Button {store.stepPage(i-p.index)} label:{
                                    RenderPreview(project:page(i),limit:130,miniature:true)
                                        .frame(width:49,height:58).padding(3)
                                        .background(Color.primary.opacity(0.06),in:RoundedRectangle(cornerRadius:6))
                                        .overlay(RoundedRectangle(cornerRadius:6).strokeBorder(i==p.index ? Color.accentColor:.clear,lineWidth:2))
                                }.buttonStyle(Quiet()).id(i).help("第 \(i+1) 页")
                            }
                        }.padding(.horizontal,14)
                    }.frame(height:79).onChange(of:p.index){proxy.scrollTo($0)}
                    .onAppear{proxy.scrollTo(p.index)}
                }
            }
            HStack {
                Text("\(Int(p.page.w)) × \(Int(p.page.h)) px").font(TypeRamp.reading).foregroundStyle(.secondary)
                Spacer()
                Icon("arrow.triangle.2.circlepath","替换相片"){store.importPictures(replace:store.slot)}
                Icon("plus","追加相片"){store.importPictures(append:true)}
            }.padding(.horizontal,15).padding(.bottom,13)
        }
    }
    private func page(_ index:Int)->Project {var copy=p;copy.index=index;return copy}
}

private struct LayerRow:View {
    @EnvironmentObject var store:Store
    let p:Project
    let index:Int
    private var item:Element {p.page.items[index]}
    private var hidden:Bool {item.hidden==true}
    private var selected:Bool {index==store.activeLayer}
    @State private var hover=false
    var body:some View {
        HStack(spacing:4) {
            Button {store.selectLayer(index)} label:{
                HStack(spacing:9) {
                    preview.frame(width:34,height:31).clipShape(RoundedRectangle(cornerRadius:4))
                    Text(item.label).lineLimit(1).font(.system(size:13,weight:selected ? .semibold:.regular))
                    Spacer(minLength:1)
                }.frame(height:45).contentShape(Rectangle())
            }.buttonStyle(.plain).opacity(hidden ? 0.44:1).accessibilityAddTraits(selected ? .isSelected:[])
            Button {store.edit{$0.page.items[index].hidden = !hidden}} label:{
                StudioGlyph(hidden ? "eye.slash":"eye",13).frame(width:25,height:27)
            }.buttonStyle(Quiet()).opacity(hover || selected || hidden ? 0.8:0.37).help(hidden ? "显示图层":"隐藏图层")
        }.padding(.horizontal,8)
            .background(Color.primary.opacity(selected ? 0.082:hover ? 0.043:0),in:RoundedRectangle(cornerRadius:8))
            .onHover{hover=$0}
            .contextMenu {
                Button("复制图层"){store.activeLayer=index;store.duplicateLayer()}
                Button(hidden ? "显示图层":"隐藏图层"){store.edit{$0.page.items[index].hidden = !hidden}}
                Divider()
                Button("移除图层"){store.activeLayer=index;store.removeLayer()}
            }
    }
    @ViewBuilder private var preview:some View {
        let n=item.source ?? 0
        if item.role=="image" {
            Thumbnail(photo:p.photos[n],grade:p.grades[n],limit:100)
        } else if item.role=="camera",let back=store.backs.first(where:{$0.id==p.cameraIDs[n]}) {
            BackImage(back:back).id(back.id)
        } else {
            let fields=["参数":"camera.aperture","机型":"text.alignleft","时间":"clock","年月":"calendar","镜头":"camera.aperture"]
            let symbol=["camera":"camera","palette":"paintpalette","box":"square.fill"][item.role] ?? fields[item.binding ?? ""] ?? "text.alignleft"
            StudioGlyph(symbol,15).foregroundStyle(.secondary)
                .frame(maxWidth:.infinity,maxHeight:.infinity).background(Color.primary.opacity(0.055))
        }
    }
}
