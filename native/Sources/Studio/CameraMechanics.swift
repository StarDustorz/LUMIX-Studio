import SceneKit
import AppKit

// 所有活动件位于分解组内。滚动、按压不会重写分解时的定位，也不重建网格。
final class CameraMechanics {
    weak var internalLens:SCNNode?
    weak var switchNode:SCNNode?
    private weak var screen:SCNNode?
    private var blades:[(SCNNode,CGFloat,SCNVector3)]=[]
    private var dial=SCNNode(),release=SCNNode(),focus=SCNNode(),zoom=SCNNode(),front=SCNNode()
    private let sleeve=SCNNode()
    private var lens=CameraLens.compact
    private var restDepth:CGFloat=0
    private var split:CGFloat=0
    private(set) var mode:CGFloat=0
    private(set) var focusAngle:CGFloat=0
    private(set) var magnification:CGFloat=0
    private(set) var manual=false
    private(set) var pressed=false
    var travel:CGFloat {magnification*(lens == .compact ? 26:37)*(1-split)}

    func addBlade(_ node:SCNNode,angle:CGFloat) {blades.append((node,angle,node.position))}
    func install(_ rig:S9Assembly) {
        lens=rig.kit.lens
        screen=rig.screenNode
        let large=rig.kit.body == .s5
        let x=47+rig.kit.body.mountShift
        let axis=SCNVector3(x,1,0)
        func mount(_ pivot:SCNNode,_ key:S9Part,_ at:SCNVector3,include:(SCNNode)->Bool={_ in true}) {
            guard let parent=rig.groups[key] else {return}
            pivot.position=at
            for child in parent.childNodes where include(child) {
                child.simdPosition -= pivot.simdPosition
                pivot.addChildNode(child)
            }
            parent.addChildNode(pivot)
        }
        mount(dial,.mode,large ? SCNVector3(-48,0,-10):SCNVector3(-65,0,-14))
        mount(release,.shutter,SCNVector3Zero){$0.position.y >= (large ? 128:125)}
        mount(focus,.focus,axis)
        mount(front,.glass,axis)
        mount(zoom,.zoom,axis)
        // 镜组归一化、S5 光轴偏移及重挂父节点完成后，才有最终的局部坐标。
        blades=blades.map{($0.0,$0.1,$0.0.position)}
        restDepth=internalLens?.position.z ?? 0
        // 紧缩时内筒藏在变焦环里，拉出时始终留出重叠的接合面。
        if lens.isZoom {
            let radius:CGFloat=lens == .compact ? 97:113
            let mesh=SCNTube(innerRadius:radius-6,outerRadius:radius,height:44)
            mesh.radialSegmentCount=144
            sleeve.geometry=mesh
            mesh.firstMaterial=rig.metal(0x17181b)
            sleeve.eulerAngles.x = .pi/2
            sleeve.position=SCNVector3(0,0,(lens == .compact ? 146:251)-19)
            focus.addChildNode(sleeve)
            sleeve.isHidden=true
        }
    }
    func separation(_ value:CGFloat) {
        guard split != value else {return}
        split=value
        extendLens()
    }
    private func extendLens() {
        front.position.z=travel
        focus.position.z=travel
        sleeve.isHidden=travel<0.1
    }
    func setZoom(_ value:CGFloat) {
        guard lens.isZoom else {return}
        magnification=min(1,max(0,value))
        zoom.eulerAngles.z=magnification*(lens == .compact ? 0.90:1.20)
        extendLens()
    }
    func setFocus(_ radians:CGFloat) {
        focusAngle=radians
        focus.eulerAngles.z=radians
        internalLens?.position.z=restDepth+3.1*sin(radians)
    }
    func turn(_ angle:CGFloat) {
        mode=angle
        dial.eulerAngles.y=angle
    }
    func setManual(_ enabled:Bool) {
        manual=enabled && switchNode != nil
        switchNode?.position.z=manual ? 133:145
    }
    func press(_ active:Bool) {
        pressed=active
        release.position.y=active ? -1.65:0
        screen?.opacity=active ? 0.045:1
        if lens == .pancake {return}
        for (node,a,rest) in blades {
            let d:CGFloat=active ? (lens == .standard ? 16:8):0
            node.position=SCNVector3(rest.x-d*cos(a),rest.y-d*sin(a),rest.z)
            node.eulerAngles.z=a+(active ? 0.12:0)
        }
    }
    func reset() {
        press(false);setManual(false);turn(0);setFocus(0);setZoom(0)
    }
}

extension S9Assembly {
    func finishingHardware() {
        let large=kit.body == .s5
        let floor:CGFloat=large ? -123:-118
        let axis=47+kit.body.mountShift
        let z:CGFloat=large ? -4:1
        // 底板的沉头螺钉、三脚架衬圈、舱门锁和防滑条。
        for (x,y) in [(CGFloat(-85),CGFloat(26)),(-85,-30),(169,-29),(169,26),(12,-30),(12,26)] {
            tube(.chassis,0x08080a,x,floor,y,4.3,1.0,0,0)
            tube(.chassis,0x333437,x,floor-0.45,y,3.2,0.6,0,0)
            for angle:CGFloat in [0,.pi/2] {
                let slot=SCNBox(width:4.6,height:0.4,length:1.08,chamferRadius:0.13)
                node(.chassis,slot,metal(0x080809),x,floor-0.74,y).eulerAngles.y=angle+x*0.18
            }
        }
        for j in 0..<3 {
            let edge=SCNTorus(ringRadius:6.4+CGFloat(j)*1.35,pipeRadius:0.29)
            edge.ringSegmentCount=64
            node(.chassis,edge,metal(0x696969),axis,floor-(large ? 0.9:2),z)
        }
        for i in -3...3 {
            block(.chassis,0x38383b,(large ? -154:-114)+CGFloat(i)*2.7,large ? -126:-120.6,large ? 28:-6,1.45,1.3,7,0.5)
        }
        for sign:CGFloat in [-1,1] {
            for i in -2...2 {
                block(.chassis,0x0f1012,sign*(large ? 211.3:202),CGFloat(i)*3.3-48,large ? 13:-35,0.8,1.35,11,0.35)
            }
        }
        // 在转盘外的固定基准点，转盘文字随档位旋转。
        if !large {tube(.cover,0x202123,-28,113.3,-14,1.65,0.95,0,0)}
        for y:CGFloat in [-86,22] {
            tube(.lcd,0x222327,163,y,-69,4.5,35,0,0)
            for d:CGFloat in [-15,15] {tube(.lcd,0x0b0b0d,163,y+d,-69,4.6,1.3,0,0)}
        }
    }
}
