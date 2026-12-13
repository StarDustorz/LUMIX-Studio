import SwiftUI
import SceneKit

// 只在陈列期间创建独立的三维视口。旋转只作用于该视口，松开后按需渲染。
struct EquipmentGallery:View {
    @ObservedObject var session:ModelSession
    let unit:S9Unit
    let kit:CameraKit
    var body:some View {
        GeometryReader {geo in
            let options=session.options(unit)
            let gap:CGFloat=16
            let width=min(476,(geo.size.width-gap)/2)
            let height=min(width*0.91,unit == .body ? geo.size.height-12:(geo.size.height-34)/2)
            let pair=[GridItem(.fixed(width),spacing:gap),GridItem(.fixed(width))]
            LazyVGrid(columns:pair,spacing:gap) {
                ForEach(options.indices,id:\.self) {i in
                    EquipmentItem(session:session,unit:unit,choice:options[i],active:kit==options[i],focused:session.catalogCursor==i)
                        .frame(width:width,height:height)
                }
            }.frame(width:geo.size.width,height:geo.size.height)
        }
    }
}

private struct EquipmentItem:View {
    let session:ModelSession
    let unit:S9Unit
    let choice:CameraKit
    let active:Bool
    let focused:Bool
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var hover=false
    @State private var rotation:S9Pose?
    private var name:String {unit == .body ? choice.body.rawValue:choice.lens.rawValue}
    @MainActor private func choose() {
        session.chooseKit(choice)
    }
    var body:some View {
        VStack(spacing:2) {
            EquipmentSurface(kit:choice,unit:unit,session:session,rotate:{rotation=$0},choose:{choose()})
                .background {
                    EquipmentLight(kit:choice,unit:unit,pose:rotation ?? unit.displayPose)
                }.accessibilityHidden(true)
            Button(action:{choose()}) {
                HStack(spacing:6) {
                    Text(name).font(TypeRamp.row).foregroundColor(focused ? .accentColor:.primary)
                    if active {Image(systemName:"checkmark").font(.system(size:11,weight:.semibold)).foregroundStyle(Color.accentColor)}
                }.padding(.horizontal,10).frame(height:29)
                 .background(Color.accentColor.opacity(focused ? 0.09:0),in:RoundedRectangle(cornerRadius:6))
                 .overlay(RoundedRectangle(cornerRadius:6).strokeBorder(Color.accentColor.opacity(focused ? 0.64:0),lineWidth:1))
                 .frame(maxWidth:.infinity).frame(height:36).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel(name)
                .accessibilityAddTraits(active ? .isSelected:[])
        }.padding(6)
        .background(Color.primary.opacity(hover ? 0.03:0),in:RoundedRectangle(cornerRadius:12))
        .animation(reduced ? nil:.easeOut(duration:0.12),value:hover)
        .onHover{hover=$0}
    }
}

extension S9Unit {
    var displayPose:S9Pose {
        var pose=S9Pose.assembled(self)
        pose.azimuth=self == .body ? -21:-43
        pose.elevation=self == .body ? 12:16
        return pose
    }
    var displayRadius:CGFloat {self == .lens ? 211:276}
}

// 根据陈列视口的投影比例求支承点。压扁径向渐变，避免在产品边缘出现发光描边。
struct EquipmentLight:View {
    let kit:CameraKit
    let unit:S9Unit
    let pose:S9Pose
    @Environment(\.colorScheme) private var scheme
    private var support:CGPoint {
        let yaw=pose.azimuth*CGFloat.pi/180,tilt=pose.elevation*CGFloat.pi/180
        let dz=sin(tilt)*cos(yaw)
        if unit == .lens {
            let r:CGFloat=kit.lens == .zoom ? 122:kit.lens == .standard ? 116:106
            let half=(kit.lens.front-69)/2
            return CGPoint(x:sin(yaw)*half*tanh(6*dz),y:r*sqrt(max(0,1-dz*dz))+half*abs(dz))
        }
        let height:CGFloat=kit.body == .s5 ? 145:125
        let floor=height*cos(tilt)+192*abs(sin(yaw)*sin(tilt))+49*abs(dz)
        return CGPoint(x:0,y:floor)
    }
    var body:some View {
        GeometryReader {geo in
            let size=geo.size
            let scale=min(size.width,size.height)/(2*unit.displayRadius)
            let span=scale*(unit == .body ? 475:274)
            let alpha:Double=scheme == .dark ? 0.42:0.16
            ZStack {
                if scheme == .dark {
                    Circle().fill(RadialGradient(colors:[.white.opacity(0.115),.clear],center:.center,
                                                 startRadius:0,endRadius:min(size.width,size.height)*0.5))
                }
                Circle().fill(RadialGradient(colors:[.black.opacity(alpha),.black.opacity(alpha*0.38),.clear],
                                           center:.center,startRadius:0,endRadius:span/2))
                    .frame(width:span,height:span).scaleEffect(x:1,y:unit == .body ? 0.065:0.093)
                    .position(x:size.width/2+support.x*scale,y:size.height/2+(support.y+2)*scale)
            }
        }.allowsHitTesting(false)
    }
}

struct EquipmentSurface:NSViewRepresentable {
    let kit:CameraKit
    let unit:S9Unit
    let session:ModelSession
    var rotate:(S9Pose)->Void
    var choose:()->Void
    func makeNSView(context:Context)->EquipmentOrbit {
        let orbit=EquipmentOrbit(kit,unit:unit,choose:{choose()})
        orbit.rotate=rotate
        if unit == .body {orbit.rig.setScreen(session.rig.screenImage,fill:session.fillingScreen)}
        return orbit
    }
    func updateNSView(_ view:EquipmentOrbit,context:Context) {view.choose=choose;view.rotate=rotate}
    static func dismantleNSView(_ view:EquipmentOrbit,coordinator:()) {view.rotate=nil;view.scene=nil}
}

final class EquipmentOrbit:SCNView {
    let rig:S9Assembly
    var choose:()->Void
    var rotate:((S9Pose)->Void)?
    private(set) var pose:S9Pose
    private var down:NSPoint?
    private var initial=S9Pose.initial
    private var dragged=false
    init(_ kit:CameraKit,unit:S9Unit,choose:@escaping ()->Void) {
        rig=S9Assembly(kit:kit)
        self.choose=choose
        pose=unit.displayPose
        super.init(frame:NSRect(x:0,y:0,width:40,height:40),options:nil)
        scene=rig.scene;pointOfView=rig.lens
        backgroundColor = .clear
        antialiasingMode = .multisampling4X
        rendersContinuously=false
        allowsCameraControl=false
        isPlaying=false
    }
    required init?(coder:NSCoder) {fatalError()}
    override func setFrameSize(_ value:NSSize) {
        if value.width>0 && value.height>0 {super.setFrameSize(value)}
    }
    override var mouseDownCanMoveWindow:Bool {false}
    override func hitTest(_ point:NSPoint)->NSView? {frame.contains(point) ? self:nil}
    override func resetCursorRects() {addCursorRect(visibleRect,cursor:dragged ? .closedHand:.openHand)}
    override func layout() {super.layout();redraw()}
    private func redraw() {
        guard bounds.width>1,bounds.height>1 else {return}
        let aspect=bounds.width/bounds.height
        // 同类共用比例，保留不同焦段的长度和口径差异。
        rig.position(pose,aspect:aspect)
        let radius=(pose.unit ?? .body).displayRadius
        rig.lens.camera?.orthographicScale=Double(radius/min(1,aspect))
        needsDisplay=true
    }
    override func mouseDown(with event:NSEvent) {
        down=event.locationInWindow;initial=pose;dragged=false
    }
    override func mouseDragged(with event:NSEvent) {
        guard let down=down else {return}
        let dx=event.locationInWindow.x-down.x,dy=event.locationInWindow.y-down.y
        guard dragged || hypot(dx,dy)>3 else {return}
        if !dragged {dragged=true;window?.invalidateCursorRects(for:self)}
        pose.azimuth=initial.azimuth+dx*0.62
        pose.elevation=min(90,max(-90,initial.elevation-dy*0.55))
        redraw()
        rotate?(pose)
    }
    override func mouseUp(with event:NSEvent) {
        let select=down != nil && !dragged && bounds.contains(convert(event.locationInWindow,from:nil))
        down=nil;dragged=false;window?.invalidateCursorRects(for:self)
        if select {choose()}
    }
}

struct HomeHistory:View {
    @ObservedObject var session:ModelSession
    @EnvironmentObject var store:Store
    var body:some View {
        if session.hasParent {
            Icon("chevron.left","返回  Esc"){session.goBack()}
        } else if store.navigation.canGoBack || store.navigation.canGoForward {
            HStack(spacing:2) {
                Icon("chevron.left","返回  ⌘["){store.navigate(forward:false)}.disabled(!store.navigation.canGoBack)
                Icon("chevron.right","前进  ⌘]"){store.navigate(forward:true)}.disabled(!store.navigation.canGoForward)
            }
        }
    }
}

// 使用和主视口相同的几何与光照，只在型号首次出现时取一帧。六个小图只驻留内存。
private actor KitRenderer {
    static let shared=KitRenderer()
    private var cache:[String:CGImage]=[:]
    func thumbnail(kit:CameraKit,unit:S9Unit)->CGImage? {
        let key=unit == .body ? kit.body.rawValue:kit.lens.rawValue
        if let image=cache[key] {return image}
        guard !Task.isCancelled,let device=MTLCreateSystemDefaultDevice() else {return nil}
        let model=S9Assembly(kit:kit)
        var pose=S9Pose.assembled(unit)
        pose.azimuth=unit == .body ? -15:-42
        pose.elevation=unit == .body ? 10:15
        model.position(pose,aspect:1.1)
        model.lens.camera?.orthographicScale=unit == .body ? 222:185
        let renderer=SCNRenderer(device:device,options:nil)
        renderer.scene=model.scene
        renderer.pointOfView=model.lens
        let thumb=renderer.snapshot(atTime:0,with:CGSize(width:144,height:132),antialiasingMode:.multisampling4X)
        let bitmap=thumb.cgImage(forProposedRect:nil,context:nil,hints:nil)
        cache[key]=bitmap
        return bitmap
    }
}

struct KitThumbnail:View {
    let kit:CameraKit
    let unit:S9Unit
    @State private var frame:CGImage?
    var body:some View {
        Color.clear.overlay {
            if let image=frame {
                Image(decorative:image,scale:1).resizable().interpolation(.high).scaledToFit()
            }
        }.accessibilityHidden(true)
         .task(id:unit == .body ? kit.body.rawValue:kit.lens.rawValue) {
             let result=await KitRenderer.shared.thumbnail(kit:kit,unit:unit)
             if !Task.isCancelled {frame=result}
         }
    }
}
