import SwiftUI

extension Store {
    // 未识别机型时，仅用首页当前相机完成试排。应用、保存与导出始终读取真实作品。
    func templateProof(_ layout:Layout?,for project:Project)->Project {
        var preview=project
        preview.apply(layout)
        preview.setDevice(modelSession.kit,renderBacks:backs.isEmpty)
        preview.index=min(slot,preview.pages.count-1)
        return cameraProof(for:preview)
    }
    func cameraProof(for project:Project)->Project {
        var preview=project
        let body=modelSession.kit.body == .s5 ? "s5":"s9-silver"
        if project.page.items.contains(where:{$0.role=="camera"}),backs.contains(where:{$0.id==body}) {
            for i in preview.page.items.indices where preview.cameraMissing(at:i) {
                preview.cameraIDs[preview.page.items[i].source ?? 0]=body
            }
        }
        return preview
    }
}

struct TemplateBrowser:View {
    @EnvironmentObject private var store:Store
    let p:Project
    var savedOnly=false
    @AppStorage("studio.savedLayouts") private var savedLayouts=""
    @State private var hovered:String?
    private var saved:Set<String> {Set(savedLayouts.split(separator:"|").map(String.init))}
    private func toggle(_ name:String) {
        var set=saved
        if !set.insert(name).inserted {set.remove(name)}
        savedLayouts=set.sorted().joined(separator:"|")
    }
    var body:some View {
        let all=Layout.editions+Layout.prints+Layout.catalog
        LazyVGrid(columns:[GridItem(.flexible(),spacing:12),GridItem(.flexible())],spacing:14) {
            ForEach(savedOnly ? all.filter{saved.contains($0.name)}:all) {layout in
                let active=p.template==layout.name
                Button {
                    if !active {store.apply(layout)}
                } label:{
                    VStack(spacing:6) {
                        Color.primary.opacity(0.045).aspectRatio(1.25,contentMode:.fit)
                            .overlay {
                                RenderPreview(project:store.templateProof(layout,for:p),limit:380,miniature:true).padding(5)
                            }
                            .clipShape(RoundedRectangle(cornerRadius:5))
                            .overlay(RoundedRectangle(cornerRadius:6).strokeBorder(active ? Color.accentColor:.clear,lineWidth:1.6))
                        Text(layout.name).font(TypeRamp.detail).lineLimit(1).foregroundColor(active ? .accentColor:.primary)
                    }.contentShape(Rectangle())
                }.buttonStyle(Quiet()).accessibilityIdentifier("editor.template."+layout.name)
                    .accessibilityAddTraits(active ? .isSelected:[])
                    .modifier(HoverPreview(name:layout.name,enabled:!active))
                    .overlay(alignment:.bottomTrailing) {
                        let marked=saved.contains(layout.name)
                        if marked || hovered==layout.name {
                            Button {toggle(layout.name)} label:{
                                Image(systemName:marked ? "star.fill":"star").font(.system(size:11))
                                    .foregroundColor(marked ? .orange:.secondary).frame(width:22,height:20)
                                    .contentShape(Rectangle())
                            }.buttonStyle(.plain).help(marked ? "取消收藏":"收藏版式")
                        }
                    }.onHover{if $0 {hovered=layout.name} else if hovered==layout.name {hovered=nil}}
                    .contextMenu {Button(saved.contains(layout.name) ? "取消收藏":"收藏版式"){toggle(layout.name)}}
            }
        }
    }
}
struct PageOrientation:View {
    @EnvironmentObject private var store:Store
    let p:Project
    var body:some View {
        if !p.alternate.isEmpty {
            Picker("版面",selection:Binding(get:{p.portrait},set:{portrait in
                guard portrait != p.portrait else {return}
                store.activeLayer=nil
                store.fitCanvas()
                store.edit{$0.flip()}
            })) {
                Text("横版").tag(false)
                Text("竖版").tag(true)
            }.pickerStyle(.segmented).labelsHidden().frame(width:94)
        }
    }
}
