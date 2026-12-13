import SwiftUI

struct BrowsePreview:View {
    @EnvironmentObject private var store:Store
    let photo:Photo
    var project:Project?
    var limit:Int
    var fit=false
    @State private var image:CGImage?
    @State private var state:PhotoPreviews.State?
    @State private var token=UUID()
    private struct Key:Equatable {
        let url:URL,project:Project?,tier:Int,generation:Int
    }
    var body:some View {
        let request=PreviewRequest(photo,limit:limit,project:project)
        GeometryReader {g in
            if let bitmap=image {
                Image(decorative:bitmap,scale:1).resizable().aspectRatio(contentMode:fit ? .fit:.fill)
                    .frame(width:g.size.width,height:g.size.height).clipped()
            } else {
                Color.secondary.opacity(state==nil ? 0.04:0.09)
                    .overlay {if state == .failed {Image(systemName:"exclamationmark.triangle").foregroundStyle(.secondary)}}
            }
        }.help(state == .offline ? "原片未连接":state == .failed ? "相片解码失败":photo.name)
        .task(id:Key(url:photo.url,project:project,tier:request.tier,generation:store.volumeGeneration)) {
            let id=UUID();token=id;state=nil
            let result=await PhotoPreviews.shared.load(request) {bitmap in
                if token==id {image=bitmap}
            }
            guard !Task.isCancelled,token==id else {return}
            if result.state != .ready {state=result.state}
            if image !== result.frame?.image {image=result.frame?.image}
            if !store.browsingCard && project==nil && (photo.raw==nil || result.state == .offline) {store.availability.record(photo.url,result.state)}
        }
        .onDisappear {token=UUID();image=nil}
    }
}

@MainActor final class GalleryAvailability:ObservableObject {
    @Published var offline=Set<URL>()
    func record(_ url:URL,_ state:PhotoPreviews.State) {
        if state == .offline {
            if !offline.contains(url) {offline.insert(url)}
        } else if state == .ready && offline.contains(url) {offline.remove(url)}
    }
}

struct MissingPhotos:View {
    @ObservedObject var status:GalleryAvailability
    @EnvironmentObject private var store:Store
    var body:some View {
        if !status.offline.isEmpty {
            Button("定位原片…"){store.locatePhotos()}.buttonStyle(Quiet()).disabled(store.progress != nil || store.readOnly)
        }
    }
}

extension Store {
    func checkOriginals() async {
        let shots=photoLibrary.sources,files=files
        let check=Task.detached(priority:.utility){PhotoEvidence.missing(shots)}
        let missing=await withTaskCancellationHandler(operation:{await check.value},onCancel:{check.cancel()})
        guard !Task.isCancelled else {return}
        availability.offline=missing
        guard !readOnly else {return}
        // 先呈现可见内容。切换工作区会取消尚未完成的旧库索引。
        try? await Task.sleep(nanoseconds:2_000_000_000)
        guard !Task.isCancelled else {return}
        let work=Task.detached(priority:.background){await EvidenceWriter.shared.update(shots,files)}
        await withTaskCancellationHandler(operation:{await work.value},onCancel:{work.cancel()})
    }
    func locatePhotos() {
        guard !readOnly,progress==nil,!editing,batch==nil else {return}
        let panel=NSOpenPanel()
        panel.canChooseDirectories=true;panel.canChooseFiles=false;panel.prompt="查找原片"
        guard panel.runModal() == .OK,let folder=panel.url else {return}
        flush()
        let old=library,shots=photoLibrary.sources,files=files
        progress="正在核对原片"
        Task {
            defer {progress=nil}
            do {
                let link=try await Task.detached(priority:.userInitiated){try PhotoEvidence.read(files).plan(shots,under:folder)}.value
                guard !link.links.isEmpty else {throw failure("没有找到可核实的离线原片。请选择包含原片和配对 RAW 的文件夹。")}
                guard library==old else {throw failure("资料库已变化，请重新定位")}
                let alert=NSAlert()
                alert.messageText="重新关联 \(link.links.count) 张相片？"
                alert.informativeText=folder.path
                alert.addButton(withTitle:"重新关联");alert.addButton(withTitle:"取消")
                guard alert.runModal() == .alertFirstButtonReturn else {return}
                let next=try await Task.detached(priority:.userInitiated){try link.applying(to:old)}.value
                guard library==old,!editing,batch==nil else {throw failure("资料库已变化，请重新定位")}
                try RelinkBackup.commit(old,next,in:files)
                adopt(next,paths:Dictionary(uniqueKeysWithValues:link.links.map{($0.original.url,$0.url)}))
                info="已重新关联 \(link.links.count) 张相片"
            } catch {self.error=error.localizedDescription}
        }
    }
    func undoLocate() {
        guard !readOnly,progress==nil,!editing,batch==nil else {return}
        flush()
        do {
            let before=try RelinkBackup.rollback(library,in:files)
            let old=Dictionary(before.photos.map{($0.previewIdentity,$0.url)},uniquingKeysWith:{a,_ in a})
            var paths=[URL:URL]()
            for photo in library.photos {paths[photo.url]=old[photo.previewIdentity]}
            adopt(before,paths:paths)
            info="已恢复定位前的引用"
        } catch {self.error=error.localizedDescription}
    }
    private func adopt(_ result:Library,paths:[URL:URL]) {
        func update(_ input:GalleryState)->GalleryState {
            var output=input
            output.preview=false
            output.selected=output.selected.map{paths[$0] ?? $0}
            output.anchor=output.anchor.map{paths[$0] ?? $0}
            output.cursor=output.cursor.map{paths[$0] ?? $0}
            return output
        }
        library=result
        allPhotos=update(allPhotos);starred=update(starred)
        if let shot=looks.reference,let url=paths[shot.url] {looks.reference=result.photos.first{$0.url==url}}
        volumeGeneration+=1
    }
}
