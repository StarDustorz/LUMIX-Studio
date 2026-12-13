import SwiftUI
import SceneKit

struct HomeLayout:Equatable {
    let size:CGSize
    let enlarged:Bool
    var narrow:Bool {size.width<900}
    var margin:CGFloat {narrow ? 20:min(70,size.width*0.045)}
    var width:CGFloat {min(1210,size.width-2*margin)}
    var left:CGFloat {(size.width-width)/2}
    var cardWidth:CGFloat {min(212,max(176,width*0.2))}
    var modelWidth:CGFloat {enlarged ? size.width:width-2*cardWidth-24}
    var modelHeight:CGFloat {enlarged ? size.height:min(modelWidth,size.height-174)}
    var cx:CGFloat {size.width/2}
    var cy:CGFloat {size.height/2-(enlarged ? 0:12)}
    var greetingY:CGFloat {max(40,cy-modelHeight/2-18)}
    func port(_ unit:S9Unit)->CGPoint {
        let offset=min(75,max((cardWidth-25)*0.18+31,modelHeight*0.123))
        return CGPoint(x:left+cardWidth,y:cy+(unit == .body ? -offset:offset))
    }
    var rightX:CGFloat {size.width-left-cardWidth}
    func resourceY(_ index:Int,total:Int)->CGFloat {
        if total==2 {return port(index==0 ? .body:.lens).y}
        let gap=min(cardWidth*0.36+62,(size.height-114)/CGFloat(total))
        return cy+(CGFloat(index)-CGFloat(total-1)/2)*gap
    }
}

struct Greeting {
    let title:String
    let icon:String
    init(hour:Int) {
        switch hour {
        case 5..<9: (title,icon)=("早上好","sunrise.fill")
        case 9..<12: (title,icon)=("上午好","sun.min.fill")
        case 12..<14: (title,icon)=("中午好","sun.max.fill")
        case 14..<17: (title,icon)=("下午好","sun.min.fill")
        case 17..<18: (title,icon)=("傍晚好","sunset.fill")
        default: (title,icon)=("晚上好","moon.stars.fill")
        }
    }
}

struct Welcome:View {
    var body:some View {
        TimelineView(.everyMinute) {time in
            let greeting=Greeting(hour:Calendar.current.component(.hour,from:time.date))
            HStack(spacing:9) {
                Image(systemName:greeting.icon).symbolRenderingMode(.hierarchical)
                    .font(.system(size:21,weight:.medium))
                    .foregroundColor(greeting.icon=="moon.stars.fill" ? .indigo:.orange)
                    .accessibilityHidden(true)
                Text(greeting.title).font(.system(size:24,weight:.semibold))
            }
        }
    }
}

// 端点使用场景中的机身、前镜筒坐标。线绘在透明的三维视口后，实物自然遮挡线尾。
struct EquipmentLinks:View {
    let layout:HomeLayout
    let rig:S9Assembly
    let pose:S9Pose
    let highlight:S9Unit?
    let resources:[SectionID]
    let activeSection:SectionID?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduced
    private func project(_ point:SCNVector3)->CGPoint {
        let v=rig.center.convertPosition(point,to:rig.lens)
        let scale=layout.modelHeight*pose.zoom/(2*rig.orbitFrame(nil,pose).radius)
        return CGPoint(x:layout.cx+v.x*scale,y:layout.cy-v.y*scale)
    }
    func curve(_ unit:S9Unit)->Path {
        let a=layout.port(unit)
        let offset=rig.kit.body.mountShift
        let end=unit == .body ? project(SCNVector3(-94,74,0)):
            project(SCNVector3(47+offset,-74,rig.kit.lens.front+rig.mechanics.travel-16))
        let length=end.x-a.x
        var line=Path()
        guard length>10 else {return line}
        line.move(to:a)
        let tangent=min(142,length*0.44)
        if unit == .lens {
            // 前缘较短时，从机身下方接近镜筒，避免两条线都落在手柄上。
            let feet=[CGFloat(-182),182].flatMap {x in
                [CGFloat(-47),47].map {z in project(SCNVector3(x,-119,z))}
            }
            let lower=project(SCNVector3(47+offset,-94,rig.kit.lens.front+rig.mechanics.travel-12))
            let y=max(lower.y,(feet.map(\.y).max() ?? lower.y)+9)
            let x=min(lower.x-20,max(a.x+20,(feet.map(\.x).min() ?? lower.x)+18))
            let w=x-a.x
            if w>25 && lower.x>x+24 && abs(pose.elevation)<48 {
                line.addCurve(to:CGPoint(x:x,y:y),control1:CGPoint(x:a.x+w*0.50,y:a.y),
                              control2:CGPoint(x:x-w*0.35,y:y))
                line.addCurve(to:end,control1:CGPoint(x:x+(end.x-x)*0.70,y:y),
                              control2:CGPoint(x:end.x-15,y:y))
                return line
            }
        }
        line.addCurve(to:end,control1:CGPoint(x:a.x+tangent,y:a.y),
                      control2:CGPoint(x:end.x-tangent,y:end.y))
        return line
    }
    var body:some View {
        let visible=pose.spread<0.01 && abs(pose.unitMix)<0.01 && pose.weights.isEmpty && pose.hinge<0.01 && pose.zoom<1.42
        ZStack {
            ForEach(S9Unit.allCases,id:\.self) { unit in
                let active=highlight==unit
                curve(unit).stroke(active ? Color.accentColor.opacity(0.68):Color.primary.opacity(scheme == .dark ? 0.26:0.17),
                                   style:StrokeStyle(lineWidth:active ? 1.65:1.3,lineCap:.round))
                    .opacity(unit == .lens ? min(1,max(0,(cos(Double(pose.azimuth) * Double.pi/180)+0.28)*3)):1)
            }
            ForEach(Array(resources.enumerated()),id:\.element) {index,area in
                let y=layout.resourceY(index,total:resources.count)
                let start=CGPoint(x:layout.rightX,y:y)
                let inside=project(SCNVector3(0,(layout.cy-y)*0.4,0))
                let span=start.x-inside.x
                let active=activeSection==area
                Path {line in
                    line.move(to:start)
                    line.addCurve(to:inside,control1:CGPoint(x:start.x-span*0.4,y:y),
                                  control2:CGPoint(x:inside.x+span*0.44,y:inside.y))
                }.stroke(active ? Color.accentColor.opacity(0.68):Color.primary.opacity(scheme == .dark ? 0.26:0.17),
                         style:StrokeStyle(lineWidth:active ? 1.65:1.3,lineCap:.round))
            }
        }.opacity(visible ? 1:0)
         .animation(reduced ? nil:.easeOut(duration:0.12),value:visible)
         .allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct Overview:View {
    let layout:HomeLayout
    let session:ModelSession
    let kit:CameraKit
    let unit:S9Unit?
    @Binding var hover:S9Unit?
    let modelHover:S9Unit?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduced
    var body:some View {
        ForEach(S9Unit.allCases,id:\.self) {u in
            let port=layout.port(u)
            hardware(u).position(x:port.x-layout.cardWidth/2,y:port.y)
        }
    }
    @MainActor private func hardware(_ u:S9Unit)->some View {
        let name=u == .lens ? kit.lens.rawValue:kit.body.rawValue
        let active=unit==u || hover==u || modelHover==u
        let shape=RoundedRectangle(cornerRadius:11,style:.continuous)
        return Button {session.browse(u)} label:{
            HStack(spacing:layout.narrow ? 7:9) {
                KitThumbnail(kit:kit,unit:u).frame(width:layout.narrow ? 35:41,height:38)
                VStack(alignment:.leading,spacing:3) {
                    Text(name).font(.system(size:layout.narrow ? 12:13,weight:.semibold)).lineLimit(1).minimumScaleFactor(0.92)
                    Text(u.rawValue).font(TypeRamp.detail).foregroundStyle(.secondary)
                }
            }.padding(.horizontal,10).frame(width:layout.cardWidth,height:58,alignment:.leading)
             .contentShape(Rectangle())
        }.buttonStyle(Quiet())
         .background {
             shape.fill(Color(white:scheme == .dark ? 0.192:1))
                 .shadow(color:.black.opacity(scheme == .dark ? 0.11:0.045),radius:3,y:1)
         }
         .overlay(shape.strokeBorder(active ? Color.accentColor.opacity(0.6):Color.primary.opacity(0.11),lineWidth:active ? 1:0.65).allowsHitTesting(false))
         .onHover {over in if over {hover=u} else if hover==u {hover=nil}}
         .animation(reduced ? nil:.easeOut(duration:0.12),value:active)
         .accessibilityLabel(u.rawValue+" "+name).accessibilityAddTraits(unit==u ? .isSelected:[])
    }
}

// 模型旋转只刷新几何和连线。资料卡不需要随每一帧重建缩略图。
struct Workbench:View,Equatable {
    static func ==(lhs:Self,rhs:Self)->Bool {
        lhs.layout==rhs.layout && lhs.volumes==rhs.volumes && lhs.direct==rhs.direct && lhs.resources==rhs.resources && lhs.active==rhs.active
    }
    @EnvironmentObject private var store:Store
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduced
    let volumes:[MountedMedia]
    let direct:[String]?
    let resources:[SectionID]
    let layout:HomeLayout
    let active:SectionID?
    let hover:(SectionID?)->Void
    // 预览格按实际列数决定高度。少于三张时不把横幅压扁。
    private func tileSize(_ area:SectionID,_ count:Int)->CGSize {
        let columns=CGFloat(min(3,max(1,count)))
        let available=layout.cardWidth-20
        let width=(available-5*(columns-1))/columns
        if area == .camera {return CGSize(width:available,height:36)}
        let ratio:CGFloat=area == .looks ? 1.5:4/3
        let w=min(width,(available-5)/2)
        return CGSize(width:w,height:w/ratio)
    }
    var body:some View {
        let library=store.photoLibrary
        let photos=library.homeTiles
        let presets=store.library.presets
        let sources=store.localSources
        ZStack(alignment:.topLeading) {
            ForEach(Array(resources.enumerated()),id:\.element) {index,area in
                Group {
                    switch area {
                    case .gallery:
                        card(area,library.sources.count) {
                            ForEach(photos.prefix(3)) {photo in
                                if let project=library.cover(photo) {
                                    tile(project.name,action:{store.open(project.id)}) {
                                        RenderPreview(project:store.cameraProof(for:project),limit:250,miniature:true,fill:true)
                                    }
                                } else {
                                    tile(photo.name,action:{store.homePreview=photo.url}) {
                                        Thumbnail(photo:photo,limit:250)
                                    }
                                }
                            }
                        }
                    case .looks:
                        card(area,presets.count) {
                            ForEach(presets.suffix(3).reversed()) {preset in
                                tile(preset.name,action:{store.openHomePreset(preset)}) {
                                    if let photo=preset.previewPhoto {
                                        Thumbnail(photo:photo,grade:Grade(look:preset.name,lut:preset.url),limit:260)
                                    } else if let url=preset.sample,let photo=try? Photo.read(url) {
                                        Thumbnail(photo:photo,limit:260)
                                    } else if let photo=store.looks.reference {
                                        Thumbnail(photo:photo,grade:store.previewGrade(preset),limit:260)
                                    } else if let url=sources[preset.url]?.image {
                                        CommunityImage(url:url) {phase in
                                            if let image=phase.image {image.resizable().scaledToFill()}
                                            else {PresetSwatch(preset:preset)}
                                        }
                                    } else {PresetSwatch(preset:preset)}
                                }
                            }
                        }
                    case .camera:
                        card(area,volumes.count+(direct==nil ? 0:1)) {
                            if let direct=direct {
                                Button {store.requestedCard=nil;store.visit(.area(.camera))} label:{
                                    HStack(spacing:7) {
                                        Circle().fill(Color.green).frame(width:6,height:6)
                                        Text(direct[0]).font(TypeRamp.control)
                                        Spacer(minLength:0)
                                        Text(direct[1]).font(TypeRamp.detail).foregroundStyle(.secondary)
                                    }.lineLimit(1).contentShape(Rectangle())
                                }.buttonStyle(Quiet())
                            }
                            ForEach(volumes.prefix(direct==nil ? 2:1)) {item in
                                Button {store.requestedCard=item.root;store.visit(.area(.camera))} label:{
                                    HStack {
                                        Text(item.title)
                                        Spacer(minLength:0)
                                        Text(item.target.device==nil ? "存储卡":"PC（存储）").font(TypeRamp.detail).foregroundStyle(.secondary)
                                    }.contentShape(Rectangle())
                                }.font(TypeRamp.control).lineLimit(1).buttonStyle(Quiet()).help(item.root.path)
                            }
                        }
                    case .home: EmptyView()
                    }
                }.position(x:layout.rightX+layout.cardWidth/2,y:layout.resourceY(index,total:resources.count))
            }
        }.frame(width:layout.size.width,height:layout.size.height)
    }
    private func tile<Preview:View>(_ title:String,action:@escaping ()->Void,@ViewBuilder preview:()->Preview)->some View {
        Button(action:action) {
            Color.primary.opacity(0.045)
                .overlay {preview()}.clipShape(RoundedRectangle(cornerRadius:5,style:.continuous))
                .contentShape(Rectangle())
        }.buttonStyle(Quiet(image:true)).help(title).accessibilityLabel(title)
    }
    private func card<Content:View>(_ area:SectionID,_ count:Int,@ViewBuilder content:()->Content)->some View {
        let shape=RoundedRectangle(cornerRadius:12,style:.continuous)
        let selected=active==area
        return VStack(alignment:.leading,spacing:5) {
            Button {
                if area == .looks {store.looks.tab="本地预设"}
                store.visit(.area(area))
            } label:{
                HStack(spacing:10) {
                    if count==0 {StudioGlyph(area.icon,17).foregroundStyle(.secondary).frame(width:32)}
                    Text(area.rawValue).font(.system(size:13,weight:.semibold))
                    Spacer(minLength:2)
                    if count>0 && (area != .camera || direct==nil) {Text("\(count)").font(TypeRamp.detail.monospacedDigit()).foregroundStyle(.secondary)}
                }.frame(height:count==0 ? 38:22).contentShape(Rectangle())
            }.buttonStyle(.plain)
            if count>0 {
                let tile=tileSize(area,count)
                if count==1 && area != .camera {
                    HStack(spacing:9) {
                        content().frame(width:tile.width,height:tile.height)
                        if area == .looks,let lut=store.library.presets.last {
                            Button(lut.name){store.openHomePreset(lut)}.buttonStyle(.plain)
                        } else if let shot=store.photoLibrary.sources.last {
                            Button(shot.name){if let edit=store.photoLibrary.cover(shot){store.open(edit.id)}else{store.homePreview=shot.url}}.buttonStyle(.plain)
                        }
                    }.font(TypeRamp.detail).lineLimit(2).truncationMode(.middle).frame(maxWidth:.infinity,alignment:.leading)
                } else {
                    HStack(spacing:5) {content()}
                        .frame(width:layout.cardWidth-20,height:tile.height,alignment:.leading)
                }
            }
        }.padding(10).frame(width:layout.cardWidth)
            .background {
                shape.fill(Color(white:scheme == .dark ? 0.192:1))
                    .shadow(color:.black.opacity(scheme == .dark ? 0.11:0.045),radius:3,y:1)
            }
            .overlay(shape.strokeBorder(selected ? Color.accentColor.opacity(0.6):Color.primary.opacity(0.11),lineWidth:selected ? 1:0.65).allowsHitTesting(false))
            .contentShape(shape)
            .onHover {over in if over {hover(area)} else if selected {hover(nil)}}
            .animation(reduced ? nil:.easeOut(duration:0.12),value:selected)
    }
}
