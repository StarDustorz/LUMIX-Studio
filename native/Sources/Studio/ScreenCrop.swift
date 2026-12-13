import SwiftUI

struct BackImage:View {
    let back:CameraBack
    @State private var image:CGImage?
    var body:some View {
        Group {
            if let image=image {Image(decorative:image,scale:1).resizable().interpolation(.high).scaledToFit()}
            else {Color.clear}
        }.task(id:back.id) {
            let result=try? await Task.detached(priority:.utility) {try Renderer.shell(back)}.value
            if !Task.isCancelled {image=result}
        }
    }
}

struct BodySwatches:View {
    @EnvironmentObject private var store:Store
    let variants:[CameraBack]
    let chosen:CameraBack
    let slot:Int
    private var preview:CameraBack? {variants.first{$0.id==store.previewBack && $0.id != chosen.id}}
    private func paint(_ id:String)->Color {
        let colors:[String:Int]=["s9-black":0x272829,"s9-silver":0xc3c3c1,"s9-blue":0x294770,"s9-red":0xa3363a,
            "s9-olive":0x666846,"s9-mint":0x99c6b7,"s9-pink":0xe5a7b4,"s9-titanium":0x9c8d78,"s9-orange":0xc17544]
        let rgb=colors[id] ?? 0x888888
        return Color(red:Double((rgb>>16)&255)/255,green:Double((rgb>>8)&255)/255,blue:Double(rgb&255)/255)
    }
    var body:some View {
        VStack(spacing:9) {
            HStack {
                Text("机身颜色").font(TypeRamp.section)
                Spacer()
                Text(preview.map{"预览 · "+$0.color} ?? chosen.color).font(TypeRamp.detail).foregroundStyle(.secondary)
            }
            HStack(spacing:0) {
                ForEach(variants) {back in
                    let selected=chosen.id==back.id
                    Button {
                        store.previewBack=nil
                        store.edit {$0.cameraIDs[slot]=back.id}
                    } label:{
                        Circle().fill(paint(back.id))
                            .overlay(Circle().strokeBorder(Color.primary.opacity(0.24),lineWidth:0.8))
                            .frame(width:18,height:18)
                            .padding(3)
                            .overlay(Circle().strokeBorder(selected ? Color.primary : preview==back ? .secondary : .clear,lineWidth:1.5))
                            .frame(maxWidth:.infinity,minHeight:28).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityLabel(back.color).accessibilityAddTraits(selected ? .isSelected:[])
                        .help(back.color)
                        .onHover {over in
                            if over && !selected {store.previewBack=back.id}
                            else if store.previewBack==back.id {store.previewBack=nil}
                        }
                }
            }
        }.onDisappear {store.previewBack=nil}
    }
}

struct ScreenCrop:View {
    @EnvironmentObject private var store:Store
    @Environment(\.colorScheme) private var scheme
    let back:CameraBack
    let photo:Photo
    let grade:Grade
    let item:Element
    let index:Int
    var stage=false
    @State private var photoImage:CGImage?
    @State private var origin:CGPoint?
    @State private var hovered=false
    @State private var magnified=false
    private var enlarged:Bool {stage ? magnified:(store.framing != nil || magnified)}
    private var zoom:Double {item.crop ?? 1}
    private var upright:Bool {abs(item.turn ?? 0)==90}
    private var display:CameraBack {store.backs.first{$0.id==store.previewBack} ?? back}
    private var aspect:Double {upright ? display.screen.height/display.screen.width : display.screen.width/display.screen.height}
    private var modified:Bool {zoom != 1 || (item.panX ?? 0) != 0 || (item.panY ?? 0) != 0}
    private func update(_ transform:(inout Element)->Void) {
        store.edit(group:"gesture-crop-\(index)") {project in
            guard project.page.items.indices.contains(index) else {return}
            transform(&project.pages[project.index].items[index])
        }
    }
    var body:some View {
        Group {
        if stage {
            VStack(spacing:16) {
                Spacer(minLength:12)
                camera.padding(.horizontal,32)
                HStack(spacing:12) {
                    Button {magnified.toggle()} label:{
                        HStack(spacing:5) {
                            StudioGlyph(magnified ? "camera":"viewfinder",14)
                            Text(magnified ? "显示机身":"放大屏幕")
                        }.padding(.horizontal,11).frame(height:30)
                    }.buttonStyle(Quiet())
                    Divider().frame(height:14)
                    Button {store.framing=nil} label:{
                        Text("返回作品").padding(.horizontal,11).frame(height:30)
                    }.buttonStyle(Quiet())
                }.font(TypeRamp.control).padding(4).modifier(StudioPanel(corner:12))
                Spacer(minLength:12)
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
        } else {
        VStack(spacing:10) {
            camera.frame(height:enlarged ? 192:174)
            HStack {
                Text("屏幕缩放").font(TypeRamp.section)
                Spacer()
                if modified {
                    Icon("arrow.counterclockwise","重置取景") {
                        store.endGesture()
                        update {$0.crop=nil;$0.panX=nil;$0.panY=nil}
                        store.endGesture()
                    }
                }
                Text(String(format:"%.2f×",zoom)).font(TypeRamp.reading).foregroundStyle(.secondary)
            }
            .frame(height:29)
            HStack(spacing:6) {
                zoomStep(-0.1)
                Slider(value:Binding(get:{zoom},set:{value in update{$0.crop=value}}),in:1...4,onEditingChanged:{active in
                    store.cropping=active
                    if !active {store.endGesture()}
                }).controlSize(.small).accessibilityLabel("取景倍率")
                zoomStep(0.1)
            }
            DisclosureGroup("精确位置") {
                ForEach(["水平","垂直"],id:\.self) {direction in
                    let path:WritableKeyPath<Element,Double?>=direction=="水平" ? \.panX:\.panY
                    Slider(value:Binding(get:{item[keyPath:path] ?? 0},set:{v in update{$0[keyPath:path]=v}}),in:-1...1,
                           onEditingChanged:{active in store.cropping=active;if !active {store.endGesture()} }) {Text(direction)}
                        .controlSize(.small)
                }
            }.font(TypeRamp.control).foregroundStyle(.secondary)
        }
        }
        }
        .task(id:"\(photo.url)-\(grade)") {
            let photo=photo,grade=grade
            let result=try? await Task.detached(priority:.userInitiated) {try Renderer.photograph(photo,grade:grade,limit:1600)}.value
            if !Task.isCancelled {photoImage=result}
        }.onDisappear {store.cropping=false;store.endGesture()}
    }
    private func zoomStep(_ amount:Double)->some View {
        Button {
            store.endGesture()
            update {$0.crop=min(4,max(1,zoom+amount))}
            store.endGesture()
        } label:{
            StudioGlyph(amount<0 ? "minus":"plus",12,weight:.medium).frame(width:23,height:24)
        }.buttonStyle(Quiet()).disabled(amount<0 ? zoom<=1:zoom>=4)
            .accessibilityLabel(amount<0 ? "缩小取景":"放大取景")
    }
    private var camera:some View {
        let body=display
        return GeometryReader {g in
            let box=CGRect(origin:.zero,size:g.size)
            let scale=min((box.width-18)/Double(body.width),(box.height-14)/Double(body.height))
            let w=Double(body.width)*scale,h=Double(body.height)*scale
            let physical=body.screen.applying(.init(scaleX:scale,y:scale)).offsetBy(dx:(box.width-w)*0.5,dy:(box.height-h)*0.5)
            let enlargedWidth=min(box.width,box.height*aspect)
            let width=enlarged ? enlargedWidth:(upright ? physical.height:physical.width)
            let height=width/aspect
            let bounds=CGRect(x:0,y:0,width:width,height:height)
            let framing=PhotoFraming(source:CGSize(width:photo.width,height:photo.height),viewport:bounds,zoom:zoom)
            let target=framing.frame(x:item.panX ?? 0,y:item.panY ?? 0)
            ZStack {
                if !enlarged {
                    BackImage(back:body).frame(width:w,height:h)
                        .shadow(color:.black.opacity(0.26),radius:stage ? 15:4,y:0).position(x:box.midX,y:box.midY)
                }
                ZStack {
                    Color.black
                    if let image=photoImage {
                        Image(decorative:image,scale:1).resizable().interpolation(.high)
                            .frame(width:target.width,height:target.height).position(x:target.midX,y:target.midY)
                    }
                    if hovered || origin != nil {
                        Path { path in
                            for i in [1.0/3,2.0/3] {
                                path.move(to:CGPoint(x:width*i,y:0));path.addLine(to:CGPoint(x:width*i,y:height))
                                path.move(to:CGPoint(x:0,y:height*i));path.addLine(to:CGPoint(x:width,y:height*i))
                            }
                        }.stroke(.white.opacity(0.7),lineWidth:0.6)
                    }
                }.frame(width:width,height:height).clipped()
                    .rotationEffect(.degrees(!enlarged && upright ? -(item.turn ?? 0):0))
                    .position(x:enlarged ? box.midX:physical.midX,y:enlarged ? box.midY:physical.midY)
            }.frame(width:box.width,height:box.height)
                .background(stage ? Color.clear:Color.primary.opacity(scheme == .dark ? 0.07:0.035))
                .clipShape(RoundedRectangle(cornerRadius:10,style:.continuous))
                .contentShape(Rectangle()).onHover{hovered=$0}
                .background(CursorArea(origin==nil ? .openHand:.closedHand))
                .onTapGesture(count:2){
                    if !stage && store.framing != nil {store.framing=nil}
                    else {magnified.toggle()}
                }
                .gesture(DragGesture(minimumDistance:2,coordinateSpace:.local)
                    .onChanged { value in
                        if origin==nil {
                            origin=CGPoint(x:item.panX ?? 0,y:item.panY ?? 0)
                            store.cropping=true
                        }
                        var d=value.translation
                        if upright && !enlarged {
                            let sign=(item.turn ?? 0)>0 ? 1.0:-1.0
                            d=CGSize(width:-sign*d.height,height:sign*d.width)
                        }
                        let point=framing.pan(from:origin ?? .zero,by:d)
                        update {$0.panX=point.x;$0.panY=point.y}
                    }.onEnded { _ in origin=nil;store.cropping=false;store.endGesture() })
                .help("拖动调整取景，双击放大或收起屏幕")
                .accessibilityLabel("机背屏幕取景")
        }
    }
}
