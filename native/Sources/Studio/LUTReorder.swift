import SwiftUI

// 手势放在整个网格上。跨过卡片只移动预览，松手一次才提交，离开网格或数据源改变即取消。
struct LUTReorder<ID:Hashable,Content:View>:View {
    let ids:[ID]
    let layout:CommunityGrid
    let enabled:Bool
    let move:(ID,ID)->Void
    @ViewBuilder let content:(ID)->Content
    @GestureState private var drag:DragGesture.Value?
    @State private var order:[ID]?
    @State private var scroll=LUTGridScroll()
    private var strideY:CGFloat {layout.height+48+22}
    private var strideX:CGFloat {layout.width+layout.gap}
    private var width:CGFloat {strideX*CGFloat(layout.columns)-layout.gap}
    private func index(_ point:CGPoint)->Int? {
        guard point.x>=0,point.x<width,point.y>=0 else {return nil}
        let x=Int((point.x+layout.gap/2)/strideX),y=Int((point.y+11)/strideY)
        let i=y*layout.columns+x
        return ids.indices.contains(i) ? i:nil
    }
    private var gesture:some Gesture {
        DragGesture(minimumDistance:6,coordinateSpace:.local)
            .updating($drag){value,state,_ in state=value}
            .onChanged {value in
                if order==nil {order=ids}
                scroll.follow(value.location)
            }
            .onEnded {value in
                defer {scroll.stop();order=nil}
                guard enabled,ids==order,let a=index(value.startLocation),let b=index(value.location),a != b,
                      scroll.inside(value.location) else {return}
                move(ids[a],ids[b])
            }
    }
    var body:some View {
        let from=drag.flatMap{index($0.startLocation)}
        let to=drag.flatMap{index($0.location)}
        let shift=drag?.translation ?? .zero
        LazyVGrid(columns:Array(repeating:GridItem(.fixed(layout.width),spacing:layout.gap),count:layout.columns),spacing:22) {
            ForEach(ids,id:\.self) {id in
                let moving=from.map{ids[$0]==id} ?? false
                let landing=to.map{ids[$0]==id} ?? false
                content(id)
                    .overlay(alignment:.top) {
                        if landing && !moving && from != nil {
                            RoundedRectangle(cornerRadius:7).strokeBorder(Color.accentColor,lineWidth:2)
                                .frame(height:layout.height).allowsHitTesting(false)
                        }
                    }
                    .opacity(moving ? 0.72:1)
                    .offset(moving ? shift:.zero).zIndex(moving ? 1:0)
            }
        }.frame(width:width)
            .environment(\.lutDrag,scroll)
            .background(GridAnchor(scroll:scroll))
            .simultaneousGesture(gesture,including:enabled ? .all:.subviews)
            .onChange(of:drag != nil) {active in if !active {scroll.stop();order=nil}}
            .onDisappear {scroll.stop()}
    }
}

private struct LUTDragKey:EnvironmentKey {
    static let defaultValue:LUTGridScroll?=nil
}
extension EnvironmentValues {
    var lutDrag:LUTGridScroll? {
        get {self[LUTDragKey.self]}
        set {self[LUTDragKey.self]=newValue}
    }
}
final class LUTGridScroll {
    // 按钮与拖动共享 mouseUp，等当前事件分发完成后再允许下一次普通点击。
    private(set) var moving=false
    weak var anchor:NSView?
    private var event:Timer?
    private var screenPoint=NSPoint.zero
    func inside(_ point:CGPoint)->Bool {
        guard let view=anchor,let clip=view.enclosingScrollView?.contentView else {return true}
        return clip.visibleRect.contains(clip.convert(point,from:view))
    }
    func follow(_ point:CGPoint) {
        moving=true
        guard let view=anchor else {return}
        screenPoint=view.convert(point,to:nil)
        if event==nil {
            let timer=Timer(timeInterval:1/45,repeats:true){[weak self] _ in self?.tick()}
            event=timer;RunLoop.main.add(timer,forMode:.common)
        }
    }
    private func tick() {
        guard let view=anchor,let scroll=view.enclosingScrollView else {stop();return}
        let clip=scroll.contentView
        let y=clip.convert(screenPoint,from:nil).y-clip.bounds.minY
        guard y>=0,y<clip.bounds.height else {return}
        let speed=max(0,32-(clip.bounds.height-y))-max(0,32-y)
        if speed != 0 {
            var bounds=clip.bounds
            bounds.origin.y+=speed*0.36
            clip.scroll(to:clip.constrainBoundsRect(bounds).origin)
            scroll.reflectScrolledClipView(clip)
        }
    }
    func stop(){
        event?.invalidate();event=nil
        DispatchQueue.main.async { [weak self] in self?.moving=false }
    }
    deinit {stop()}
}
private struct GridAnchor:NSViewRepresentable {
    let scroll:LUTGridScroll
    final class Anchor:NSView {
        override var isFlipped:Bool {true}
        override func hitTest(_ point:NSPoint)->NSView? {nil}
    }
    func makeNSView(context:Context)->Anchor {let view=Anchor();scroll.anchor=view;return view}
    func updateNSView(_ view:Anchor,context:Context){scroll.anchor=view}
}
