import SwiftUI
import UniformTypeIdentifiers

enum LUTPhotoTarget:Identifiable {
    case local(Preset),camera(CameraLook)
    var id:String {
        switch self {case .local(let p):return p.url.absoluteString;case .camera(let c):return c.coverKey}
    }
    var name:String {
        switch self {case .local(let p):return p.name;case .camera(let c):return c.name}
    }
    func current(_ library:Library)->Photo? {
        switch self {
        case .local(let p):return library.presets.first{$0.id==p.id}.flatMap{library.sharedPreview($0)}
        case .camera(let c):return library.previewPhoto(for:c)
        }
    }
}

extension Store {
    func setLUTPhoto(_ photo:Photo?,for target:LUTPhotoTarget) {
        guard !readOnly else {return}
        switch target {
        case .local(let p):
            library.setSharedPreview(photo,for:p.url)
        case .camera(let c):
            if let linked=library.localSource(c) {library.setSharedPreview(photo,for:linked.url)}
            else {library.setCover(photo,for:c)}
        }
        saveSoon()
    }

    func reconcileCovers(_ items:[CameraLook]) async {
        guard !readOnly,!library.presets.isEmpty else {return}
        let local=library.presets
        let unknown=items.filter{library.cameraCovers?[$0.coverKey]?.local==nil}
        guard !unknown.isEmpty else {return}
        let matches=await Task.detached(priority:.utility) {
            unknown.compactMap {item in item.verifiedSource(in:local).map{(item,$0)}}
        }.value
        guard !Task.isCancelled,!matches.isEmpty,library.presets==local else {return}
        for (item,url) in matches where library.cameraCovers?[item.coverKey]?.local==nil {
            library.linkCover(item,local:url)
        }
        saveSoon()
    }
}

struct LUTPhotoPicker:View {
    @EnvironmentObject private var store:Store
    @Environment(\.dismiss) private var dismiss
    let target:LUTPhotoTarget
    @State private var query=""
    @State private var problem:String?
    var body:some View {
        let current=target.current(store.library)
        let results=store.library.photos.reversed().filter{!$0.isBundledAsset && (query.isEmpty || $0.name.localizedCaseInsensitiveContains(query))}
        VStack(spacing:15) {
            HStack {
                Text(target.name).font(TypeRamp.title).lineLimit(1)
                Spacer()
                Button("取消"){dismiss()}.keyboardShortcut(.cancelAction)
            }
            if !store.library.photos.isEmpty {
                PhotoSearch(query:$query).frame(height:27)
                ScrollView {
                    LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:6),count:4),spacing:6) {
                        ForEach(results) {photo in
                            ScreenPhotoChoice(photo:photo,current:current?.url==photo.url){choose(photo.url)}
                        }
                    }.padding(2)
                }.frame(height:252)
            }
            if let problem=problem {Text(problem).foregroundColor(.red).lineLimit(2)}
            HStack {
                Button("从访达选择…"){
                    let panel=NSOpenPanel()
                    panel.allowedContentTypes=[.image,.rawImage]
                    if panel.runModal() == .OK,let file=panel.url {choose(file)}
                }
                Spacer()
                if current != nil {Button("恢复默认"){store.setLUTPhoto(nil,for:target);dismiss()}}
            }
        }.padding(20).frame(width:548)
    }
    private func choose(_ url:URL) {
        do {store.setLUTPhoto(try Photo.read(url),for:target);dismiss()}
        catch {problem=error.localizedDescription}
    }
}

// 两个网格及两种详情页都从这里决定显示哪张相片。成品封面不重复套色。
struct LUTArtwork {
    var preset:Preset?
    var photo:Photo?
    var sample:URL?
    var source:CommunityEntry?
    var fallback:Photo?
    var grade:Grade
}

extension Store {
    func artwork(local:Preset?,source:CommunityEntry?,camera:CameraLook?=nil,fallback:Photo?)->LUTArtwork {
        let preset=local ?? camera?.preset
        let pinned=local.flatMap{library.sharedPreview($0)} ?? camera.flatMap{library.previewPhoto(for:$0)}
        // cameraPreview 在后台验证参考原片。失联的临时参考不能让整个网格失去预览。
        let reference=looks.reference.flatMap{$0.url==fallback?.url ? $0:nil}
        let photo=looks.target != nil && local != nil ? reference : (pinned ?? reference)
        let grade=preset.map{previewGrade($0)} ?? Grade()
        return LUTArtwork(preset:preset,photo:photo,sample:local?.sample,source:source,fallback:fallback,grade:grade)
    }
    func cameraArtwork(_ item:CameraLook,fallback:Photo?)->LUTArtwork {
        let p=library.localSource(item)
        return artwork(local:p,source:p.flatMap{localSources[$0.url]},camera:item,fallback:fallback)
    }
}

struct LUTGridImage:View {
    let art:LUTArtwork
    var body:some View {
        if let photo=art.photo,art.preset != nil {graded(photo)}
        else if let url=art.sample,let shot=try? Photo.read(url) {Thumbnail(photo:shot,limit:640)}
        else if let url=art.source?.image {
            CommunityImage(url:url) {phase in
                if let image=phase.image {image.resizable().scaledToFill()}
                else if phase.error != nil {fallback}
                else {Color.clear}
            }
        } else {fallback}
    }
    @ViewBuilder private var fallback:some View {
        if let p=art.preset {
            if let shot=art.fallback {graded(shot)}
            else {PresetSwatch(preset:p)}
        } else {Image(systemName:"photo").foregroundStyle(.tertiary)}
    }
    private func graded(_ shot:Photo)->some View {
        Thumbnail(photo:shot,grade:art.grade,limit:640).id(shot.url)
    }
}

struct LUTDetailImage:View {
    let art:LUTArtwork
    @Binding var ready:Bool
    var independent=false
    var body:some View {
        if let photo=art.photo,art.preset != nil {comparison(photo)}
        else if let url=art.sample,let shot=try? Photo.read(url) {Thumbnail(photo:shot,limit:1500,fit:true)}
        else if let source=art.source,source.image != nil {
            SampleComparison(entry:source,ready:.constant(false),independent:independent).id(source.key)
        } else if let p=art.preset {
            if let shot=art.fallback {comparison(shot,applicable:false)}
            else {
                PresetSwatch(preset:p).aspectRatio(1.5,contentMode:.fit)
                    .clipShape(RoundedRectangle(cornerRadius:8)).frame(maxWidth:.infinity,maxHeight:.infinity)
            }
        }
    }
    private func comparison(_ photo:Photo,applicable:Bool=true)->some View {
        SampleComparison(entry:nil,photo:photo,grade:art.grade,ready:applicable ? $ready:.constant(false),independent:independent).id(photo.url)
    }
}
