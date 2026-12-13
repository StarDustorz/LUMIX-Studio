import SwiftUI

struct EmptyLibrary<Actions:View>:View {
    var title:String?=nil
    @ViewBuilder var actions:()->Actions
    var body:some View {
        VStack(spacing:18) {
            if let title=title {Text(title).font(TypeRamp.title)}
            HStack(spacing:16){actions()}
        }.padding(.bottom,48).frame(maxWidth:.infinity,maxHeight:.infinity)
    }
}

struct StudioDrop:ViewModifier {
    @EnvironmentObject var store:Store
    @State private var targeted=false
    func body(content:Content)->some View {
        if store.section == .camera {content}
        else {
            content.contentShape(Rectangle())
                .dropDestination(for:URL.self) {urls,_ in
                    let files=urls.filter(\.isFileURL)
                    guard !files.isEmpty && store.progress==nil else {return false}
                    if store.section == .looks {
                        let presets=files.filter{["s5l","cube","vlt"].contains($0.pathExtension.lowercased())}
                        if !presets.isEmpty {store.importPresets(presets)}
                        else if files.count==1 {store.loadReference(files[0])}
                        else {return false}
                    } else {
                        store.importPictures(make:false,append:store.editing,urls:files)
                    }
                    return true
                } isTargeted:{targeted=$0}
                .overlay {
                    if targeted {
                        RoundedRectangle(cornerRadius:14).fill(Color.accentColor.opacity(0.055))
                            .overlay(RoundedRectangle(cornerRadius:14).strokeBorder(Color.accentColor,lineWidth:2))
                            .allowsHitTesting(false)
                    }
                }
        }
    }
}

// 空图库跟随首页机身。作品的机型匹配始终独立。
struct PhotoIntake:View {
    let back:CameraBack
    @EnvironmentObject private var store:Store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @State private var over=false
    var body:some View {
        GeometryReader {g in
            let width=min(424,g.size.width*0.52,g.size.height*0.65)
            let scale=width/Double(back.width)
            let height=Double(back.height)*scale
            let screen=back.screen.applying(.init(scaleX:scale,y:scale))
            VStack(spacing:0) {
                Button {store.importPictures()} label:{
                    ZStack(alignment:.topLeading) {
                        Ellipse().fill(Color.black.opacity(0.22)).frame(width:width*0.88,height:13)
                            .blur(radius:10).offset(x:width*0.06,y:height-5)
                        BackImage(back:back).frame(width:width,height:height)
                            .shadow(color:.black.opacity(scheme == .dark ? 0.38:0.115),radius:13,y:0)
                        Text("选择相片").font(.system(size:14,weight:.medium)).foregroundColor(.white).frame(width:screen.width,height:screen.height)
                            .background(LinearGradient(colors:[Color(white:over ? 0.205:0.145),Color(white:0.046)],startPoint:.topLeading,endPoint:.bottomTrailing))
                            .clipShape(RoundedRectangle(cornerRadius:2))
                            .offset(x:screen.minX,y:screen.minY)
                    }.frame(width:width,height:height).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel("选择相片或文件夹").help("导入相片  ⌘I")
                    .onHover{over=$0}.background(CursorArea(.pointingHand))
                    .animation(reduceMotion ? nil:.easeOut(duration:0.16),value:over)
            }.frame(maxWidth:.infinity,maxHeight:.infinity).padding(.bottom,42)
        }
    }
}
