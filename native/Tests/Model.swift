import SceneKit
import AppKit

@main struct ModelProof {
    static func main() throws {
        _=NSApplication.shared
        let folder=URL(fileURLWithPath:CommandLine.arguments[1])
        let rig=S9Assembly()
        precondition(rig.groups.count==S9Part.allCases.count)
        var geometries=0
        rig.yaw.enumerateChildNodes {node,_ in
            guard let geometry=node.geometry else {return}
            geometries+=1
            for m in geometry.materials {
                for channel in [m.diffuse,m.normal,m.specular,m.emission,m.reflective,m.roughness,m.metalness,m.transparent] {
                    precondition(channel.contents == nil || channel.contents is NSColor || channel.contents is NSNumber,
                                 "三维部件不得使用外部图像")
                }
            }
        }
        for part in S9Part.allCases {
            var pose=S9Pose.exploded
            pose.selection=part
            rig.position(pose,aspect:1.6)
            precondition(rig.groups.filter{!$0.value.isHidden}.map(\.key)==[part])
        }
        for unit in S9Unit.allCases {
            for spread:CGFloat in [0,0.5,1] {
                var pose=S9Pose.assembled(unit)
                pose.spread=spread
                rig.position(pose,aspect:1.6)
                precondition(Set(rig.groups.filter{!$0.value.isHidden}.map(\.key))==Set(unit.parts))
            }
        }
        let renderer=SCNRenderer(device:MTLCreateSystemDefaultDevice(),options:nil)
        renderer.scene=rig.scene
        renderer.pointOfView=rig.lens
        let bitmap=CGContext(data:nil,width:960,height:640,bitsPerComponent:8,bytesPerRow:0,
            space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
        bitmap.setFillColor(red:0.19,green:0.72,blue:0.71,alpha:1)
        bitmap.fill(CGRect(x:0,y:0,width:960,height:640))
        bitmap.setFillColor(red:1,green:0.76,blue:0.23,alpha:1)
        bitmap.fillEllipse(in:CGRect(x:330,y:170,width:300,height:300))
        let sample=bitmap.makeImage()
        if CommandLine.arguments.contains("--movie") {
            rig.setScreen(sample,fill:true)
            try movie(renderer,rig)
            return
        }
        let size=CGSize(width:1120,height:740)
        var views:[(String,S9Pose)]=[("镜头",.assembled(.lens)),("机身",.assembled(.body)),("造型",.initial),("分解",.exploded),("顶面",S9Pose(azimuth:180,elevation:89.99)),("正面",S9Pose(azimuth:0,elevation:0)),("背面",S9Pose(azimuth:180,elevation:0)),("侧面",S9Pose(azimuth:90,elevation:6))]
        if let sample=sample {
            precondition(rig.screenNode.isHidden && rig.screenImage==nil)
            rig.setScreen(sample)
            let plane=rig.screenNode.geometry as! SCNPlane
            precondition(!rig.screenNode.isHidden && abs(plane.width/plane.height-CGFloat(sample.width)/CGFloat(sample.height))<0.0001)
            let portrait=sample.cropping(to:CGRect(x:0,y:0,width:sample.height/2,height:sample.height))!
            rig.setScreen(portrait)
            precondition(plane.width<70 && plane.height>137)
            rig.setScreen(portrait,fill:true)
            precondition(plane.width==207 && plane.height==138)
            rig.setScreen(nil)
            precondition(rig.screenImage==nil && rig.screenNode.isHidden)
            views += [("屏幕照片",S9Pose(azimuth:180,elevation:0)),("屏幕翻转",.flipped)]
        }
        for (name,pose) in views {
            if name=="屏幕照片" {rig.setScreen(sample,fill:true)}
            rig.position(pose,aspect:size.width/size.height)
            SCNTransaction.flush()
            let image=renderer.snapshot(atTime:0,with:size,antialiasingMode:.multisampling4X)
            let rep=NSBitmapImageRep(data:image.tiffRepresentation!)!
            try rep.representation(using:.png,properties:[:])!.write(to:folder.appendingPathComponent(name+".png"))
        }
        for body in CameraBody.allCases {
            for lens in CameraLens.allCases {
                let kit=CameraKit(body:body,lens:lens)
                let sampleRig=S9Assembly(kit:kit)
                precondition(Set(sampleRig.groups.keys)==Set(kit.parts))
                precondition((sampleRig.groups[.zoom] != nil)==lens.isZoom)
                sampleRig.yaw.enumerateChildNodes {node,_ in
                    for material in node.geometry?.materials ?? [] {
                        precondition(material.diffuse.contents == nil || material.diffuse.contents is NSColor ||
                                     material.diffuse.contents is NSNumber)
                    }
                }
                let glass=sampleRig.groups[.glass]!
                var front:CGFloat=0
                glass.enumerateChildNodes {node,_ in
                    if let ring=node.geometry as? SCNTube {
                        let tip=node.convertPosition(SCNVector3(0,ring.height/2,0),to:glass)
                        front=max(front,tip.z)
                    }
                }
                precondition(abs(front-lens.front)<1,"前缘尺寸偏差 \(front) / \(lens.front)")
                let m=sampleRig.mechanics
                let start=m.internalLens?.position.z
                m.setFocus(.pi/2)
                precondition(start != nil && abs((m.internalLens?.position.z ?? 0)-start!-3.1)<0.001)
                m.turn(.pi/3)
                m.setManual(true)
                precondition(m.manual == (lens == .standard || lens == .zoom))
                m.setZoom(1.7)
                precondition(m.magnification==(lens.isZoom ? 1:0))
                let travel=m.travel
                precondition(lens.isZoom ? travel>24:travel==0)
                sampleRig.position(.exploded,aspect:1.6)
                precondition(m.travel==0)
                sampleRig.position(.initial,aspect:1.6)
                precondition(m.travel==travel)
                let before=glass.boundingBox
                m.press(true)
                let after=glass.boundingBox
                precondition(abs(before.max.z-after.max.z)<0.001 && abs(before.min.x-after.min.x)<0.001)
                precondition(sampleRig.screenNode.opacity<0.08)
                m.reset()
                precondition(m.travel==0 && m.mode==0 && m.focusAngle==0 && !m.pressed && sampleRig.screenNode.opacity==1)
                let bodyBox=sampleRig.groups[.chassis]!.boundingBox
                precondition(abs(bodyBox.max.x-bodyBox.min.x-(body == .s5 ? 419:398))<8)
                for setup in [S9Pose.initial,.exploded,.assembled(.lens),.assembled(.body),.flipped] {
                    sampleRig.position(setup,aspect:1.6)
                    let scale=sampleRig.lens.camera!.orthographicScale
                    let pivot=sampleRig.center.position
                    for degree in stride(from:0,through:360,by:15) {
                        var next=setup
                        next.azimuth=CGFloat(degree)
                        next.elevation=CGFloat(degree%180)-90
                        sampleRig.position(next,aspect:1.6)
                        precondition(abs(sampleRig.lens.camera!.orthographicScale-scale)<0.00001)
                        precondition(simd_distance(sampleRig.center.simdPosition,SIMD3<Float>(pivot))<0.0001)
                        let axis=sampleRig.center.convertPosition(SCNVector3(-pivot.x,-pivot.y,-pivot.z),to:nil)
                        precondition(hypot(axis.x,axis.y)<0.01,"轴心漂移 \(axis)")
                    }
                }
                renderer.scene=sampleRig.scene;renderer.pointOfView=sampleRig.lens
                let title=(body == .s5 ? "S5":"S9")+"-"+String(lens.rawValue.prefix(2))
                var angles:[(String,S9Pose)]=[(title,.initial)]
                if body == .s5 {angles.append((title+"镜头",.assembled(.lens)))}
                if body == .s5 && lens == .zoom {
                    sampleRig.setScreen(sample,fill:true)
                    angles += [("S5机身",.assembled(.body)),("S5正面",S9Pose(azimuth:0,elevation:0)),
                               ("S5侧面",S9Pose(azimuth:90,elevation:4)),("S5背面",S9Pose(azimuth:180,elevation:0)),
                               ("S5顶面",S9Pose(azimuth:180,elevation:90)),("S5分解",.exploded),("S5翻屏",.flipped)]
                }
                if body == .s9 && lens == .compact {
                    angles += [("底面",S9Pose(azimuth:-6,elevation:-83)),("玻璃",S9Pose(azimuth:-13,elevation:8,zoom:2.3))]
                }
                if body == .s5 && lens == .standard {
                    angles += [("快门联动",S9Pose(azimuth:0,elevation:0,zoom:2.25))]
                }
                for (name,pose) in angles {
                    m.press(name=="快门联动")
                    sampleRig.position(pose,aspect:size.width/size.height)
                    SCNTransaction.flush()
                    let image=renderer.snapshot(atTime:0,with:size,antialiasingMode:.multisampling4X)
                    let rep=NSBitmapImageRep(data:image.tiffRepresentation!)!
                    try rep.representation(using:.png,properties:[:])!.write(to:folder.appendingPathComponent(name+".png"))
                }
            }
        }
        print("通过 2 款机身 × 4 款镜头，5 种状态的 360° 旋转轴心、倍率、材质及拆分检查。默认模型 \(geometries) 个几何节点。")
    }

    // 直接输出三维渲染帧，编码器不参与模型着色或补帧。
    static func movie(_ renderer:SCNRenderer,_ rig:S9Assembly) throws {
        let size=CGSize(width:1440,height:900)
        let zoom=S9Assembly(kit:CameraKit(body:.s5,lens:.zoom))
        let pancake=S9Assembly(kit:CameraKit(body:.s9,lens:.pancake))
        let standard=S9Assembly(kit:CameraKit(body:.s5,lens:.standard))
        for camera in [zoom,pancake,standard,rig] {
            camera.scene.background.contents=NSColor(white:0.975,alpha:1)
            camera.setScreen(rig.screenImage,fill:true)
        }
        // 第一个镜头连续旋转一整圈。换装处直接切到下一台，避免插值改变硬件尺寸。
        let stops:[(Int,CGFloat,CGFloat,CGFloat,CGFloat,CGFloat)]=[
            (0,-21,13,0,0,0),(12,-21,13,0,0,0),(184,-381,13,0,0,0),
            (232,-418,18,1,0,0),(260,-438,26,1,0,0),(303,-381,13,0,0,0),
            (349,-374,9,0,1,0),(369,-375,9,0,1,0),
            (370,-21,13,0,0,0),(419,-71,12,0,0,0),(456,-18,11,0,0,1),
            (457,-18,11,0,0,1),(504,-55,16,0,0,1),(550,-21,13,0,0,0),
            (551,-21,13,0,0,0),(610,-84,12,0,0,0),(671,-180,4,0,0,0),
            (720,-195,9,0,0,-1),(769,-339,11,0,0,-1),(815,-381,13,0,0,0)]
        var active=zoom
        for i in 0...stops.last!.0 {
            if i==370 {active=pancake}
            if i==457 {active=standard}
            if i==551 {active=rig}
            if renderer.scene !== active.scene {
                renderer.scene=active.scene
                renderer.pointOfView=active.lens
            }
            try autoreleasepool {
                let j=stops.dropFirst().firstIndex{$0.0>=i}!
                let from=stops[j-1],to=stops[j]
                let f=CGFloat(i-from.0)/CGFloat(to.0-from.0)
                let k=f*f*(3-2*f)
                var pose=S9Pose(azimuth:from.1+(to.1-from.1)*k,elevation:from.2+(to.2-from.2)*k,
                                spread:from.3+(to.3-from.3)*k,hinge:from.4+(to.4-from.4)*k)
                pose.unitMix=from.5+(to.5-from.5)*k
                if i<184 || i>=551 {
                    let t=CGFloat(i<184 ? i:i-551)
                    active.mechanics.setZoom(pow(sin(.pi*min(1,t/110)),2))
                    active.mechanics.setFocus(.pi*min(1,t/105))
                    active.mechanics.turn((min(1,t/112)*4).rounded() * .pi*2/9)
                    active.mechanics.press(t>=78 && t<=83)
                }
                active.position(pose,aspect:size.width/size.height)
                SCNTransaction.flush()
                let frame=renderer.snapshot(atTime:Double(i)/30,with:size,antialiasingMode:.multisampling4X)
                guard let image=frame.cgImage(forProposedRect:nil,context:nil,hints:nil),
                      let buffer=CGContext(data:nil,width:1440,height:900,bitsPerComponent:8,bytesPerRow:5760,
                        space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)
                else {throw CocoaError(.fileWriteUnknown)}
                buffer.draw(image,in:CGRect(origin:.zero,size:size))
                try FileHandle.standardOutput.write(contentsOf:Data(bytesNoCopy:buffer.data!,count:5760*900,deallocator:.none))
            }
        }
    }
}
