import SwiftUI

// 把指针位移还原到图层自身坐标系。默认固定对角，Option 固定中心。
enum LayerGeometry {
    static func resize(_ initial:Element,corner:CGPoint,delta:CGSize,scale:Double,centered:Bool,proportional:Bool)->Element {
        let radians=(initial.turn ?? 0)*Double.pi/180
        let c=cos(radians),s=sin(radians)
        let weight=(centered ? 2.0:1.0)/max(0.000001,scale)
        let dw=(delta.width*c+delta.height*s)*corner.x*weight
        let dh=(delta.height*c-delta.width*s)*corner.y*weight
        var result=initial
        if proportional && initial.w>0 && initial.h>0 {
            let change=(dw*initial.w+dh*initial.h)/(initial.w*initial.w+initial.h*initial.h)
            let factor=max(1/min(initial.w,initial.h),min(1+change,100000/max(initial.w,initial.h)))
            result.w=initial.w*factor;result.h=initial.h*factor
        } else {
            result.w=min(100000,max(1,initial.w+dw));result.h=min(100000,max(1,initial.h+dh))
        }
        let x=centered ? 0:corner.x*(result.w-initial.w)*0.5
        let y=centered ? 0:corner.y*(result.h-initial.h)*0.5
        result.x=initial.frame.midX+x*c-y*s-result.w*0.5
        result.y=initial.frame.midY+x*s+y*c-result.h*0.5
        return result
    }
}

struct Viewport {
    let size:CGSize
    let sheet:Sheet
    var fit:Double {max(0.0001,min((size.width-76)/sheet.w,(size.height-64)/sheet.h))}
    func clamp(_ pan:CGSize,at zoom:Double)->CGSize {
        guard zoom>1 else {return .zero}
        let w=max(0,(sheet.w*fit*zoom-size.width)/2+38)
        let h=max(0,(sheet.h*fit*zoom-size.height)/2+32)
        return CGSize(width:min(w,max(-w,pan.width)),height:min(h,max(-h,pan.height)))
    }
    func pan(_ old:CGSize,from before:Double,to after:Double,anchor:CGPoint)->CGSize {
        let k=after/before
        return clamp(CGSize(width:old.width*k+(anchor.x-size.width/2)*(1-k),
                            height:old.height*k+(anchor.y-size.height/2)*(1-k)),at:after)
    }
}

struct Artboard:View {
    @EnvironmentObject var store:Store
    @Environment(\.colorScheme) var scheme
    let p:Project
    @State private var origin:CGSize?
    @State private var transforming=false
    private var zoom:Double {store.session.zoom}
    private var focused:Bool {store.session.focusMode}
    private var preview:Project {
        var work=store.cameraProof(for:p)
        if let name=store.hoverLayout {
            work=store.templateProof(store.layouts.first(where:{$0.name==name}),for:p)
        }
        if let id=store.previewBack {work.cameraIDs[store.slot]=id}
        return work
    }
    private var backdrop:Color {Color.clear}
    var body:some View {
        VStack(spacing:0) {
            GeometryReader {geo in
                let work=preview
                let viewport=Viewport(size:geo.size,sheet:work.page)
                let z=store.hoverLayout==nil ? zoom:1
                let scale=viewport.fit*z
                let position=viewport.clamp(store.session.pan,at:z)
                ZStack {
                    backdrop.contentShape(Rectangle()).onTapGesture {store.activeLayer=nil;NSApp.keyWindow?.makeFirstResponder(nil)}
                    RenderPreview(project:work,limit:min(3600,max(1800,Int(z*1200))),original:false,
                                  live:transforming || store.cropping || store.previewBack != nil || store.hoverLayout != nil)
                        .frame(width:work.page.w*scale,height:work.page.h*scale)
                        .background(Color.white)
                        .shadow(color:.black.opacity(scheme == .dark ? 0.21:0.08),radius:4,y:1)
                        .overlay(Rectangle().strokeBorder(Color.black.opacity(0.075),lineWidth:0.6).allowsHitTesting(false))
                        .overlay {
                            if store.session.held || store.session.compare {
                                Comparison(project:work,limit:min(3600,max(1800,Int(z*1200))))
                            } else if !focused && store.hoverLayout==nil {
                                CanvasSelection(p:p,scale:scale,transforming:$transforming)
                            }
                        }
                        .offset(x:position.width,y:position.height)
                    if store.spaceHeld || focused {
                        Color.clear.frame(width:geo.size.width,height:geo.size.height).contentShape(Rectangle())
                            .gesture(DragGesture(minimumDistance:1,coordinateSpace:.global)
                                .onChanged {drag in
                                    if origin==nil {origin=position}
                                    let base=origin ?? .zero
                                    let wanted=CGSize(width:base.width+drag.translation.width,height:base.height+drag.translation.height)
                                    store.session.pan=viewport.clamp(wanted,at:z)
                                }.onEnded {_ in origin=nil})
                            .onDisappear {origin=nil}
                            .background(CursorArea(origin==nil ? .openHand:.closedHand))
                    }
                }.frame(width:geo.size.width,height:geo.size.height).clipped().contentShape(Rectangle())
                    .background(CanvasEvents {point,delta,magnification in
                        if let amount=magnification {
                            let next=min(4,max(1,zoom*(1+amount)))
                            store.session.pan=viewport.pan(position,from:zoom,to:next,anchor:point)
                            store.session.zoom=next
                        } else {
                            store.session.pan=viewport.clamp(CGSize(width:position.width+delta.width,height:position.height+delta.height),at:zoom)
                        }
                    })
                    .onChange(of:zoom) {_ in store.session.pan=viewport.clamp(store.session.pan,at:zoom)}
                    .onChange(of:geo.size){size in store.session.pan=Viewport(size:size,sheet:p.page).clamp(store.session.pan,at:zoom)}
                    .overlay(alignment:.topTrailing) {
                        if focused {
                            Icon("arrow.down.right.and.arrow.up.left","退出专注  Esc"){store.toggleFocus()}
                                .padding(4).background(.regularMaterial,in:Circle()).padding(16)
                        }
                    }
            }
            if !focused && (p.pages.count>1 || p.missingCamera != nil || (!store.session.layersVisible && !p.alternate.isEmpty)) {zoomBar}
        }.background(backdrop)
            .onChange(of:p.index){_ in store.session.pan = .zero}
    }
    private var zoomBar:some View {
        HStack(spacing:4) {
            if let index=p.missingCamera {
                Button("选择机型"){store.selectLayer(index)}.buttonStyle(Quiet())
                    .font(TypeRamp.control).disabled(store.backs.isEmpty)
                    .accessibilityIdentifier("editor.chooseCamera")
                Spacer(minLength:8)
            }
            if p.pages.count>1 {
                Icon("chevron.left","上一页"){store.stepPage(-1)}.disabled(p.index==0)
                Text("\(p.index+1) / \(p.pages.count)").monospacedDigit()
                Icon("chevron.right","下一页"){store.stepPage(1)}.disabled(p.index+1==p.pages.count)
            }
            if !store.session.layersVisible {PageOrientation(p:p)}
            Spacer()
        }.font(.callout).foregroundStyle(.secondary).frame(height:34).padding(.horizontal,16).padding(.bottom,5)
    }
}

// 事件只在指针位于画布内时消费，检查器和其他窗口保留原有滚动。
private struct CanvasEvents:NSViewRepresentable {
    let action:(CGPoint,CGSize,Double?)->Void
    final class EventView:NSView {
        var action:((CGPoint,CGSize,Double?)->Void)?
        var monitor:Any?
        override var isFlipped:Bool {true}
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor=monitor {NSEvent.removeMonitor(monitor);self.monitor=nil}
            guard window != nil else {return}
            monitor=NSEvent.addLocalMonitorForEvents(matching:[.scrollWheel,.magnify]) { [weak self] event in
                guard let self=self,let window=self.window,window === event.window,window.isKeyWindow,window.attachedSheet==nil else {return event}
                let pt=self.convert(event.locationInWindow,from:nil)
                guard self.bounds.contains(pt) else {return event}
                if event.type == .magnify {self.action?(pt,.zero,event.magnification)}
                else {
                    let factor=event.hasPreciseScrollingDeltas ? 1.0:14.0
                    let d=CGSize(width:event.scrollingDeltaX*factor,height:event.scrollingDeltaY*factor)
                    self.action?(pt,d,event.modifierFlags.contains(.command) ? d.height*0.006:nil)
                }
                return nil
            }
        }
        deinit {if let monitor=monitor {NSEvent.removeMonitor(monitor)}}
    }
    func makeNSView(context:Context)->EventView {EventView()}
    func updateNSView(_ view:EventView,context:Context) {view.action=action}
}
