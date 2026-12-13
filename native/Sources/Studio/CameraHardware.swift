import AppKit
import SceneKit

// 初代 DC-S5。宽 419、高 307，手柄前沿至眼罩 259。共用 L 卡口与翻转屏的机械坐标。
extension S9Assembly {
    func s5Body() {
        panel(.chassis,metal(0x16171a),0,-16,-6,418,109,212,17,true,3)
        panel(.chassis,leather,0,-14,-5,419,109,205,18,true,1.8)
        panel(.chassis,metal(0x111215),0,-118,-6,418,109,10,16,true,1.7)
        // 手柄由多层横截面放样。食指下方收窄，向下逐渐过渡到掌托。
        let levels:[(CGFloat,CGFloat,CGFloat,CGFloat)]=[
            (-123,46,92,39),(-120,50,96,39),(-114,52,98,39),(-98,52,98,39),
            (-25,52,98,39),(21,51,94,39),(42,50,84,39),(51,50,83,40),
            (58,51,93,41),(67,52,103,43),(77,52,107,44),(85,52,106,44),
            (93,51,103,44),(103,49,89,40),(110,42,81,35)]
        let steps=96
        var vertices=[SCNVector3](),normals=[SCNVector3](),indices=[Int32]()
        func point(_ layer:Int,_ i:Int)->SIMD3<Float> {
            let (y,w,d,z)=levels[layer]
            let a=CGFloat(i)*2*CGFloat.pi/CGFloat(steps)
            func rounded(_ v:CGFloat)->CGFloat {copysign(pow(abs(v),0.74),v)}
            return SIMD3(Float(-158+w*rounded(sin(a))),Float(y),Float(z+d*rounded(cos(a))))
        }
        for j in levels.indices {
            for i in 0...steps {
                let tangent=point(j,i+1)-point(j,i-1)
                let up=point(min(j+1,levels.count-1),i)-point(max(j-1,0),i)
                vertices.append(SCNVector3(point(j,i)))
                normals.append(SCNVector3(simd_normalize(simd_cross(tangent,up))))
                if i>0 && j>0 {
                    let d=Int32(vertices.count-1),c=d-Int32(steps+1)
                    indices += [c-1,c,d,c-1,d,d-1]
                }
            }
        }
        let mesh=SCNGeometry(sources:[SCNGeometrySource(vertices:vertices),SCNGeometrySource(normals:normals)],
                             elements:[SCNGeometryElement(indices:indices,primitiveType:.triangles)])
        node(.chassis,mesh,S9Finish.gripWrap.make(.black),0,0,0)
        panel(.chassis,metal(0x17181b),-158,-119,44,102,184,10,47,true,2)
        panel(.chassis,metal(0x27282b),-158,-124,63,87,121,1.2,28,true)
        block(.chassis,0x121214,-154,-125,28,30,1.7,10,0.7)
        tube(.chassis,0x999795,58,-123.2,-4,11,1.4,6,0)
        tube(.chassis,0x07080a,58,-123.2,-4,5.9,1.5,0,0)
        for sign:CGFloat in [-1,1] {
            for (y,height):(CGFloat,CGFloat) in [(46,48),(-40,117)] {
                let h=height-(sign<0 ? 5:0)
                block(.chassis,0x0b0b0d,sign*208,y,-2,4,h,67,1.9)
                block(.chassis,0x1f2023,sign*209,y,-2,4,h-3,62,1.9)
            }
        }
        for y:CGFloat in [-66,-15,37] {
            block(.chassis,0x101013,211,y,-15,1.7,22,4,0.7)
        }
        mountAndSensor()
        tube(.chassis,0x111215,-77,40,52,16,8)
        tube(.chassis,0x252629,-77,40,58,13.4,6)
        tube(.chassis,0x111214,-77,40,61.2,10.9,1)
    }

    private func finderShell(_ tint:Int,_ at:CGFloat,_ depth:CGFloat,_ inset:CGFloat) {
        let path=NSBezierPath()
        path.move(to:CGPoint(x:-78+inset,y:83))
        path.line(to:CGPoint(x:-55+inset,y:145))
        path.line(to:CGPoint(x:-41+inset,y:168-inset))
        path.curve(to:CGPoint(x:-32,y:174-inset),controlPoint1:CGPoint(x:-39,y:172-inset),controlPoint2:CGPoint(x:-37,y:174-inset))
        path.line(to:CGPoint(x:32,y:174-inset))
        path.curve(to:CGPoint(x:41-inset,y:168-inset),controlPoint1:CGPoint(x:37,y:174-inset),controlPoint2:CGPoint(x:39,y:172-inset))
        path.line(to:CGPoint(x:55-inset,y:145))
        path.line(to:CGPoint(x:78-inset,y:83))
        path.curve(to:CGPoint(x:0,y:116),controlPoint1:CGPoint(x:55,y:105),controlPoint2:CGPoint(x:27,y:116))
        path.curve(to:CGPoint(x:-78+inset,y:83),controlPoint1:CGPoint(x:-27,y:116),controlPoint2:CGPoint(x:-55,y:105))
        path.close()
        let shape=SCNShape(path:path,extrusionDepth:depth)
        shape.chamferRadius=min(3,depth*0.25)
        node(.cover,shape,metal(tint),58,0,at)
    }

    func s5Deck() {
        panel(.cover,metal(0x1c1d21),0,96,-6,418,110,38,18,true,3.5)
        panel(.cover,metal(0x18191c),-157,96,48,104,181,33,44,true,5)
        panel(.cover,metal(0x202124),-156,107,38,100,158,17,32,true,3)
        finderShell(0x1a1b1e,-4,144,0)
        finderShell(0x101113,69,2.7,1)
        finderShell(0x1c1d20,79,18,2)
        // 取景器眉板在卡口上方内收。
        printMark(.cover,"LUMIX",0xf2f2ed,58,133,88.55,86,16)
        printMark(.cover,"S5",0xe0e0dc,169,76,50.5,25,13)
        for x:CGFloat in [38,78] {
            for i in 0..<4 {block(.cover,0x090a0c,x+CGFloat(i)*3,174.5,39,1.5,1.3,12,0.54)}
        }
        for sign:CGFloat in [-1,1] {
            block(.cover,0x25262a,sign*208,91,-8,18,22,22,5)
            tube(.cover,0xa5a6a7,sign*219,92,-8,9,12,4)
            tube(.cover,0x252628,sign*219,92,-8,6.7,12.6,4.3)
        }
        tube(.cover,0x09090c,178,99,49.7,9,3)
        tube(.cover,0x36363c,178,99,51.7,6.8,1.5)
        tube(.cover,0x9697a3,176,101,52.6,1.35,0.5)
        panel(.shoe,metal(0x121316),58,175,-5,73,62,5,4,true)
        block(.shoe,0x636365,58,178,-6,65,2.5,55,0.9)
        panel(.shoe,metal(0x17181c),58,179,-6,43,51,3,4,true)
        for x:CGFloat in [29,87] {
            block(.shoe,0x939497,x,180,-6,5,7,54,1)
            block(.shoe,0x98999c,x+(x<58 ? 5:-5),183,-6,14,2.2,54,0.65)
        }
        for x:CGFloat in [46,58,70] {tube(.shoe,0xb6975c,x,180.7,-20,2.6,1,0,0)}
        tube(.shoe,0xbfbdb9,58,181,2,4.1,1,0,0)
        func wheel(_ key:S9Part,_ x:CGFloat,_ z:CGFloat,_ r:CGFloat,_ y:CGFloat,_ labels:[String],_ red:Bool=false) {
            tube(.cover,0x0b0c0e,x,115,z,r+1.5,4,0,0)
            tube(key,red ? 0x971522:0x222326,x,y-5,z,r-1,9,0,0)
            tube(key,0x101114,x,y+4,z,r,13,0,0)
            tube(key,0x222326,x,y+11,z,r-1,2,0,0)
            tube(key,0x131417,x,y+12,z,r-3,1,0,0)
            for i in 0..<66 {
                let a=CGFloat(i)*CGFloat.pi/33
                let tooth=SCNBox(width:1.85,height:11,length:2,chamferRadius:0.48)
                node(key,tooth,metal(0x303136),x+r*sin(a),y+4,z+r*cos(a)).eulerAngles.y=a
            }
            for (i,label) in labels.enumerated() {
                let a=CGFloat(i)*CGFloat.pi*2/CGFloat(labels.count)
                topMark(key,label,x+(r-10)*cos(a),y+12.7,z+(r-10)*sin(a),CGFloat(label.count)*5.3,7.6,CGFloat.pi/2-a,0xe1e1dc)
            }
        }
        wheel(.mode,-48,-10,36,125,["P","A","S","M","S&Q","C1","C2","C3","iA"])
        wheel(.cover,158,-8,33,126,["S","I","II","4K","6K","BKT","◷"],true)
        wheel(.shutter,-145,94,30,115,[])
        wheel(.cover,-162,-45,31,110,[])
        tube(.shutter,0x07080b,-145,128,94,21,3,0,0)
        tube(.shutter,0x2b2c2f,-145,130,94,18,3,0,0)
        tube(.shutter,0x18191d,-145,132,94,16.5,1.6,0,0)
        for (x,label):(CGFloat,String) in [(-122,"WB"),(-150,"ISO"),(-178,"±")] {
            tube(.cover,0x0a0b0d,x,116,43,12,3.3,0,0)
            tube(.cover,0x242529,x,119,43,10.4,4,0,0)
            topMark(.cover,label,x,121.1,43,label=="±" ? 7:13,5.8,0,0xd4d4d4)
        }
        tube(.cover,0x101113,-128,116,-2,16.5,4,0,0)
        tube(.cover,0xae1724,-128,119,-2,13.7,4,0,0)
        tube(.cover,0xcb1821,-128,121,-2,11,1.1,0,0)
        tube(.cover,0x242529,-175,116,6,10,6,0,0)
        topMark(.cover,"✳",-175,119.2,6,6,6,0,0xcccccc)
    }

    func s5Back() {
        panel(.rear,metal(0x17181b),0,-5,-58,412,232,18,9,false,3)
        panel(.rear,grip,-155,2,-69,102,226,7,9)
        panel(.rear,grip,-148,-36,-72,98,158,7,9)
        panel(.rear,metal(0x121315),-193,18,-75,17,136,8,7)
        panel(.rear,grip,-193,22,-79,13,124,2,5)
        panel(.rear,metal(0x0c0d0f),-184,-83,-76,9,20,2,4)
        panel(.rear,metal(0x4c4d50),-184,-83,-77,4,12,1,2)
        panel(.rear,metal(0x121316),60,119,-79,121,101,28,35,false,4)
        panel(.rear,metal(0x222327),60,118,-98,118,96,27,37,false,5)
        panel(.rear,metal(0x0b0c0f),60,118,-111,99,78,4,33,false,1.7)
        panel(.rear,metal(0x17181c),60,118,-113,92,71,1.8,30)
        tube(.rear,0x050609,60,123,-114,28,3)
        tube(.rear,0x2c2d30,60,123,-115,23,1.4,20)
        let eyepiece=SCNSphere(radius:19)
        node(.rear,eyepiece,S9Finish.pupil.make(.black),60,123,-115).scale.z=0.13
        panel(.rear,metal(0x050609),60,92,-115,22,8,1.5,3)
        block(.rear,0x1c1d21,181,-31,-71,29,171,16,6)
        for y:CGFloat in [-52,-1] {block(.rear,0x0a0a0c,181,y,-79,25,1.6,1.3,0.5)}
        for (x,y,label,w):(CGFloat,CGFloat,String,CGFloat) in [(168,74,"▶",7),(132,74,"LVF",12),(-35,78,"▦",9),(-120,88,"AF ON",18),(-118,28,"Q",7),(-111,-94,"↩",9),(-151,-94,"DISP.",15)] {
            let z:CGFloat=y>50 ? -73:-77
            if x == -35 {
                tube(.rear,0x0d0e10,x,y,-72,26,12)
                tube(.rear,0x2b2c31,x,y,-78,23,3)
                block(.rear,0x2d2e32,x-17,y+16,-81,10,19,6,2.7)
            }
            let face=x == -35 ? z-8:z
            tube(.rear,0x090a0c,x,y,face+2,13.5,8)
            tube(.rear,0x292a2e,x,y,face-2,11.6,4)
            printMark(.rear,label,0xe0dfdf,x,y,face-4.3,w,label=="Q" ? 7:5.4,back:true)
        }
        tube(.rear,0x101114,-91,67,-74,17,9)
        tube(.rear,0x303135,-91,67,-81,12,9)
        for r:CGFloat in [3,6,9] {tube(.rear,0x18191c,-91,67,-86,r,1.5,r-1)}
        let x:CGFloat = -130,y:CGFloat = -36
        tube(.rear,0x0c0d0f,x,y,-76,38,4)
        tube(.rear,0x232428,x,y,-79,35,5)
        tube(.rear,0x101113,x,y,-81,28,2)
        tube(.rear,0x232428,x,y,-82,26.8,2)
        for i in 0..<40 {
            let a=CGFloat(i)*CGFloat.pi/20
            let ridge=SCNBox(width:1.7,height:5.5,length:2,chamferRadius:0.65)
            node(.rear,ridge,metal(0x404145),x+31.7*sin(a),y+31.7*cos(a),-82).eulerAngles.z = -a
        }
        for i in 0..<4 {
            let a=CGFloat(i)*CGFloat.pi/2
            let arrow=NSBezierPath()
            arrow.move(to:CGPoint(x:-2.8,y:-1.4));arrow.line(to:CGPoint(x:0,y:1.7))
            arrow.line(to:CGPoint(x:2.8,y:-1.4));arrow.close()
            let shape=SCNShape(path:arrow,extrusionDepth:0.25)
            node(.rear,shape,metal(0x969698),x+21*sin(a),y+21*cos(a),-83.6).eulerAngles.z = -a
        }
        tube(.rear,0x090a0b,x,y,-83,14,2)
        tube(.rear,0x25262a,x,y,-84,12.5,3)
        printMark(.rear,"MENU",0xd1d1d1,x,y+3,-85.6,16,4.4,back:true)
        printMark(.rear,"/SET",0xd1d1d1,x,y-3,-85.6,13,4.4,back:true)
        screenAssembly()
    }
}

// 镜头由卡口向前构建。每个活动环独立成组，局部光学表面共用同一套曲率与镀膜计算。
extension S9Assembly {
    private func barrelMark(_ part:S9Part,_ label:String,_ angle:CGFloat,_ depth:CGFloat,_ radius:CGFloat,
                            _ width:CGFloat,_ height:CGFloat,_ ink:Int=0xdadbd8) {
        let n=printMark(part,label,ink,47-sin(angle)*radius,1+cos(angle)*radius,depth,width,height)
        n.simdOrientation=simd_quatf(angle:Float(angle),axis:[0,0,1])*simd_quatf(angle:-Float.pi/2,axis:[1,0,0])*simd_quatf(angle:Float.pi,axis:[0,0,1])
    }
    private func opticInsert(_ front:CGFloat,_ scale:CGFloat,_ depthScale:CGFloat,_ name:String?) {
        let group=groups[.glass]!
        let before=group.childNodes.count
        if let name=name {frontRing(name)} else {opticalStack()}
        let optic=SCNNode()
        for n in group.childNodes.dropFirst(before) {
            n.position=SCNVector3(n.position.x-47,n.position.y-1,n.position.z-201.2)
            optic.addChildNode(n)
        }
        optic.position=SCNVector3(47,1,front)
        optic.scale=SCNVector3(scale,scale,depthScale)
        group.addChildNode(optic)
    }
    func pancakeLens() {
        let front=kit.lens.front
        sleeve(.barrel,74,95,105.8,0,0x191a1d)
        tube(.barrel,0x0c0d0f,47,1,96,103,4,45)
        sleeve(.focus,96,front-5,105.9,186,0x222327)
        tube(.focus,0x151619,47,1,front-5,104,3,82)
        tube(.glass,0x212225,47,1,front-2.8,103.2,5.5,36)
        tube(.glass,0x101113,47,1,front-4,100.6,7.8,98.2)
        tube(.glass,0x0d0e10,47,1,front-7,38,13,14.3)
        for i in 0..<11 {
            let r=36-CGFloat(i)*1.95
            tube(.glass,i%2==0 ? 0x242529:0x131416,47,1,front-1-CGFloat(i)*0.8,r,1.5,r-2)
        }
        for i in 0..<5 {
            let r=48+CGFloat(i)*8
            tube(.glass,0x1c1d20,47,1,front-0.08,r,0.15,r-0.55)
        }
        printMark(.glass,"LUMIX",0x87888a,47,81,front+0.12,41,8)
        printMark(.glass,"S  1:8 / 26mm",0x88898b,47,-78,front+0.12,59,6.5)
        barrelMark(.barrel,"26",0,85,106.3,16,10)
        opticInsert(front-9,0.26,0.34,nil)
    }
    func blackLens() {
        let zoom=kit.lens == .zoom
        let end=kit.lens.front
        let radius:CGFloat=zoom ? 122.25:116.25
        let belt:CGFloat=zoom ? 119:114
        sleeve(.barrel,75,87,100,0,0x17181b)
        sleeve(.barrel,87,96,105,0,0x292a2d)
        sleeve(.barrel,96,110,110,0,0x17181b)
        sleeve(.barrel,110,zoom ? 169:206,belt,0,0x202125)
        tube(.barrel,0x101114,47,1,107,107,9,65)
        tube(.barrel,0x131417,47,1,94,86,33,48)
        tube(.barrel,0x121316,47,1,124,72,39,46)
        tube(.barrel,0x090a0e,47,1,141,48,3)
        let iris=SCNSphere(radius:30)
        node(.barrel,iris,S9Finish.pupil.make(.black),47,1,142).scale.z=0.12
        func collar(_ part:S9Part,_ z:CGFloat,_ r:CGFloat) {
            tube(part,0x18191d,47,1,z,r,3,70)
            tube(part,0x303136,47,1,z+1.5,r-6,0.9,r-10)
            tube(part,0x101113,47,1,z+2,78,9,68)
        }
        collar(.barrel,zoom ? 168:205,belt-2)
        if zoom {
            sleeve(.zoom,169.4,190,radius-1.8,0,0x1a1b1e)
            sleeve(.zoom,190.2,242,radius,132,0x222327)
            sleeve(.zoom,242.3,250,radius-1.5,0,0x151619)
            for (i,mark) in ["20","24","28","35","50","60"].enumerated() {
                barrelMark(.zoom,mark,-CGFloat(i)*0.24,180,radius-1.3,12,8.8)
            }
            collar(.zoom,249,radius-3)
            block(.barrel,0xe3e3e1,47,belt+1,161,1.5,0.8,10,0.3)
        } else {
            sleeve(.barrel,181,194,belt+0.55,0,0x191a1d)
            tube(.barrel,0x45464a,47,1,197,belt+0.15,1.7,belt-5)
        }
        let ring:CGFloat=zoom ? 251:207
        sleeve(.focus,ring,end-35,radius,zoom ? 164:180,0x242529)
        sleeve(.focus,end-34.8,end-27,radius-1.2,0,0x17181b)
        collar(.focus,end-28,radius-3)
        sleeve(.glass,end-26.6,end-8,radius-2.5,0,0x1a1b1e)
        tube(.glass,0x111215,47,1,end-7,radius-3,9,99)
        tube(.glass,0x292a2d,47,1,end-2,radius-4,3.2,104)
        for i in 0..<3 {
            let a=CGFloat(i)*120
            arc(.glass,0x111215,radius-0.8,8,a+6,a+76,end-9)
        }
        let name=zoom ? "20–60":"50"
        for (i,letter) in name.enumerated() {
            let a=(CGFloat(i)-CGFloat(name.count-1)/2)*0.096
            barrelMark(.barrel,String(letter),a,141,belt+0.37,10,14)
        }
        let badge=SCNBox(width:23,height:2.3,length:20,chamferRadius:1)
        let a:CGFloat=0.69
        node(.barrel,badge,metal(0x4c4d51),47-sin(a)*belt,1+cos(a)*belt,141).eulerAngles.z=a
        barrelMark(.barrel,"S",a,141,belt+1.35,11,12)
        // 对焦开关在镜身左侧（从相机后方观察）。
        for (tint,x,z,h,d):(Int,CGFloat,CGFloat,CGFloat,CGFloat) in [(0x0e0f12,0,139,32,40),(0x292a2d,2,139,27,35),(0x0c0d0f,4,139,14,27),(0x36373b,6,145,13,15)] {
            if x<6 {block(.barrel,tint,47+belt+x,1,z,5,h,d,2)}
            else {
                let slider=node(.barrel,SCNBox(width:5,height:h,length:d,chamferRadius:1.8),metal(tint),47+belt+x,1,z)
                slider.name="AF/MF"
                for i in -2...2 {
                    let rib=SCNNode(geometry:SCNBox(width:1.1,height:10,length:0.9,chamferRadius:0.4))
                    rib.geometry?.firstMaterial=metal(0x292a2c)
                    rib.position=SCNVector3(2.5,0,CGFloat(i)*2.2)
                    slider.addChildNode(rib)
                }
                mechanics.switchNode=slider
            }
        }
        barrelMark(.barrel,"AF  MF",-1.35,139,belt+0.95,23,6)
        opticInsert(end,1.063,zoom ? 0.89:1.02,zoom ? "S 1:3.5-5.6 / 20-60mm Ø67":"S 1:1.8 / 50mm Ø67")
    }
}
