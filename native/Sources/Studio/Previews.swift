import SwiftUI

// 缺失的机背只在窗口中省略，原稿保持不变，导出仍使用完整检查。
extension Project {
    func cameraMissing(at i:Int)->Bool {
        let layer=page.items[i]
        guard layer.role=="camera",layer.hidden != true else {return false}
        guard let id=cameraIDs[layer.source ?? 0],let back=CameraBack.catalog.first(where:{$0.id==id}) else {return true}
        return !FileManager.default.fileExists(atPath:back.url.path)
    }
    var missingCamera:Int? {page.items.indices.first(where:cameraMissing)}
}

// 一次只渲染一帧，拖动期间只保留最新请求。松开后补一帧清晰预览。
@MainActor private final class PreviewQueue:ObservableObject {
    @Published var bitmap:CGImage?
    @Published var message:String?
    private var next:(Project,Int,Bool)?
    private var busy=false
    private var source:UUID?
    func request(_ project:Project,limit:Int,original:Bool) async {
        var proof=project
        if proof.missingCamera != nil {
            for i in proof.page.items.indices where proof.cameraMissing(at:i) {proof.pages[proof.index].items[i].hidden=true}
        }
        next=(proof,limit,original)
        if source != project.id {
            source=project.id
            bitmap=nil
            message=nil
        }
        guard !busy else {return}
        busy=true
        defer {busy=false}
        while let (work,size,raw)=next {
            next=nil
            let result=await Task.detached(priority:size>700 ? .userInitiated:.utility) {
                Result {try Renderer.render(work,limit:size,original:raw)}
            }.value
            guard source==work.id else {continue}
            switch result {
            case .success(let image):bitmap=image;message=nil
            case .failure(let error):bitmap=nil;message=error.localizedDescription
            }
        }
    }
    func stop() {source=nil;next=nil}
}

struct RenderPreview: View {
    let project:Project
    var limit = 1800
    var original = false
    var miniature = false
    var live=false
    var fill=false
    @StateObject private var queue=PreviewQueue()
    private struct Key: Equatable {
        let id:UUID, page:Sheet, photos:[Photo], grades:[Grade], backs:[String?], signature:String, original:Bool, template:String, limit:Int, live:Bool
    }
    var body: some View {
        ZStack {
            if let reason=queue.message {
                VStack(spacing:10) {
                    Image(systemName:"camera").font(.title2)
                    if !miniature { Text(reason).font(.callout).multilineTextAlignment(.center) }
                }.foregroundStyle(.secondary).padding(10).background(.regularMaterial,in:RoundedRectangle(cornerRadius:8))
            } else if let bitmap=queue.bitmap {
                Image(decorative:bitmap,scale:1).resizable().interpolation(.high).aspectRatio(contentMode:fill ? .fill:.fit)
            } else { ProgressView().controlSize(.small) }
        }
        .task(id:Key(id:project.id,page:project.page,photos:project.photos,grades:original ? []:project.grades,backs:project.cameraIDs,signature:project.signature,original:original,template:project.template,limit:limit,live:live)) {
            guard !Task.isCancelled else {return}
            await queue.request(project,limit:live ? min(960,limit):limit,original:original)
        }.onDisappear {queue.stop()}
    }
}

struct Thumbnail:View {
    let photo:Photo
    var grade=Grade()
    var limit=520
    var fit=false
    @State private var bitmap:CGImage?
    @State private var unavailable=false
    var body:some View {
        GeometryReader { g in
            ZStack {
                Color.secondary.opacity(0.08)
                if let image=bitmap {
                    Image(decorative:image,scale:1).resizable().aspectRatio(contentMode:fit ? .fit:.fill)
                        .frame(width:g.size.width,height:g.size.height).clipped()
                } else if unavailable {
                    Image(systemName:"exclamationmark.triangle").foregroundStyle(.secondary)
                        .help("无法读取「"+photo.url.lastPathComponent+"」")
                } else { Image(systemName:"photo").foregroundStyle(.tertiary) }
            }
        }
        .task(id:"\(photo.url):\(grade):\(limit)") {
            let photo=photo,grade=grade,limit=limit
            unavailable=false
            let job=Task.detached(priority:.utility) {
                try Task.checkCancellation()
                return try Renderer.photograph(photo,grade:grade,limit:limit)
            }
            let result=try? await withTaskCancellationHandler(operation:{try await job.value},onCancel:{job.cancel()})
            if !Task.isCancelled { bitmap=result;unavailable=result==nil }
        }
    }
}

struct Icon: View {
    var symbol:String
    var title:String
    var action:()->Void
    init(_ symbol:String,_ title:String,action:@escaping ()->Void) { self.symbol=symbol;self.title=title;self.action=action }
    var body:some View {
        Button(action:action) { StudioGlyph(symbol,15).frame(width:29,height:29).contentShape(Rectangle()) }
            .buttonStyle(Quiet()).help(title).accessibilityLabel(title)
    }
}

struct Primary: ButtonStyle {
    private var tint:Color {
        let accent=NSColor.controlAccentColor.usingColorSpace(.sRGB)
        if let accent=accent,accent.blueComponent>0.92 && accent.redComponent<0.22 && accent.greenComponent<0.67 {
            return Color(red:0,green:0.40,blue:0.84)
        }
        return .accentColor
    }
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(TypeRamp.control)
            .foregroundColor(.white)
            .padding(.horizontal,13).frame(height:29)
            .background(tint,in:RoundedRectangle(cornerRadius:6,style:.continuous))
            .modifier(Tactile(pressed:configuration.isPressed,primary:true))
    }
}

struct Quiet:ButtonStyle {
    var selected=false
    var image=false
    func makeBody(configuration:Configuration)->some View {
        configuration.label.modifier(Tactile(pressed:configuration.isPressed,selected:selected,image:image))
    }
}

struct HoverPreview:ViewModifier {
    @EnvironmentObject var store:Store
    let name:String
    @Environment(\.controlActiveState) private var activity
    let enabled:Bool
    @State private var hovering=false
    private func clear() {
        if store.hoverLayout==name {store.hoverLayout=nil}
    }
    func body(content:Content)->some View {
        content.onHover {over in
            hovering=over && enabled && activity != .inactive
            if !hovering {clear()}
        }.task(id:hovering) {
            guard hovering && enabled else {return}
            do {try await Task.sleep(nanoseconds:360_000_000)} catch {return}
            guard hovering && !Task.isCancelled else {return}
            guard store.activeLayer==nil,!store.session.compare,store.session.inspectorVisible,
                  store.layouts.contains(where:{$0.name==name}) else {return}
            store.hoverLayout=name
        }.onChange(of:enabled){if !$0 {hovering=false;clear()}}
            .onChange(of:activity){if $0 == .inactive {hovering=false;clear()}}
            .onDisappear {hovering=false;clear()}
    }
}
