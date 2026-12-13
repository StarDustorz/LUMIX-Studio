import AppKit
import SceneKit

// 参照实物三视图重建。机身宽 399 单位对应 126 mm。
// 坐标原点在机身中部，+Z 指向镜头，+Y 指向顶板。每个组件可独立变换和拾取。
enum S9Part:String,CaseIterable {
    case chassis="机身骨架", cover="顶盖", mode="模式转盘", shutter="快门与前拨盘", shoe="附件靴"
    case rear="背板与控制键", lcd="翻转显示屏", mount="L 卡口", barrel="镜筒", zoom="变焦环", focus="对焦环", glass="前镜组"
    var unit:S9Unit {
        switch self {
        case .barrel,.zoom,.focus,.glass:return .lens
        default:return .body
        }
    }
    var separation:SCNVector3 {
        switch self {
        case .chassis:return SCNVector3(0,0,0)
        case .cover:return SCNVector3(0,68,0)
        case .mode:return SCNVector3(0,122,-10)
        case .shutter:return SCNVector3(-13,119,8)
        case .shoe:return SCNVector3(0,104,-18)
        case .rear:return SCNVector3(0,0,-125)
        case .lcd:return SCNVector3(0,-16,-246)
        case .mount:return SCNVector3(0,0,86)
        case .barrel:return SCNVector3(0,0,164)
        case .zoom:return SCNVector3(0,0,226)
        case .focus:return SCNVector3(0,0,285)
        case .glass:return SCNVector3(0,0,346)
        }
    }
}

enum S9Unit:String,CaseIterable {
    case body="机身", lens="镜头"
    var parts:[S9Part] {S9Part.allCases.filter{$0.unit==self}}
}

enum CameraBody:String,CaseIterable {
    case s9="LUMIX S9",s5="LUMIX S5"
    var mountShift:CGFloat {self == .s5 ? 11:0}
}

enum CameraLens:String,CaseIterable {
    case compact="18–40mm F4.5–6.3", pancake="26mm F8", standard="50mm F1.8", zoom="20–60mm F3.5–5.6"
    var isZoom:Bool {self == .compact || self == .zoom}
    // 卡口平面到前缘的距离，收纳状态。
    var length:CGFloat {
        switch self {
        case .compact:return 40.9
        case .pancake:return 18.1
        case .standard:return 82
        case .zoom:return 87.2
        }
    }
    var front:CGFloat {69+length*3.16}
}

struct CameraKit:Equatable {
    var body:CameraBody = .s9
    var lens:CameraLens = .compact
    var parts:[S9Part] {S9Part.allCases.filter { $0 != .zoom || lens.isZoom }}
}

final class S9Assembly {
    let mechanics=CameraMechanics()
    let kit:CameraKit
    let scene=SCNScene(), lens=SCNNode(), pitch=SCNNode(), yaw=SCNNode(), center=SCNNode()
    private(set) var groups=[S9Part:SCNNode]()
    let leather=S9Finish.leather.make(.black)
    let grip=S9Finish.flatLeather.make(.black)
    private let turned=S9Finish.turned.make(.lightGray)
    private let display=S9Finish.display.make(.black)
    private let pixels=SCNPlane(width:207,height:138)
    private let screenContent=SCNMaterial()
    private(set) var screenNode=SCNNode()
    private(set) var screenImage:CGImage?
    // 唯一允许显示位图的表面是用户主动选片后的液晶区域。
    func setScreen(_ photo:CGImage?,fill:Bool=false) {
        screenImage=photo
        SCNTransaction.begin();SCNTransaction.disableActions=true
        defer {SCNTransaction.commit()}
        guard let photo=photo else {
            screenNode.isHidden=true
            screenContent.diffuse.contents=NSColor.black
            return
        }
        var frame=photo
        let w=CGFloat(photo.width),h=CGFloat(photo.height)
        if fill {
            let width=min(w,h*1.5),height=min(h,w/1.5)
            let crop=CGRect(x:(w-width)/2,y:(h-height)/2,width:width,height:height)
            frame=photo.cropping(to:crop) ?? photo
        }
        let scale=min(207/w,138/h)
        pixels.width=fill ? 207:w*scale
        pixels.height=fill ? 138:h*scale
        screenContent.diffuse.contents=frame
        screenNode.isHidden=false
    }
    private let sensor=S9Finish.sensor.make(.black)
    private var localBounds=[S9Part:(min:SCNVector3,max:SCNVector3)]()
    private var metals=[Int:SCNMaterial]()
    private var marks=[String:SCNText]()
    init(kit:CameraKit=CameraKit()) {
        self.kit=kit
        scene.background.contents=NSColor.clear
        let camera=SCNCamera()
        camera.usesOrthographicProjection=true
        camera.orthographicScale=510
        camera.zNear=5;camera.zFar=3500
        lens.camera=camera;lens.position=SCNVector3(0,0,1550)
        scene.rootNode.addChildNode(lens)
        scene.rootNode.addChildNode(pitch);pitch.addChildNode(yaw);yaw.addChildNode(center)
        for part in kit.parts {
            let node=SCNNode()
            node.name=part.rawValue;groups[part]=node;center.addChildNode(node)
        }
        light(.ambient,560,0,0,0)
        light(.directional,800,-0.78,-0.55,0)
        light(.directional,380,0.38,1.04,0.4)
        light(.directional,590,-0.8,2.8,0)
        if kit.body == .s5 {s5Body();s5Deck();s5Back()}
        else {body();deck();rear()}
        finishingHardware()
        optics();seats()
        if kit.lens == .compact {
            // 旧版镜筒的截面使用 69…201.2。整组沿光轴归一至收纳长度。
            for (key,group) in groups where key.unit == .lens {
                let barrel=SCNNode()
                for child in group.childNodes {
                    child.position=SCNVector3(child.position.x-47,child.position.y-1,child.position.z-69)
                    barrel.addChildNode(child)
                }
                barrel.position=SCNVector3(47,1,69)
                let radial=67.9*3.16/(2*104.6)
                barrel.scale=SCNVector3(radial,radial,(kit.lens.front-69)/132.2)
                group.addChildNode(barrel)
            }
        }
        // S5 机身右移的光轴也适用于镜头、触点与独立缩略视图。
        for (key,group) in groups where key.unit == .lens || key == .mount {
            for n in group.childNodes {n.position.x+=kit.body.mountShift}
        }
        mechanics.install(self)
        localBounds=groups.mapValues{$0.boundingBox}
    }
    private func light(_ kind:SCNLight.LightType,_ brightness:CGFloat,_ x:CGFloat,_ y:CGFloat,_ z:CGFloat) {
        let node=SCNNode(),light=SCNLight()
        light.type=kind;light.intensity=brightness
        node.light=light;node.eulerAngles=SCNVector3(x,y,z);scene.rootNode.addChildNode(node)
    }
    func metal(_ tint:Int)->SCNMaterial {
        if let m=metals[tint]{return m}
        let color=NSColor(srgbRed:CGFloat((tint>>16)&255)/255,green:CGFloat((tint>>8)&255)/255,blue:CGFloat(tint&255)/255,alpha:1)
        let m:SCNMaterial
        if tint>=0x747474 && tint<0xe20000 && tint != 0xc11d22 {m=S9Finish.satin.make(color)}
        else if (0x111111...0x505055).contains(tint) {m=S9Finish.anodized.make(color)}
        else {m=SCNMaterial()}
        m.diffuse.contents=color
        m.lightingModel = .blinn
        m.specular.contents=NSColor(white:tint>0x484848 ? 0.36:0.10,alpha:1)
        m.shininess=0.48;m.isDoubleSided=true
        metals[tint]=m
        return m
    }
    @discardableResult func node(_ group:S9Part,_ shape:SCNGeometry,_ material:SCNMaterial,
                                          _ x:CGFloat,_ y:CGFloat,_ z:CGFloat)->SCNNode {
        shape.materials=[material]
        let n=SCNNode(geometry:shape)
        n.position=SCNVector3(x,y,z);groups[group]!.addChildNode(n)
        return n
    }
    func block(_ part:S9Part,_ tint:Int,_ x:CGFloat,_ y:CGFloat,_ z:CGFloat,
                       _ w:CGFloat,_ h:CGFloat,_ d:CGFloat,_ radius:CGFloat) {
        let box=SCNBox(width:w,height:h,length:d,chamferRadius:radius)
        box.chamferSegmentCount=6
        node(part,box,metal(tint),x,y,z)
    }
    func tube(_ part:S9Part,_ tint:Int,_ x:CGFloat,_ y:CGFloat,_ z:CGFloat,
                      _ r:CGFloat,_ length:CGFloat,_ hole:CGFloat=0,_ axis:CGFloat = .pi/2) {
        let tube=SCNTube(innerRadius:max(hole,0.01),outerRadius:r,height:length)
        tube.radialSegmentCount=r>50 ? 128:60
        node(part,tube,metal(tint),x,y,z).eulerAngles.x=axis
    }
    // 拆分面以可见的安装台阶和消光环表达，内部为展示结构，并非维修图。
    private func compactSeats() {
        for (part,z,r): (S9Part,CGFloat,CGFloat) in [(.barrel,116.9,101),(.zoom,147.9,102),(.focus,177.9,101)] {
            tube(part,0x171719,47,1,z,r,1.8,72)
            tube(part,0x333337,47,1,z+1.4,91,1.6,83)
            tube(part,0x121215,47,1,z-7,78,22,68)
            for index in 0..<4 {
                tube(part,0x222224,47,1,z-4+CGFloat(index)*1.9,82,0.8,77)
            }
        }
        tube(.barrel,0x141418,47,1,94,78,43,56)
        tube(.barrel,0x25252a,47,1,115,59,2,47)
        tube(.barrel,0x0a1019,47,1,115,48,1)
        tube(.barrel,0x232333,47,1,116,27,1)
        tube(.barrel,0x080910,47,1,116.65,22,0.55)
    }
    private func seats() {
        if kit.lens == .compact {compactSeats()}
        tube(.mount,0x303034,47,1,56,86,12,79)
        // 背板的内侧、显示屏背壳与铰链。
        block(.rear,0x242429,0,-18,-46.8,369,168,2,1)
        block(.rear,0x131315,-8,-18,-44.8,320,128,3,1)
        block(.rear,0x27272b,-8,-18,-43,303,115,1.2,0.6)
        for x:CGFloat in [-172,172] {
            for y:CGFloat in [56,-91] {
                tube(.rear,0x08080a,x,y,-45,5,1.7)
                tube(.rear,0x505053,x,y,-44,3,0.9)
            }
        }
        block(.lcd,0x212124,36,-32,-62.4,250,159,1.6,0.75)
        panel(.lcd,grip,36,-32,-61.5,243,153,1.4,5)
        tube(.lcd,0x222225,166,-32,-67,7.2,105,0,0)
        for y:CGFloat in [-70,7] {tube(.lcd,0x080809,166,y,-67,7.6,2.6,0,0)}
        guard kit.body == .s9 else {return}
        for x:CGFloat in [-65,-136] {
            let z:CGFloat=x == -65 ? -14:18
            tube(.cover,0x555558,x,x == -65 ? 117.4:113.5,z,18,1.4,6,0)
            tube(.cover,0x28282c,x,x == -65 ? 118:114,z,7,2,0,0)
        }
    }
}

struct S9Pose:Equatable {
    var azimuth:CGFloat = -21
    var elevation:CGFloat = 13
    var spread:CGFloat=0
    var zoom:CGFloat=1
    var hinge:CGFloat=0
    var unit:S9Unit? {
        didSet {unitMix=unit == .body ? -1:unit == .lens ? 1:0}
    }
    var unitMix:CGFloat=0
    static func assembled(_ unit:S9Unit?)->Self {
        var view=S9Pose.initial
        view.unit=unit
        if unit == .lens {view.azimuth = -38;view.elevation=21}
        return view
    }
    var selection:S9Part? {
        didSet {weights=selection.map {[$0:1]} ?? [:]}
    }
    // 选中部件时同时插值取景中心和视野，切换途中也能直接反向。
    var weights:[S9Part:CGFloat]=[:]
    static let initial=S9Pose()
    static let flipped=S9Pose(azimuth:-14,elevation:9,hinge:1)
    static let exploded=S9Pose(azimuth:-56,elevation:19,spread:1)
    var selectedOffsets:[S9Part:SCNVector3] {
        var offsets=[S9Part:SCNVector3]()
        for part in S9Part.allCases {
            let delta=part.separation
            let u=spread
            offsets[part]=SCNVector3(delta.x*u,delta.y*u,delta.z*u)
        }
        return offsets
    }
}
extension S9Assembly {
    struct OrbitFrame {
        var x:CGFloat=0,y:CGFloat=0,z:CGFloat=0,radius:CGFloat=0
        func mixed(with end:Self,by t:CGFloat)->Self {
            Self(x:x+(end.x-x)*t,y:y+(end.y-y)*t,z:z+(end.z-z)*t,radius:radius+(end.radius-radius)*t)
        }
    }
    // 预留绕机身任意轴旋转时的对角线。仅拆装、翻屏与切换部件改变取景。
    func orbitFrame(_ unit:S9Unit?,_ pose:S9Pose)->OrbitFrame {
        let s5=kit.body == .s5
        let spread=pose.spread
        let front=kit.lens.front
        if unit == .lens {
            let r:CGFloat=kit.lens == .zoom ? 124:kit.lens == .standard ? 118:108
            let half=(front-69)/2+91*spread
            return OrbitFrame(x:47+kit.body.mountShift,y:1,z:(front+69)/2+255*spread,radius:hypot(r,half)*1.09)
        }
        let bodyOnly=unit == .body
        let dz=bodyOnly ? (s5 ? 19:0):max(12,(front-120)*0.45)
        let pivot=dz+(bodyOnly ? -78:93)*spread
        let base:CGFloat=s5 ? 278:254
        let bodyRadius=hypot(base,dz+54)-4
        let glassRadius=hypot(front-dz,s5 ? 184:175)
        let radius=bodyOnly ? bodyRadius:max(bodyRadius,glassRadius)
        let far=bodyOnly ? hypot(201,330+pivot):hypot(front+346-pivot,190)
        let separated=max(far,hypot(330+pivot,187),bodyOnly ? 374:0)
        let normal=OrbitFrame(x:0,y:(s5 ? 22:5)+spread*26,z:pivot,radius:radius+(separated+14-radius)*spread)
        let hinge=sin(pose.hinge*CGFloat.pi/2)
        let open=OrbitFrame(x:105,y:5,z:-18,radius:max(370,bodyOnly ? 0:hypot(front+18,161)))
        return normal.mixed(with:open,by:hinge)
    }
    func position(_ pose:S9Pose,aspect:CGFloat,duration:Double=0) {
        let x=pose.elevation*CGFloat.pi/180,y=pose.azimuth*CGFloat.pi/180
        let offsets=pose.selectedOffsets
        SCNTransaction.begin()
        SCNTransaction.animationDuration=duration
        SCNTransaction.animationTimingFunction=CAMediaTimingFunction(controlPoints:0.22,0.78,0.22,1)
        pitch.eulerAngles.x=x;yaw.eulerAngles.y=y
        mechanics.separation(pose.spread)
        let focus=pose.weights.values.reduce(0,+)
        let unit:S9Unit=pose.unitMix<0 ? .body:.lens
        let isolate=abs(pose.unitMix)
        var partFrame=OrbitFrame()
        for (key,group) in groups {
            let weight=pose.weights[key] ?? 0
            let opacity=max(0,1-max((focus-weight)*1.75,key.unit==unit ? 0:isolate*1.36))
            if group.opacity != opacity {group.opacity=opacity}
            if group.isHidden != (opacity<0.001) {group.isHidden=opacity<0.001}
            let pos=offsets[key]!
            let angle=key == .lcd ? -pose.hinge*CGFloat.pi*0.935:0
            let co=cos(angle),si=sin(angle)
            let origin=SCNVector3(pos.x+166*(1-co)+67*si,pos.y,pos.z-67*(1-co)+166*si)
            group.position=origin
            if key == .lcd {group.eulerAngles.y=angle}
            if weight>0,let box=localBounds[key] {
                let a=box.min,b=box.max
                let dx=(b.x-a.x)/2,dy=(b.y-a.y)/2,dz=(b.z-a.z)/2
                let radius=key.unit == .lens || key == .mount ? hypot(max(dx,dy),dz):hypot(hypot(dx,dy),dz)
                partFrame.x+=weight*((a.x+b.x)/2+pos.x)
                partFrame.y+=weight*((a.y+b.y)/2+pos.y)
                partFrame.z+=weight*((a.z+b.z)/2+pos.z)
                partFrame.radius+=weight*max(44,radius*1.145)
            }
        }
        // 旋转只改变两个父节点。固定在模型空间的轴心和半径不依赖观察角度。
        let full=orbitFrame(nil,pose)
        let isolated=orbitFrame(unit,pose)
        var frame=full.mixed(with:isolated,by:isolate)
        frame=frame.mixed(with:OrbitFrame(),by:focus)
        // 先在子节点移至局部原点，再由父节点旋转，避免 SceneKit 对 pivot 分解时产生位移。
        center.position=SCNVector3(-frame.x-partFrame.x,-frame.y-partFrame.y,-frame.z-partFrame.z)
        let scale=(frame.radius+partFrame.radius)/min(1,max(0.35,aspect))/pose.zoom
        lens.camera?.orthographicScale=Double(scale)
        SCNTransaction.commit()
    }
}

// 面板沿局部 Z 挤出。圆角和边缘倒角分别决定轮廓和高光宽度。
extension S9Assembly {
    func panel(_ part:S9Part,_ material:SCNMaterial,_ x:CGFloat,_ y:CGFloat,_ z:CGFloat,
               _ w:CGFloat,_ h:CGFloat,_ depth:CGFloat,_ radius:CGFloat,_ top:Bool=false,_ bevel:CGFloat=0.5) {
        let path=NSBezierPath(roundedRect:NSRect(x:-w/2,y:-h/2,width:w,height:h),xRadius:radius,yRadius:radius)
        path.flatness=0.08
        let shape=SCNShape(path:path,extrusionDepth:depth)
        shape.chamferRadius=min(depth*0.4,bevel)
        let n=node(part,shape,material,x,y,z)
        if top {n.eulerAngles.x = -.pi/2}
    }
    // 标记直接用字形轮廓挤出，按刻印区域定宽。
    @discardableResult
    func printMark(_ part:S9Part,_ value:String,_ color:Int,_ x:CGFloat,_ y:CGFloat,_ z:CGFloat,
                   _ w:CGFloat,_ h:CGFloat,back:Bool=false,angle:CGFloat=0)->SCNNode {
        let cacheKey="\(color)/\(value)"
        let text:SCNText
        if let glyph=marks[cacheKey] {text=glyph}
        else {
            text=SCNText(string:value,extrusionDepth:0.1)
            text.font=NSFont(name:"HelveticaNeue-Medium",size:18) ?? .systemFont(ofSize:18,weight:.medium)
            text.flatness=0.07
            marks[cacheKey]=text
        }
        let (lo,hi)=text.boundingBox
        let n=node(part,text,metal(color),x,y,z)
        n.pivot=SCNMatrix4MakeTranslation((lo.x+hi.x)/2,(lo.y+hi.y)/2,0)
        let glyphWidth=max(0.1,hi.x-lo.x),glyphHeight=max(0.1,hi.y-lo.y)
        let factor=value.count==1 ? min(w/glyphWidth,h/glyphHeight):w/glyphWidth
        n.scale=SCNVector3(factor,value.count==1 ? factor:h/glyphHeight,0.8)
        n.eulerAngles=SCNVector3(0,back ? CGFloat.pi:0,angle)
        return n
    }
    func topMark(_ part:S9Part,_ name:String,_ x:CGFloat,_ y:CGFloat,_ z:CGFloat,
                 _ w:CGFloat,_ h:CGFloat,_ angle:CGFloat=0,_ color:Int=0x202024) {
        let n=printMark(part,name,color,x,y,z,w,h)
        // 从机背一侧阅读顶板，铭文基线指向相机左端。
        n.simdOrientation=simd_quatf(angle:-Float.pi/2,axis:[1,0,0])*simd_quatf(angle:Float(.pi+angle),axis:[0,0,1])
    }
    func screw(_ part:S9Part,_ x:CGFloat,_ y:CGFloat,_ z:CGFloat,_ r:CGFloat=4.6) {
        tube(part,0x141414,x,y,z,r,0.6)
        tube(part,0x989897,x,y,z+0.33,r*0.84,0.42)
        for a:CGFloat in [0.24,1.81] {
            let cross=SCNBox(width:r*1.1,height:r*0.24,length:0.2,chamferRadius:0.09)
            node(part,cross,metal(0x19191c),x,y,z+0.6).eulerAngles.z=a
        }
    }
    // 滚花由交错三角面组成，斜面法线保留每颗金属齿顶的亮暗变化。
    func knurl(x:CGFloat,y:CGFloat,z:CGFloat,r:CGFloat) {
        var vertices=[SCNVector3](),normals=[SCNVector3](),indices=[Int32]()
        func point(_ a:CGFloat,_ h:CGFloat,_ delta:CGFloat=0)->SIMD3<Float> {
            SIMD3(Float((r+delta)*sin(a)),Float(h),Float((r+delta)*cos(a)))
        }
        let step=2*CGFloat.pi/58
        for row in 0..<2 {
            let h=CGFloat(row)*3.7-3.7
            for i in 0..<58 {
                let a=(CGFloat(i)+CGFloat(row)*0.5)*step
                let base=[point(a,h),point(a+step,h),point(a+step,h+3.7),point(a,h+3.7)]
                let tip=point(a+step*0.5,h+1.85,1.03)
                for k in 0..<4 {
                    let first=base[k],second=base[(k+1)%4]
                    let normal=SCNVector3(simd_normalize(simd_cross(second-first,tip-first)))
                    for pt in [first,second,tip] {
                        indices.append(Int32(vertices.count))
                        vertices.append(SCNVector3(pt));normals.append(normal)
                    }
                }
            }
        }
        let mesh=SCNGeometry(sources:[SCNGeometrySource(vertices:vertices),SCNGeometrySource(normals:normals)],
                            elements:[SCNGeometryElement(indices:indices,primitiveType:.triangles)])
        node(.mode,mesh,metal(0x9a9a9a),x,y,z)
    }
    // 在卡口内侧留下断开的锁止槽。各段共享同一截面。
    func arc(_ part:S9Part,_ tint:Int,_ r:CGFloat,_ width:CGFloat,_ a:CGFloat,_ b:CGFloat,_ z:CGFloat) {
        let path=NSBezierPath()
        path.appendArc(withCenter:.zero,radius:r,startAngle:a,endAngle:b)
        path.appendArc(withCenter:.zero,radius:r-width,startAngle:b,endAngle:a,clockwise:true)
        path.close()
        path.flatness=0.08
        let shape=SCNShape(path:path,extrusionDepth:1.4)
        shape.chamferRadius=0.22
        node(part,shape,metal(tint),47,1,z)
    }
    func body() {
        panel(.chassis,metal(0x151517),0,-18,0,396,96,199,19,true,2.8)
        panel(.chassis,leather,0,-15,0,398,97,189,20,true,1.1)
        panel(.chassis,metal(0x171719),0,-113,0,397,97,10,20,true,2.3)
        for sign:CGFloat in [-1,1] {
            block(.chassis,0x171719,sign*194,-17,-37,13,181,36,6)
            for h:CGFloat in [-39,32] {
                block(.chassis,0x060609,sign*200,h,-36,2,68,25,0.9)
                block(.chassis,0x222225,sign*200.8,h,-36,2,65,22,0.9)
            }
        }
        mountAndSensor()
        panel(.chassis,metal(0x29292b),-132,-118.1,0,106,73,1.9,8,true)
        block(.chassis,0x111112,-114,-119.5,-6,29,2,10,1)
        tube(.chassis,0x8c8d90,47,-119,1,11,2,6,0)
        tube(.chassis,0x08080a,47,-119,1,5.8,2,0,0)
    }
    func mountAndSensor() {
        let first=groups[.chassis]!.childNodes.count
        // 感光元件、滤镜框、弹簧触点、卡口环与紧固件。
        tube(.chassis,0x151517,47,1,49,112,12)
        tube(.chassis,0x0b0b0e,47,1,55,99,2)
        tube(.chassis,0x252528,47,1,56.2,86,1.3)
        panel(.chassis,metal(0x101013),47,1,57,125,87,2,3)
        panel(.chassis,metal(0x25202d),47,1,58.1,117,80,1,1)
        panel(.chassis,sensor,47,1,58.9,113,75,1,0.6)
        arc(.chassis,0x0a0a0d,72,12,59,121,57.05)
        arc(.chassis,0x343435,71,9,60,120,57.95)
        for i in -5...5 {
            let a=CGFloat(i)*0.102
            tube(.chassis,0xd0b282,47+66*sin(a),1+66*cos(a),59,1.46,1.6)
        }
        tube(.chassis,0x111113,-60,-76,50.5,24,10)
        tube(.chassis,0x28282b,-60,-76,55.9,21.5,2)
        tube(.chassis,0x0c0c0d,-60,-76,57,15.3,2)
        tube(.chassis,0x242425,-60,-76,59,13.8,5)
        tube(.mount,0x19191b,47,1,61,109,11,83)
        tube(.mount,0x757577,47,1,65,101.4,5,82)
        let polished=SCNTube(innerRadius:82,outerRadius:99,height:2.2)
        polished.radialSegmentCount=192
        node(.mount,polished,S9Finish.bayonet.make(.lightGray),47,1,67.5).eulerAngles.x = .pi/2
        tube(.mount,0x3d3d3e,47,1,68.75,98.2,0.35,97.55)
        tube(.mount,0x464648,47,1,68.75,84.9,0.35,84)
        for angle:CGFloat in [0,120,240] {
            arc(.mount,0x706f6d,83.5,5,angle-17,angle+29,65.75)
            arc(.mount,0xbab8b3,82.2,3.2,angle-16,angle+28,66.52)
        }
        tube(.mount,0x111112,-21,-56,68.85,4.27,0.46)
        tube(.mount,0xc3bdb4,-21,-56,69.05,3.75,0.4)
        tube(.mount,0x818180,47,1,68.7,85,0.5,83)
        for i in 0..<6 {
            let a=CGFloat(i)*CGFloat.pi/3+0.19
            screw(.mount,47+90*cos(a),1+90*sin(a),68.9)
        }
        tube(.mount,0xb52324,-21,-56,69,3.2,1)
        for n in groups[.chassis]!.childNodes.dropFirst(first) {n.position.x+=kit.body.mountShift}
    }
    func deck() {
        panel(.cover,metal(0x101014),0,79,0,397,96,2,20,true)
        panel(.cover,metal(0xc2c1bf),0,96,0,398,97,34,20,true,1.1)
        panel(.cover,metal(0xc8c7c6),51.5,114.5,0,295,96.8,6,19,true,1.8)
        printMark(.cover,"LUMIX",0x1c1c1d,-102,94.5,48.57,70,13.6)
        for (x,r):(CGFloat,CGFloat) in [(146,8.2),(161,3.4)] {
            tube(.cover,0x585858,x,99,48.8,r+0.7,0.8)
            tube(.cover,0x17171a,x,99,49.5,r,1.2)
            tube(.cover,0x333339,x,99,50.2,r*0.57,1.1)
            tube(.cover,0x878790,x-r*0.2,99+r*0.28,50.9,r*0.18,0.5)
        }
        for sign:CGFloat in [-1,1] {
            let strap=NSBezierPath(roundedRect:NSRect(x:-12,y:-22,width:24,height:44),xRadius:9,yRadius:10)
            let hole=NSBezierPath(roundedRect:NSRect(x:-9,y:-16,width:15,height:32),xRadius:5,yRadius:5)
            strap.append(hole.reversed)
            let eye=SCNShape(path:strap,extrusionDepth:4.8)
            eye.chamferRadius=1.1
            let n=node(.cover,eye,metal(0xa4a5a6),sign*202,89,10)
            n.eulerAngles=SCNVector3(-CGFloat.pi/2,sign>0 ? 0:CGFloat.pi,0)
        }
        for x:CGFloat in [22,72]{panel(.cover,metal(0x101013),x,117.5,32.4,11,3.1,0.8,1.4,true)}
        panel(.shoe,metal(0x19191a),47,118.5,-20.8,67,56,3,2.4,true)
        block(.shoe,0x949595,47,120.5,-21,63,2,52,0.8)
        block(.shoe,0x4a4b4e,47,121.7,-21,33,0.9,48,0.4)
        panel(.shoe,metal(0x666666),47,122.38,-24,22,36,0.74,6,true)
        panel(.shoe,metal(0xa7a6a3),47,122.83,-24,19,33,0.53,5,true)
        tube(.shoe,0x1a1b1d,47,122.5,0,3,0.8,0,0)
        for x:CGFloat in [17,77] {
            block(.shoe,0xb2b2b2,x,122,-21,4,7,52,1.2)
            block(.shoe,0xbababb,x+(x<47 ? 5:-5),125,-21,14,2.4,52,0.8)
        }
        for (key,x,z,r):(S9Part,CGFloat,CGFloat,CGFloat) in [(.mode,-65,-14,31.5),(.shutter,-136,18,26)] {
            tube(.cover,0x26262a,x,x == -65 ? 118:114,z,r+2,2,0,0)
            tube(key,0x555558,x,115.6,z,r,2.2,0,0)
            tube(key,0x999a9c,x,120,z,r,9,0,0)
            tube(key,0xd5d5d5,x,124.2,z,r-0.3,1.3,0,0)
            let cap=SCNCylinder(radius:r-1.1,height:0.72)
            cap.radialSegmentCount=128
            node(key,cap,turned,x,124.96,z)
            if key == .mode {
                knurl(x:x,y:120.4,z:z,r:r+0.02)
                continue
            }
            for i in 0..<60 {
                let a=CGFloat(i)*CGFloat.pi/30
                let ridge=SCNBox(width:1.65,height:7.5,length:1.7,chamferRadius:0.53)
                node(key,ridge,metal(0xb8b7b6),x+r*sin(a),120,z+r*cos(a)).eulerAngles.y=a
            }
        }
        for (i,label) in ["P","A","S","M","S&Q","C1","C2","C3","iA"].enumerated() {
            let a=CGFloat(i)*CGFloat.pi*2/9
            topMark(.mode,label,-65+22*cos(a),125.35,-14+22*sin(a),CGFloat(label.count)*4.6,6.2,CGFloat.pi/2-a)
        }
        for (r,y,c):(CGFloat,CGFloat,Int) in [(17.4,125.3,0x3a3a3c),(14.6,126.1,0x969698),(13.4,126.6,0xbcbdbd)] {
            tube(.shutter,c,-136,y,18,r,1.2,0,0)
        }
        let release=SCNCylinder(radius:13.1,height:0.55)
        release.radialSegmentCount=96
        node(.shutter,release,turned,-136,127.2,18)
        block(.cover,0x353537,-98,116,-26,18,6,11,2)
        for (str,z):(String,CGFloat) in [("ON",-26),("OFF",-41)] {topMark(.cover,str,-118,113.15,z,12,5)}
        tube(.cover,0x3b3b3d,-136,113.4,-30,11,2,0,0)
        tube(.cover,0xb3b3b4,-136,115,-30,9.5,2,0,0)
        topMark(.cover,"±",-136,116.1,-30,7,8)
        tube(.cover,0x4c4c4c,-168,113.8,-22,13.7,2.3,0,0)
        tube(.cover,0x19191c,-168,115,-22,11.9,2.1,0,0)
        tube(.cover,0x801517,-168,116.1,-22,10.8,1.9,0,0)
        let record=SCNSphere(radius:10.5)
        record.segmentCount=72
        node(.cover,record,metal(0xc11d22),-168,117.01,-22).scale.y=0.16
    }
    func rear() {
        panel(.rear,metal(0x151517),0,-8,-54,394,216,17,8,false,3)
        panel(.rear,metal(0x1d1d1f),0,75,-62,392,47,7,5,false,2)
        panel(.rear,metal(0x222225),-145,-32,-62,100,166,9,7,false,2.7)
        panel(.rear,metal(0x141416),-147,75,-67,93,43,12,8,false,3)
        panel(.rear,grip,-139,75,-73.3,66,38,1.6,4)
        printMark(.rear,"S9",0xd2d2d0,162,75,-65.8,16,7.9,back:true)
        for y:CGFloat in [72,78] {panel(.rear,metal(0x060609),98,y,-65.7,14,2.1,0.6,1)}
        for (x,y,label,w):(CGFloat,CGFloat,String,CGFloat) in [(-37,75,"LUT",12),(-79,75,"AFON",16),(-124,12,"Q",7.5),(-159,12,"▶",6.6),(-124,-83,"↩",9),(-159,-83,"DISP.",13)] {
            let r:CGFloat=y==75 ? 14.1:12
            tube(.rear,0x0b0b0c,x,y,-67,r,4)
            tube(.rear,0x343436,x,y,-69.1,10.7,1)
            tube(.rear,0x222224,x,y,-70,10,2.3)
            let bezel=SCNTorus(ringRadius:9.85,pipeRadius:0.33)
            bezel.ringSegmentCount=72;bezel.pipeSegmentCount=8
            node(.rear,bezel,metal(0x39393b),x,y,-70.96).eulerAngles.x = .pi/2
            printMark(.rear,label,0xe0e0df,x,y,-71.23,w,label=="Q" ? 8:5.2,back:true)
        }
        let x:CGFloat = -141,y:CGFloat = -36
        tube(.rear,0x0e0e10,x,y,-67,30,4)
        tube(.rear,0x29292c,x,y,-69,28.5,3)
        tube(.rear,0x131314,x,y,-70.2,22,1.5)
        tube(.rear,0x222224,x,y,-71.2,21,1.3)
        for i in 0..<24 {
            let a=CGFloat(i)*CGFloat.pi/12
            let ridge=SCNBox(width:1.7,height:4.9,length:1.6,chamferRadius:0.76)
            node(.rear,ridge,metal(0x3a3a3c),x+25*sin(a),y+25*cos(a),-71).eulerAngles.z = -a
        }
        tube(.rear,0x111114,x,y,-72,10.6,1)
        tube(.rear,0x242426,x,y,-73.2,9.5,2)
        for (dx,dy,str,w):(CGFloat,CGFloat,String,CGFloat) in [(0,15.5,"ISO",9),(-15,0,"WB",8),(15,0,"▦",6),(0,-15,"◷",6)] {
            printMark(.rear,str,0xd1d1d1,x+dx,y+dy,-71.96,w,4.8,back:true)
        }
        printMark(.rear,"MENU",0xd1d1d1,x,y+2.7,-74.31,12,3.7,back:true)
        printMark(.rear,"/SET",0xd1d1d1,x,y-2.5,-74.31,10,3.7,back:true)
        tube(.rear,0x717363,x,-101,-66.9,2,1)
        block(.rear,0x18181a,179,-32,-67,28,166,16,6)
        for yy:CGFloat in [-54,0] {block(.rear,0x0a0a0b,180,yy,-74.7,24,1.1,1,0.45)}
        screenAssembly()
    }
    func screenAssembly() {
        panel(.lcd,metal(0x101012),36,-32,-70,261,169,13.8,7,false,2)
        // 玻璃盖板与软垫之间留出一圈密封唇，在侧视时能看见台阶。
        panel(.lcd,metal(0x292a2d),32,-32,-76.89,244,166.4,1.05,6.5)
        panel(.lcd,metal(0x040406),32,-32,-77,242,165,1.8,6)
        panel(.lcd,metal(0x36373a),36,-32,-77.86,210,141,0.37,2.2)
        panel(.lcd,metal(0x212226),36,-32,-77.9,209,140,0.43,1.8)
        panel(.lcd,display,36,-32,-78.17,207,138,0.65,1)
        screenContent.lightingModel = .constant
        screenContent.diffuse.contents=NSColor.black
        screenContent.diffuse.mipFilter = .linear
        screenContent.diffuse.maxAnisotropy=12
        screenContent.shaderModifiers=[.fragment:"""
        #pragma body
        float3 n=normalize(_surface.normal);
        float grazing=pow(1.0-saturate(dot(n,normalize(_surface.view))),4.0);
        float light=smoothstep(-0.18,0.88,n.x+_surface.diffuseTexcoord.x*0.5-_surface.diffuseTexcoord.y*0.32);
        _output.color.rgb=_surface.diffuse.rgb*(0.97-0.24*grazing)+float3(0.004,0.006,0.009)*light+0.084*grazing;
        """]
        pixels.cornerRadius=0.9
        screenNode=node(.lcd,pixels,screenContent,36,-32,-78.64)
        screenNode.eulerAngles.y = .pi
        screenNode.isHidden=true
    }
    // 回转面由轴向截面和圆周采样联合生成。两圈滚花交替升降半径，保留真实齿顶与齿谷。
    func sleeve(_ part:S9Part,_ z:CGFloat,_ end:CGFloat,_ radius:CGFloat,_ teeth:Int,_ tint:Int) {
        var vertices=[SCNVector3](),normals=[SCNVector3](),indices=[Int32]()
        let count=teeth>0 ? teeth*4:256
        let profile:[(CGFloat,CGFloat,CGFloat)]=[(z,radius-1.8,-1.2),(z+0.65,radius-0.5,-0.6),(z+1.3,radius,0),(end-1.3,radius,0),(end-0.65,radius-0.5,0.6),(end,radius-1.8,1.2)]
        for i in 0...count {
            let a=CGFloat(i)*2*CGFloat.pi/CGFloat(count)
            let t=teeth>0 ? [0.0,0.42,0.93,0.42][i%4]:0
            let slope=teeth>0 ? [0.0,0.51,0.0,-0.51][i%4]:0
            for (j,(depth,rad,dz)) in profile.enumerated() {
                let r=rad-CGFloat(t)
                let b=a+CGFloat(slope)
                vertices.append(SCNVector3(cos(a)*r,sin(a)*r,depth))
                normals.append(SCNVector3(cos(b),sin(b),dz))
                if j>0 && i>0 {
                    let d=Int32(vertices.count-1),c=d-Int32(profile.count)
                    indices += [c-1,d-1,d,c-1,d,c]
                }
            }
        }
        let mesh=SCNGeometry(sources:[SCNGeometrySource(vertices:vertices),SCNGeometrySource(normals:normals)],
                             elements:[SCNGeometryElement(indices:indices,primitiveType:.triangles)])
        node(part,mesh,metal(tint),47,1,0)
        tube(part,0x28282b,47,1,(z+end)/2,radius-2.4,end-z,72)
    }
    func optics() {
        tube(.barrel,0x18191c,47,1,71.7,96,8,73)
        tube(.barrel,0x9b9a96,47,1,69.9,93,2.1,81)
        tube(.barrel,0x131315,47,1,70,81,3,50)
        tube(.barrel,0x242428,47,1,72,50,3,37)
        tube(.barrel,0x060609,47,1,73,37,3)
        let rearOptic=SCNSphere(radius:26)
        rearOptic.segmentCount=80
        node(.barrel,rearOptic,S9Finish.pupil.make(.black),47,1,73).scale.z=0.1
        if kit.lens == .pancake {pancakeLens();return}
        for index in -5...5 {
            let a=CGFloat(index)*0.09
            let pad=SCNBox(width:3.6,height:7.6,length:0.5,chamferRadius:0.2)
            node(.barrel,pad,metal(0xc5a25f),47+65*sin(a),1+65*cos(a),68.24).eulerAngles.z = -a
        }
        for i in 0..<4 {
            let a=CGFloat(i)*CGFloat.pi/2+0.62
            tube(.barrel,0x373638,47+87*cos(a),1+87*sin(a),68.7,2.9,0.7)
        }
        if kit.lens != .compact {blackLens();return}
        sleeve(.barrel,75,116.7,103,0,0xaaaaa9)
        sleeve(.zoom,117,137.2,104.5,136,0xb3b3b2)
        sleeve(.zoom,137.3,147.8,103.3,0,0xb4b3b3)
        sleeve(.focus,148,177.5,104.6,176,0xa9a9a8)
        sleeve(.glass,178.1,200,102,0,0xb1b1ae)
        // 镜身标牌与焦段数字贴合圆柱切平面。
        @discardableResult func marking(_ str:String,_ angle:CGFloat,_ depth:CGFloat,_ w:CGFloat,_ h:CGFloat,_ tint:Int=0x252526)->SCNNode {
            let n=printMark(.barrel,str,tint,47-sin(angle)*103.4,1+cos(angle)*103.4,depth,w,h)
            n.simdOrientation=simd_quatf(angle:Float(angle),axis:[0,0,1])*simd_quatf(angle:-Float.pi/2,axis:[1,0,0])*simd_quatf(angle:Float.pi,axis:[0,0,1])
            return n
        }
        for (i,c) in "18–40".enumerated() {
            marking(String(c),-0.71+CGFloat(i)*0.069,98,5.7,10)
        }
        for (i,c) in "0.15m/0.49ft-∞".enumerated() {
            marking(String(c),-0.78+CGFloat(i)*0.036,86,c=="." ? 0.85:3.1,4.6)
        }
        for (i,c) in ["18","20","24","28","35","40"].enumerated() {
            let a = -CGFloat(i)*0.18
            let n=marking(c,a,142,8.1,5.9)
            groups[.zoom]!.addChildNode(n)
        }
        block(.barrel,0x29292b,47,104.2,99,1.4,0.5,24,0.2)
        marking("•",0,113,3.7,3.7)
        let badge=SCNBox(width:22,height:1.5,length:15,chamferRadius:0.65)
        node(.barrel,badge,metal(0x48484a),47-103*sin(0.51),1+103*cos(0.51),95).eulerAngles.z=0.51
        marking("S",0.51,95,13,10,0xe8e8e8).position.y += 1.1
        frontRing("S 1:4.5-6.3 / 18-40mm Ø62")
    }
    func frontRing(_ label:String) {
        // 镜头压圈、铭文与凹入的消光螺纹。
        tube(.glass,0x141415,47,1,199,100.9,4.2,94)
        tube(.glass,0x080809,47,1,198.6,94,4.8,90)
        tube(.glass,0x222224,47,1,198.6,90,3,69.7)
        tube(.glass,0x48484a,47,1,200,91,0.65,89)
        tube(.glass,0x313135,47,1,201,100,0.4,98)
        tube(.glass,0x18181b,47,1,200.2,87,0.6,85)
        tube(.glass,0x0b0b0e,47,1,190,70,8,54)
        for i in 0..<7 {
            let r=CGFloat(70-i*2)
            let z=199.6-CGFloat(i)*0.85
            tube(.glass,0x111113,47,1,z-0.9,r,2,r-2.15)
            tube(.glass,0x28282a,47,1,z+0.14,r-0.5,0.38,r-1.1)
        }
        // 压圈外缘与内螺纹的车削亮边。随前镜组一起移动。
        for (r,z) in [(99.9,201.13),(93.1,200.73),(90.3,200.24),(69.9,199.98)] {
            let bead=SCNTorus(ringRadius:r,pipeRadius:0.22)
            bead.ringSegmentCount=192;bead.pipeSegmentCount=8
            node(.glass,bead,metal(0x414144),47,1,z).eulerAngles.x = .pi/2
        }
        // 按字面宽度而非固定角度排版，窄字母和标点保持实际字宽。
        func inscription(_ line:String,_ upper:Bool) {
            let height:CGFloat=upper ? 6.7:5.7
            let widths=line.map { c -> CGFloat in
                if "I.:".contains(c) {return 1.25}
                if c==" " {return 1.9}
                if "Mm".contains(c) {return upper ? 6.4:5.9}
                if "1/".contains(c) {return 2.55}
                return upper ? 5.35:4.1
            }
            let space:CGFloat=upper ? 1.15:0.85
            var cursor = -(widths.reduce(0,+)+space*CGFloat(widths.count-1))/2
            for (i,c) in line.enumerated() {
                let a=(cursor+widths[i]/2)/79
                cursor+=widths[i]+space
                if c==" " {continue}
                let radial:CGFloat=c=="." ? 81.15:79
                let h:CGFloat=c=="." ? 1.1:c=="-" ? 1.15:c==":" ? 4:c=="m" ? 4.3:height
                printMark(.glass,String(c),0x9c9d9e,47+radial*sin(a),1+(upper ? radial:-radial)*cos(a),200.3,
                          widths[i],h,angle:upper ? -a:a)
            }
        }
        inscription("LUMIX",true)
        inscription(label,false)
        opticalStack()
    }
}

extension S9Assembly {
    // 用球面的截面构造光学表面，曲率与口径分别控制。内外表面反射方向不同。
    func opticalSurface(_ finish:S9Finish, radius:CGFloat, curvature:CGFloat, z:CGFloat, order:Int) {
        let sides=144, rings=24
        var vertices=[SCNVector3](),normals=[SCNVector3](),indices=[Int32]()
        let sign:CGFloat=curvature>0 ? 1:-1
        for j in 0...rings {
            let r=radius*CGFloat(j)/CGFloat(rings)
            let height=sqrt(curvature*curvature-r*r)
            for i in 0...sides {
                let a=CGFloat(i)*2*CGFloat.pi/CGFloat(sides)
                let x=r*cos(a),y=r*sin(a)
                vertices.append(SCNVector3(x,y,height*sign-curvature))
                normals.append(SCNVector3(x/curvature,y/curvature,height/abs(curvature)))
                if i>0 && j>0 {
                    let b=Int32(vertices.count-1),a=b-Int32(sides+1)
                    indices += [a-1,b-1,b,a-1,b,a]
                }
            }
        }
        let mesh=SCNGeometry(sources:[SCNGeometrySource(vertices:vertices),SCNGeometrySource(normals:normals)],
                             elements:[SCNGeometryElement(indices:indices,primitiveType:.triangles)])
        let glass=node(.glass,mesh,finish.make(.black),47,1,z)
        glass.renderingOrder=order
        if finish == .innerGlass {mechanics.internalLens=glass}
    }

    func opticalStack() {
        // 每个环位于不同深度。斜视时前层自然遮住远端的光圈和镜组。
        tube(.glass,0x08080a,47,1,178,70.2,23.8,54)
        tube(.glass,0x0c0d11,47,1,175,54.2,14,43)
        let fast=kit.lens == .standard
        let wide=kit.lens == .zoom
        tube(.glass,0x07070a,47,1,170,43,11,fast ? 36:31)
        tube(.glass,0x0d0e13,47,1,166,fast ? 36:31,9,fast ? 29:16.5)
        for (i,r) in [53.6,51,46,42.8,39,33.4,29].enumerated() {
            if fast && r<36 {continue}
            let z=186-CGFloat(i)*2.5
            tube(.glass,0x0a0b10,47,1,z-0.78,r+1.45,1.5,r-1.55)
            tube(.glass,0x20212a,47,1,z,r,0.33,r-0.53)
        }
        // 压圈内沿的双级倒角，细边接住转动中的掠射光。
        for (radius,depth) in [(54.3,189.75),(53.8,188.7),(42.6,179.3)] {
            let lip=SCNTorus(ringRadius:radius,pipeRadius:0.32)
            lip.ringSegmentCount=144;lip.pipeSegmentCount=8
            let edge=node(.glass,lip,S9Finish.anodized.make(NSColor(white:0.14,alpha:1)),47,1,depth)
            edge.eulerAngles.x=CGFloat.pi/2
        }
        let bladeCount=kit.lens == .standard ? 9:7
        for i in 0..<bladeCount {
            let a=CGFloat(i)*2*CGFloat.pi/CGFloat(bladeCount)
            let blade=NSBezierPath()
            blade.move(to:CGPoint(x:15.5,y:-7.6))
            blade.curve(to:CGPoint(x:15.5,y:7.6),controlPoint1:CGPoint(x:16.1,y:-2.5),controlPoint2:CGPoint(x:16.1,y:2.5))
            blade.line(to:CGPoint(x:27,y:28))
            blade.line(to:CGPoint(x:36,y:-9))
            blade.close()
            let piece=SCNShape(path:blade,extrusionDepth:0.33)
            piece.chamferRadius=0.12
            let leaf=node(.glass,piece,metal(i%2==0 ? 0x171721:0x12131a),47,1,170.5+CGFloat(i)*0.06)
            if fast {leaf.position=SCNVector3(47+12*cos(a),1+12*sin(a),leaf.position.z);leaf.scale.y=1.52}
            leaf.eulerAngles.z=a
            mechanics.addBlade(leaf,angle:a)
        }
        tube(.glass,0x060609,47,1,160,44,4)
        let core=SCNSphere(radius:17)
        core.segmentCount=96
        let pupil=node(.glass,core,S9Finish.pupil.make(.black),47,1,164)
        pupil.scale=SCNVector3(fast ? 1.71:1,fast ? 1.71:1,0.18)
        opticalSurface(.innerGlass,radius:41,curvature:fast ? -112:wide ? -81:-95,z:176.5,order:10)
        opticalSurface(.outerGlass,radius:55.5,curvature:fast ? 176:wide ? 132:157,z:198.9,order:11)
    }
}
