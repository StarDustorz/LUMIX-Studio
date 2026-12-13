import SwiftUI

struct CanvasSelection:View {
    @EnvironmentObject private var store:Store
    let p:Project
    let scale:Double
    @Binding var transforming:Bool
    @State private var base:Element?
    @State private var guides=AlignmentGuides()
    @State private var hover:Int?
    private var page:Sheet {p.page}
    private var selected:Int? {
        guard let index=store.activeLayer,page.items.indices.contains(index),page.items[index].hidden != true else {return nil}
        return index
    }
    var body:some View {
        ZStack(alignment:.topLeading) {
            Color.clear.contentShape(Rectangle()).onTapGesture{store.activeLayer=nil}
            ForEach(page.items.indices,id:\.self) { i in
                let item=page.items[i]
                if item.hidden != true && !(page.titleIndex==i && item.value?.isEmpty==true && selected != i) {
                    Rectangle().fill(Color.clear)
                        .overlay {if item.role != "image" && hover==i && selected != i && !transforming {Rectangle().stroke(Color.accentColor.opacity(0.6),lineWidth:1)}}
                        .frame(width:item.w*scale,height:item.h*scale)
                        .contentShape(Rectangle()).rotationEffect(.degrees(item.turn ?? 0))
                        .onHover{over in if over {hover=i} else if hover==i {hover=nil}}
                        .onTapGesture{
                            store.selectLayer(i)
                            if item.role=="camera",let event=NSApp.currentEvent,event.type == .leftMouseUp,event.clickCount==2 {
                                store.viewfinder(i)
                            }
                        }
                        .gesture(move(item,i))
                        .contextMenu {
                            Button("复制图层"){store.activeLayer=i;store.duplicateLayer()}
                            Button("隐藏图层"){store.activeLayer=nil;store.edit{$0.page.items[i].hidden=true}}
                            Button("移除图层"){store.activeLayer=i;store.removeLayer()}
                        }.accessibilityLabel(item.label)
                        .position(x:item.frame.midX*scale,y:item.frame.midY*scale)
                }
            }
            if let i=selected {outline(page.items[i],i)}
            if let x=guides.x {
                Rectangle().fill(Color.accentColor).frame(width:1,height:page.h*scale)
                    .position(x:x*scale,y:page.h*scale/2).allowsHitTesting(false)
            }
            if let y=guides.y {
                Rectangle().fill(Color.accentColor).frame(width:page.w*scale,height:1)
                    .position(x:page.w*scale/2,y:y*scale).allowsHitTesting(false)
            }
        }.onDisappear {end()}
    }
    private func begin(_ item:Element,_ i:Int) {
        guard base==nil else {return}
        store.selectLayer(i,inspect:false);store.endGesture()
        transforming=true;base=item
    }
    private func end() {
        guard base != nil else {return}
        base=nil;guides=AlignmentGuides();store.endGesture();transforming=false
    }
    private func move(_ item:Element,_ i:Int)->some Gesture {
        DragGesture(minimumDistance:3,coordinateSpace:.global).onChanged { v in
            guard item.role != "image" || selected==i else {return}
            begin(item,i)
            guard let start=base else {return}
            let point=guides.position(start,on:page,translation:v.translation,scale:scale,bypass:NSEvent.modifierFlags.contains(.option))
            store.edit(group:"gesture-move-\(i)") { project in
                guard project.page.items.indices.contains(i) else{return}
                project.pages[project.index].items[i].x=point.x
                project.pages[project.index].items[i].y=point.y
            }
        }.onEnded {_ in end()}
    }
    private func outline(_ item:Element,_ index:Int)->some View {
        let w=item.w*scale,h=item.h*scale
        return ZStack(alignment:.topLeading) {
            Rectangle().stroke(Color.accentColor,lineWidth:1.4).allowsHitTesting(false)
            ForEach(0..<4,id:\.self) {i in
                let corner=CGPoint(x:i%2==0 ? -1:1,y:i<2 ? -1:1)
                RoundedRectangle(cornerRadius:2).fill(Color.white)
                    .overlay(RoundedRectangle(cornerRadius:2).stroke(Color.accentColor,lineWidth:1.4))
                    .frame(width:7,height:7).frame(width:17,height:17).contentShape(Rectangle())
                    .gesture(resize(item,index,corner))
                    .help("拖动缩放。⇧ 切换比例锁定，⌥ 从中心缩放。")
                    .position(x:corner.x<0 ? 0:w,y:corner.y<0 ? 0:h)
            }
        }.frame(width:w,height:h).rotationEffect(.degrees(item.turn ?? 0))
            .position(x:item.frame.midX*scale,y:item.frame.midY*scale)
    }
    private func resize(_ item:Element,_ i:Int,_ corner:CGPoint)->some Gesture {
        DragGesture(minimumDistance:1,coordinateSpace:.global).onChanged {value in
            begin(item,i)
            guard let initial=base else {return}
            let modifiers=NSEvent.modifierFlags
            let lock=["camera","image","device"].contains(initial.role)
            let changed=LayerGeometry.resize(initial,corner:corner,delta:value.translation,scale:scale,
                                             centered:modifiers.contains(.option),proportional:lock != modifiers.contains(.shift))
            store.edit(group:"gesture-size-\(i)") { project in
                guard project.page.items.indices.contains(i) else {return}
                project.pages[project.index].items[i]=changed
            }
        }.onEnded {_ in end()}
    }
}
