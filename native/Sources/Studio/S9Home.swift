import SwiftUI
import SceneKit

// 独立于作品和存储卡，保留本次窗口会话中的浏览视角。
@MainActor final class ModelSession:ObservableObject {
    @Published private(set) var pose=S9Pose.initial
    @Published var hover:S9Part?
    @Published var pointedUnit:S9Unit?
    @Published var catalog:S9Unit? {
        didSet {catalogCursor=nil;pointedUnit=nil}
    }
    @Published private(set) var catalogCursor:Int?
    func options(_ unit:S9Unit)->[CameraKit] {
        if unit == .body {return CameraBody.allCases.map {CameraKit(body:$0,lens:kit.lens)}}
        return CameraLens.allCases.map {CameraKit(body:kit.body,lens:$0)}
    }
    func chooseKit(_ choice:CameraKit) {
        equip(body:choice.body,lens:choice.lens)
        catalog=nil
        hover=nil
        if pose.unit != nil || pose.selection != nil || expanded {show(nil)}
    }
    func catalogKey(_ code:UInt16)->Bool {
        guard let unit=catalog else {return false}
        let choices=options(unit)
        let index=catalogCursor ?? choices.firstIndex(of:kit) ?? 0
        switch code {
        case 53:goBack()
        case 36,76:chooseKit(choices[index])
        case 123,124,125,126:
            let stride=unit == .body ? 1:2
            let change=[123:-1,124:1,125:stride,126:-stride][Int(code)]!
            catalogCursor=max(0,min(choices.count-1,index+change))
        default:return false
        }
        return true
    }
    var closeUp:Bool {enlarged || pose.zoom>1.001}
    var hasParent:Bool {catalog != nil || pose.unit != nil || pose.selection != nil || closeUp || expanded || pose.hinge>0}
    func browse(_ unit:S9Unit) {
        finish();hover=nil
        catalog=catalog==unit ? nil:unit
    }
    @Published var choosingScreen=false
    @Published private(set) var focused=false
    @Published var enlarged=false
    private(set) var pan=CGPoint.zero
    private var canvas=CGSize.zero
    private var homeSide:CGFloat=1
    func toggleCloseUp() {
        if enlarged {leaveCloseUp();return}
        takeControl()
        var frame=pose
        frame.zoom=1
        enlarged=true
        change(frame,animated:false)
    }
    func leaveCloseUp() {
        takeControl()
        enlarged=false
        var frame=pose
        frame.zoom=1
        change(frame,animated:false)
    }
    @Published private(set) var screenPhoto:URL?
    @Published private(set) var fillingScreen=false
    @Published private(set) var loadingScreen=false
    private var screenRequest=0
    func cancelScreenRequest() {
        screenRequest &+= 1
        loadingScreen=false
    }
    func removeScreenPhoto() {
        cancelScreenRequest()
        rig.setScreen(nil)
        screenPhoto=nil
        fillingScreen=false
        if !focused {change(.initial)}
    }
    func setFill(_ fill:Bool) {
        fillingScreen=fill
        rig.setScreen(rig.screenImage,fill:fill)
        showScreen()
    }
    private func showScreen() {
        focus()
        // 保持已翻开的屏幕方向。镜头视图选图时重新显示整机。
        let unit:S9Unit?=pose.unit == .body ? .body:nil
        var next=pose.hinge>0.5 ? S9Pose.flipped:S9Pose(azimuth:180,elevation:0)
        next.unit=unit
        change(next)
    }
    func loadScreen(_ url:URL,fill:Bool) async throws {
        screenRequest &+= 1
        let ticket=screenRequest
        loadingScreen=true
        defer {if ticket==screenRequest {loadingScreen=false}}
        let work=Task.detached(priority:.userInitiated) {
            try Renderer.photograph(Photo.read(url),grade:Grade(),limit:1920)
        }
        let result=await work.result
        guard ticket==screenRequest,!Task.isCancelled else {return}
        let image=try result.get()
        rig.setScreen(image,fill:fill)
        screenPhoto=url
        fillingScreen=fill
        choosingScreen=false
        showScreen()
    }
    func focus() {focused=true}
    func goBack() {
        if catalog != nil {catalog=nil;return}
        if closeUp {leaveCloseUp();return}
        let frame=destination ?? pose
        if frame.selection != nil {finish();inspect(nil)}
        else if frame.spread>0 || frame.hinge>0 {show(frame.unit)}
        else if frame.unit != nil {show(nil)}
        else {reset()}
    }
    func reset() {
        catalog=nil
        hover=nil
        focused=false
        rig.mechanics.reset()
        enlarged=false
        change(screenPhoto==nil ? .initial:S9Pose(azimuth:168,elevation:8))
    }
    @Published private(set) var kit=CameraKit()
    private(set) lazy var rig=S9Assembly(kit:kit)
    func equip(body:CameraBody?=nil,lens:CameraLens?=nil) {
        let next=CameraKit(body:body ?? kit.body,lens:lens ?? kit.lens)
        guard next != kit else {return}
        finish()
        var frame=pose
        if let selected=pose.selection,!next.parts.contains(selected) {frame.selection=nil}
        let replacement=S9Assembly(kit:next)
        let previous=rig.mechanics
        if next.lens == kit.lens {
            replacement.mechanics.setZoom(previous.magnification)
            replacement.mechanics.setFocus(previous.focusAngle)
            replacement.mechanics.setManual(previous.manual)
        }
        if next.body == kit.body {replacement.mechanics.turn(previous.mode)}
        replacement.setScreen(rig.screenImage,fill:fillingScreen)
        rig=replacement
        kit=next
        present(frame)
    }
    var reduced=false
    var aspect:CGFloat=1.5
    private var destination:S9Pose?
    var expanded:Bool {(destination ?? pose).spread>0.001}
    private var ticks:Timer?
    private var generation=0
    func change(_ next:S9Pose,animated:Bool=true) {
        stop()
        let start=pose
        guard start != next else {return}
        if reduced || !animated {present(next);return}
        destination=next
        let distance=Double(max(abs(start.spread-next.spread),abs(start.hinge-next.hinge)))
        let duration:TimeInterval=distance>0 ? 0.16+0.29*distance:0.26
        let begin=ProcessInfo.processInfo.systemUptime
        var arc=(next.azimuth-start.azimuth).truncatingRemainder(dividingBy:360)
        if arc>180 {arc-=360}
        if arc < -180 {arc+=360}
        let id=generation
        let timer=Timer(timeInterval:1.0/60,repeats:true) { [weak self,arc] t in
            guard self != nil else {t.invalidate();return}
            DispatchQueue.main.async { [weak self] in
                guard let self=self,self.generation==id else {return}
                let p=min(1,(ProcessInfo.processInfo.systemUptime-begin)/duration)
                if p>=1 {self.stop();self.present(next);return}
                let k=CGFloat(p*p*(3-2*p))
                var frame=next
                frame.azimuth=start.azimuth+arc*k
                frame.elevation=start.elevation+(next.elevation-start.elevation)*k
                frame.spread=start.spread+(next.spread-start.spread)*k
                frame.zoom=start.zoom+(next.zoom-start.zoom)*k
                frame.hinge=start.hinge+(next.hinge-start.hinge)*k
                frame.unitMix=start.unitMix+(next.unitMix-start.unitMix)*k
                frame.weights=start.weights.mapValues{$0*(1-k)}
                for (part,weight) in next.weights {frame.weights[part,default:0]+=weight*k}
                self.present(frame)
            }
        }
        ticks=timer
        RunLoop.main.add(timer,forMode:.common)
    }
    // 首页缩放从卡片间的原尺寸连续过渡到完整画布。固定角度的取景半径，
    // 旋转时不随外接矩形改变倍率。显式进入特写后可以继续放大、平移。
    func layoutScene(size:CGSize,reference:CGFloat) {
        canvas=size
        homeSide=reference
        aspect=size.width/size.height
        draw(pose)
    }
    var drawingSide:CGFloat {
        let side=min(canvas.width,canvas.height)
        if enlarged {return side*pose.zoom}
        let t=max(0,min(1,(pose.zoom-1)*2))
        return min(side,homeSide)*min(1,pose.zoom)+max(0,side-homeSide)*t
    }
    private func draw(_ frame:S9Pose) {
        var display=frame
        let side=min(canvas.width,canvas.height)
        if side>0 {display.zoom=drawingSide/side}
        rig.position(display,aspect:aspect)
        moveTo(pan)
    }
    func moveTo(_ offset:CGPoint) {
        let extra=max(0,drawingSide-min(canvas.width,canvas.height))/2
        let limit:CGFloat=enlarged ? extra:0
        pan=CGPoint(x:min(limit,max(-limit,offset.x)),y:min(limit,max(-limit,offset.y)))
        guard canvas.height>0,let scale=rig.lens.camera?.orthographicScale else {return}
        let units=2*CGFloat(scale)/canvas.height
        rig.lens.position=SCNVector3(-pan.x*units,-pan.y*units,1550)
    }
    private func present(_ next:S9Pose) {
        pose=next
        draw(next)
    }
    func stop(){generation &+= 1;ticks?.invalidate();ticks=nil;destination=nil}
    func finish() {
        let target=destination
        stop()
        if let target=target {present(target)}
        if hover != nil {hover=nil}
    }
    func takeControl() {
        guard let target=destination else {return}
        // 拖动立即接管当前角度，只有尚未收束的单件取景需要补齐显隐。
        if pose.weights != target.weights || pose.unitMix != target.unitMix {finish()}
        else {stop()}
    }
    func show(_ unit:S9Unit?) {
        focus()
        hover=nil
        change(.assembled(unit))
    }
    private func exploded(_ unit:S9Unit?)->S9Pose {
        var next=S9Pose.exploded
        next.unit=unit
        if unit == .lens {next.azimuth = -59}
        return next
    }
    func toggle(){
        let unit=(destination ?? pose).unit
        if expanded {
            show(unit)
        } else {
            focus()
            change(exploded(unit))
        }
    }
    func flip() {
        focus()
        let base=destination ?? pose
        var next=base.hinge>0.5 ? S9Pose(azimuth:180,elevation:0):.flipped
        if base.unit == .body {next.unit = .body}
        change(next)
    }
    func inspect(_ part:S9Part?) {
        focus()
        hover=nil
        let unit=(destination ?? pose).unit
        var next=exploded(unit)
        if let value=part,part != pose.selection {
            if let unit=unit,unit != value.unit {next.unit=value.unit}
            next.selection=value
            switch value {
            case .lcd,.rear:next.azimuth = -161;next.elevation=9
            case .mode,.shoe,.shutter,.cover:next.elevation=42;next.azimuth = -44
            case .glass,.mount,.chassis:next.azimuth = -19;next.elevation=10
            default:next.azimuth = -48;next.elevation=16
            }
        }
        change(next)
    }
    func spread(_ amount:CGFloat) {
        var next=pose
        // 保持滑动连续，默认角度随分解拉开，用户手调过的角度保持不变。
        let start=S9Pose.assembled(next.unit)
        let end=exploded(next.unit)
        let yawDelta=end.azimuth-start.azimuth
        if next.selection != nil || next.hinge>0 || abs(next.azimuth-(start.azimuth+yawDelta*next.spread))<0.01 {
            next.azimuth=start.azimuth+yawDelta*amount
            next.elevation=start.elevation+(end.elevation-start.elevation)*amount
        }
        next.spread=amount;next.selection=nil;next.hinge=0
        change(next,animated:false)
    }
    func angle(_ yaw:CGFloat,_ tilt:CGFloat) {
        focus()
        var next=destination ?? pose
        next.azimuth=yaw;next.elevation=tilt;next.zoom=1;next.selection=nil;next.hinge=0
        change(next)
    }
    func zoom(_ factor:CGFloat) {
        guard factor != 1 else {return}
        takeControl()
        focus()
        var next=pose
        next.zoom=max(enlarged ? 1:0.65,min(enlarged ? 2.5:1.5,pose.zoom*factor))
        if abs(next.zoom-1)<0.002 {next.zoom=1}
        change(next,animated:false)
    }
}

private struct ModelView:NSViewRepresentable {
    let session:ModelSession
    let rig:S9Assembly
    let reference:CGFloat
    func makeNSView(context:Context)->OrbitView {OrbitView(session)}
    func updateNSView(_ view:OrbitView,context:Context) {
        if view.sceneView.scene !== rig.scene {view.installScene()}
        if view.reference != reference {view.reference=reference;view.needsLayout=true}
    }
    static func dismantleNSView(_ view:OrbitView,coordinator:()) {
        view.sceneView.scene=nil
        view.session.rig.mechanics.press(false)
    }
}

// 鼠标落点由 SceneKit 做几何拾取。移动和缩放均作用于相机与节点，保留三维视差。
private final class OrbitView:NSView {
    let sceneView=SCNView(frame:NSRect(x:0,y:0,width:32,height:32),options:nil)
    let session:ModelSession
    var reference:CGFloat=1
    private var start:NSPoint?
    private var initialPan=CGPoint.zero
    private var origin=S9Pose.initial
    private var orbiting=false
    private var area:NSTrackingArea?
    init(_ session:ModelSession) {
        self.session=session
        super.init(frame:.zero)
        sceneView.backgroundColor = .clear
        installScene()
        sceneView.antialiasingMode = .multisampling4X
        sceneView.preferredFramesPerSecond=60
        sceneView.isPlaying=false;sceneView.rendersContinuously=false
        sceneView.autoenablesDefaultLighting=false
        addSubview(sceneView)
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
    }
    func installScene() {
        sceneView.scene=session.rig.scene
        sceneView.pointOfView=session.rig.lens
        setAccessibilityLabel(session.kit.body.rawValue+"，"+session.kit.lens.rawValue+"，可旋转、缩放和拆分")
    }
    required init?(coder:NSCoder){fatalError()}
    override var mouseDownCanMoveWindow:Bool {false}
    override func hitTest(_ point:NSPoint)->NSView? {frame.contains(point) ? self:nil}
    override func layout() {
        super.layout()
        guard bounds.height>1,bounds.width>1 else {return}
        sceneView.frame=bounds
        session.layoutScene(size:bounds.size,reference:reference)
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area=area {removeTrackingArea(area)}
        let t=NSTrackingArea(rect:.zero,options:[.activeInKeyWindow,.inVisibleRect,.mouseMoved,.mouseEnteredAndExited],owner:self)
        addTrackingArea(t);area=t
    }
    private enum Action {case orbit,pan,dial,shutter,hinge,focus,zoom,slider,split,playback}
    private var action=Action.orbit
    private var anchor:CGFloat=0
    private var currentCursor=NSCursor.openHand
    private func target(_ event:NSEvent)->(S9Part?,Action) {
        let p=sceneView.convert(event.locationInWindow,from:nil)
        guard let hit=sceneView.hitTest(p,options:[.backFaceCulling:false,.searchMode:SCNHitTestSearchMode.closest.rawValue]).first else {return (nil,.orbit)}
        var n:SCNNode?=hit.node
        var slider=false
        while let current=n {
            if current.name=="AF/MF" {slider=true}
            if let name=current.name,let part=S9Part(rawValue:name) {
                if event.modifierFlags.contains(.option),session.pose.selection==nil {return (part,.split)}
                guard !session.expanded,session.pose.selection==nil else {return (part,.orbit)}
                let local=current.convertPosition(hit.worldCoordinates,from:nil)
                switch part {
                case .cover where local.y>108 && session.pose.elevation>40:
                    // 顶视下，射线穿过同心圆的中心缝时也归属拨盘。
                    let large=session.kit.body == .s5
                    if hypot(local.x+(large ? 48:65),local.z+(large ? 10:14))<29 {return (.mode,.dial)}
                    if hypot(local.x+(large ? 145:136),local.z-(large ? 94:18))<19 {return (.shutter,.shutter)}
                    return (part,.orbit)
                case .mode:return (part,.dial)
                case .shutter:return (part,.shutter)
                case .lcd where local.x < -57 || local.x>139:return (part,.hinge)
                case .zoom:return (part,.zoom)
                case .focus:return (part,.focus)
                case .barrel where slider:return (part,.slider)
                case .rear:
                    let large=session.kit.body == .s5
                    if hypot(local.x-(large ? 168:-159),local.y-(large ? 74:12))<13 {return (part,.playback)}
                    return (part,.orbit)
                default:return (part,.orbit)
                }
            }
            n=current.parent
        }
        return (nil,.orbit)
    }
    private func part(_ event:NSEvent)->S9Part? {target(event).0}
    private var onModel=false {
        didSet {if oldValue != onModel {window?.invalidateCursorRects(for:self)}}
    }
    override func resetCursorRects() {
        if orbiting || onModel {addCursorRect(visibleRect,cursor:orbiting ? .closedHand:currentCursor)}
    }
    override func mouseEntered(with event:NSEvent){mouseMoved(with:event)}
    override func mouseMoved(with event:NSEvent) {
        let (hit,control)=target(event)
        let cursor:NSCursor
        switch control {
        case .dial,.hinge,.split:cursor = .resizeLeftRight
        case .zoom,.focus:cursor = .resizeUpDown
        case .shutter,.slider,.playback:cursor = .pointingHand
        case .pan:cursor = .openHand
        case .orbit:cursor = hit == .lcd && !session.expanded ? .pointingHand:.openHand
        }
        if cursor !== currentCursor {currentCursor=cursor;window?.invalidateCursorRects(for:self)}
        let hint:String?=hit == nil ? nil:session.expanded ? "组合　空格":session.enlarged ? "平移　⇧ 拖动":"分解　空格"
        if toolTip != hint {toolTip=hint}
        onModel=hit != nil
        let target=session.expanded && session.pose.selection == nil ? hit:nil
        if session.hover != target {session.hover=target}
        let unit=session.expanded || session.pose.unit != nil ? nil:hit?.unit
        if session.pointedUnit != unit {session.pointedUnit=unit}
    }
    override func mouseExited(with event:NSEvent){onModel=false;session.pointedUnit=nil;if session.hover != nil {session.hover=nil}}
    override func mouseDown(with event:NSEvent) {
        window?.makeFirstResponder(nil)
        start=event.locationInWindow;origin=session.pose
        initialPan=session.pan
        action=session.enlarged && event.modifierFlags.contains(.shift) ? .pan:target(event).1
        let m=session.rig.mechanics
        switch action {
        case .dial:anchor=m.mode
        case .focus:anchor=m.focusAngle
        case .zoom:anchor=m.magnification
        case .shutter:m.press(true)
        default:break
        }
    }
    override func mouseDragged(with event:NSEvent) {
        guard let start=start else {return}
        let dx=event.locationInWindow.x-start.x,dy=event.locationInWindow.y-start.y
        guard orbiting || hypot(dx,dy)>3 else {return}
        if !orbiting {
            orbiting=true;session.hover=nil;session.pointedUnit=nil
            session.takeControl()
            origin=session.pose
            window?.invalidateCursorRects(for:self)
        }
        let m=session.rig.mechanics
        let delta=abs(dy)>abs(dx) ? dy:dx
        switch action {
        case .pan:session.moveTo(CGPoint(x:initialPan.x+dx,y:initialPan.y+dy));return
        case .split:session.spread(min(1,max(0,origin.spread+dx/210)));return
        case .dial:m.turn(anchor+delta/42);return
        case .focus:m.setFocus(anchor+delta/57);return
        case .zoom:
            m.setZoom(anchor+delta/116)
            session.objectWillChange.send()
            return
        case .hinge:
            var next=origin
            let direction:CGFloat=cos(origin.azimuth * .pi/180)<0 ? -1:1
            next.hinge=min(1,max(0,origin.hinge+direction*dx/max(112,bounds.width*0.34)))
            session.change(next,animated:false)
            return
        case .slider:m.setManual(dx>0);return
        case .shutter:m.press(false)
        default:break
        }
        var next=origin
        next.azimuth=origin.azimuth+dx*0.45
        next.elevation=max(-90,min(90,origin.elevation-dy*0.4))
        session.change(next,animated:false)
    }
    override func mouseUp(with event:NSEvent) {
        defer {start=nil;orbiting=false;window?.invalidateCursorRects(for:self)}
        guard start != nil else {return}
        let m=session.rig.mechanics
        switch action {
        case .shutter:m.press(false);return
        case .slider:if !orbiting {m.setManual(!m.manual)};return
        case .dial:
            let step=CGFloat.pi*2/9
            m.turn((m.mode/step).rounded()*step+(orbiting ? 0:step))
            return
        case .playback where !orbiting:session.choosingScreen=true;return
        case .hinge where orbiting:
            var next=session.pose
            next.hinge=next.hinge>=0.5 ? 1:0
            session.change(next)
            return
        default:break
        }
        guard let start=start,!orbiting,hypot(event.locationInWindow.x-start.x,event.locationInWindow.y-start.y)<=3 else {return}
        session.pointedUnit=nil
        let selected=part(event)
        if selected == nil && event.clickCount==2 {
            session.toggleCloseUp()
        } else if selected == .lcd && (session.pose.spread<0.01 || session.pose.selection == .lcd) {
            session.hover=nil
            session.choosingScreen=true
        } else if session.pose.spread==0 && session.pose.selection==nil && selected != nil {
            session.hover=nil
            session.show(selected?.unit == session.pose.unit ? nil:selected?.unit)
        } else if selected != nil || session.pose.selection != nil {
            session.hover=nil
            session.inspect(selected)
        }
    }
    override func magnify(with event:NSEvent) {session.zoom(1+event.magnification)}
    override func scrollWheel(with event:NSEvent) {
        guard session.closeUp || part(event) != nil else {super.scrollWheel(with:event);return}
        session.zoom(exp(event.scrollingDeltaY*(event.hasPreciseScrollingDeltas ? 0.003:0.05)))
    }
}

struct S9Home:View {
    @EnvironmentObject private var store:Store
    @ObservedObject private var usb=DirectCamera.shared
    private var volumes:[MountedMedia] {store.media}
    @State private var activeSection:SectionID?
    @State private var hover:S9Unit?
    @Environment(\.accessibilityReduceMotion) var reduced
    @Environment(\.colorScheme) var scheme
    @ObservedObject var session:ModelSession
    var body:some View {
        GeometryReader {geo in
            let resources:[SectionID]=volumes.isEmpty && usb.model==nil ? [.gallery,.looks]:[.gallery,.looks,.camera]
            let home=HomeLayout(size:geo.size,enlarged:false)
            let layout=HomeLayout(size:geo.size,enlarged:session.closeUp)
            ZStack(alignment:.top) {
                if !session.closeUp {
                    if session.catalog==nil {
                        EquipmentLinks(layout:layout,rig:session.rig,pose:session.pose,highlight:hover ?? session.pointedUnit,
                                       resources:resources,activeSection:activeSection)
                        Welcome().position(x:layout.cx,y:layout.greetingY).allowsHitTesting(false)
                    }
                    Overview(layout:layout,session:session,kit:session.kit,unit:session.catalog,
                             hover:$hover,modelHover:session.pointedUnit)
                    if session.catalog==nil {
                        Workbench(volumes:volumes,direct:usb.model.map{[$0,usb.mode]},resources:resources,layout:layout,active:activeSection) {activeSection=$0}.equatable()
                    }
                }
                if let unit=session.catalog {
                    EquipmentGallery(session:session,unit:unit,kit:session.kit)
                        .id(unit)
                        .frame(width:layout.width-layout.cardWidth-24,height:max(1,geo.size.height-54))
                        .position(x:layout.left+(layout.width+layout.cardWidth+24)/2,y:geo.size.height/2-8)
                } else {
                    let height=layout.enlarged ? geo.size.height:layout.cy+layout.modelHeight/2+12
                    ZStack {
                        ModelView(session:session,rig:session.rig,reference:home.modelHeight)
                            .frame(width:layout.modelWidth,height:layout.modelHeight)
                            .background {
                                if scheme == .dark {
                                    Circle().fill(RadialGradient(colors:[.white.opacity(0.085),.clear],center:.center,startRadius:0,endRadius:layout.modelHeight/2))
                                }
                                if !session.closeUp {shadow(home.modelHeight)}
                            }
                            .position(x:layout.modelWidth/2,y:layout.cy)
                        if let part=session.hover {
                            Text(part.rawValue).font(TypeRamp.detail).foregroundStyle(.secondary)
                                .position(x:layout.modelWidth/2,y:height-14).allowsHitTesting(false)
                        }
                    }.frame(width:layout.modelWidth,height:height)
                        .contentShape(Rectangle())
                        .contextMenu {viewActions}
                        .position(x:layout.cx,y:height/2)
                }
            }.frame(width:geo.size.width,height:geo.size.height).clipped()
            .onChange(of:session.catalog){_ in activeSection=nil;hover=nil}
        }.background(ScreenPhotoSheet(store:store,presented:session.choosingScreen))
            .onDisappear{session.finish();session.pointedUnit=nil;hover=nil}
    }
    // 阴影跟随支承面移动，不参与相机的取景计算。
    private func shadow(_ side:CGFloat)->some View {
        let p=session.pose
        let frame=session.rig.orbitFrame(p.unit,p)
        let factor=side*p.zoom/(2*frame.radius)
        let yaw=p.azimuth*CGFloat.pi/180,tilt=p.elevation*CGFloat.pi/180
        let depth=sin(tilt)*cos(yaw)
        let across=abs(sin(tilt)*sin(yaw))
        let kit=session.kit
        let tip=kit.lens.front+session.rig.mechanics.travel
        let radius:CGFloat=kit.lens == .zoom ? 122:kit.lens == .standard ? 116:106
        let lensFloor=(frame.y-1)*cos(tilt)+radius*sqrt(max(0,1-depth*depth))
            + (depth>0 ? tip-frame.z:69-frame.z)*depth-(47+kit.body.mountShift-frame.x)*sin(tilt)*sin(yaw)
        let bodyFloor=(frame.y+120)*cos(tilt)+across*193+abs(depth)*58-frame.z*depth
        let bottom=p.unit == .lens ? lensFloor:p.unit == .body ? bodyFloor:max(bodyFloor,lensFloor)
        let opacity=(1-p.spread)*(1-p.hinge)*pow(cos(tilt),2)*(p.selection == nil ? 1:0)
        let extent=abs(cos(yaw))*399+abs(sin(yaw))*115
        let axis=(47+kit.body.mountShift-frame.x)*cos(yaw)+(tip-frame.z)*sin(yaw)
        let camX = -frame.x*cos(yaw)-frame.z*sin(yaw)
        let strength:Double=scheme == .dark ? 0.48:0.19
        func pool(_ width:CGFloat,_ height:CGFloat,_ x:CGFloat,_ y:CGFloat,_ alpha:Double)->some View {
            let span=width*factor
            return Circle().fill(RadialGradient(colors:[.black.opacity(alpha),.black.opacity(alpha*0.37),.clear],center:.center,startRadius:0,endRadius:span/2))
                .frame(width:span,height:span)
                .scaleEffect(x:1,y:height/width)
                .offset(x:x*factor,y:y*factor)
        }
        return ZStack {
            pool(p.unit == .lens ? 288:max(388,extent+94),46,0,bottom+5,strength*0.57)
            if p.unit != .lens {
                pool(extent,13,camX,bodyFloor+1,strength*Double(max(0,1-(bottom-bodyFloor)/48)))
            }
            if p.unit != .body {
                pool(radius*1.35,14,axis,lensFloor+2,strength*Double(max(0,1-(bottom-lensFloor)/46)))
            }
        }.opacity(Double(opacity)).allowsHitTesting(false)
    }
    @ViewBuilder private var viewActions:some View {
        Button(session.expanded ? "组合":"分解"){session.toggle()}.keyboardShortcut(.space,modifiers:[])
        if session.pose.unit != .lens {
            Button("屏幕相片…"){session.choosingScreen=true}
            Button(session.pose.hinge>0.5 ? "收起":"翻屏"){session.flip()}
        }
        Button(session.enlarged ? "退出特写":"查看特写"){session.toggleCloseUp()}
        Divider()
        Button("复位"){session.rig.mechanics.reset();session.show(session.pose.unit)}
        Button("恢复首页"){session.reset()}
        Menu("方向") {
            Button("正面"){session.angle(0,0)}
            Button("背面"){session.angle(180,0)}
            Button("顶面"){session.angle(180,90)}
            Button("左侧"){session.angle(-90,0)}
            Button("右侧"){session.angle(90,0)}
        }
        Menu("查看部件") {
            ForEach(S9Unit.allCases,id:\.self){unit in Button(unit.rawValue){session.show(unit)}}
            Divider()
            ForEach(session.kit.parts.filter{session.pose.unit == nil || $0.unit == session.pose.unit},id:\.self){part in
                Button(part.rawValue){session.inspect(part)}
            }
        }
    }
}
