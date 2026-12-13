import SwiftUI
import UniformTypeIdentifiers

// 屏幕图仅保存在窗口会话中。选择外部文件不会把它加入资料库或写回原片。
struct ScreenPhotoPicker:View {
    @EnvironmentObject private var store:Store
    @ObservedObject var session:ModelSession
    @State private var query=""
    @State private var fill:Bool
    @State private var message:String?
    init(session:ModelSession) {
        self.session=session
        _fill=State(initialValue:session.fillingScreen)
    }
    private var photos:[Photo] {
        store.library.photos.reversed().filter {
            !$0.isBundledAsset && (query.isEmpty || $0.name.localizedCaseInsensitiveContains(query))
        }
    }
    var body:some View {
        let results=photos
        VStack(alignment:.leading,spacing:16) {
            HStack {
                Text("屏幕相片").font(TypeRamp.title)
                if session.loadingScreen {ProgressView().controlSize(.small)}
                Spacer()
                Button("取消"){session.choosingScreen=false}
                    .keyboardShortcut(.cancelAction)
            }
            if let current=session.screenPhoto,let image=session.rig.screenImage {
                HStack(spacing:12) {
                    Image(decorative:image,scale:1).resizable().aspectRatio(contentMode:fill ? .fill:.fit)
                        .frame(width:114,height:76).background(.black)
                        .clipShape(RoundedRectangle(cornerRadius:6,style:.continuous))
                    VStack(alignment:.leading,spacing:6) {
                        Text(current.lastPathComponent).font(TypeRamp.control).lineLimit(1).truncationMode(.middle)
                        Button("从屏幕移除"){session.removeScreenPhoto();session.choosingScreen=false}
                            .buttonStyle(.link).font(TypeRamp.detail)
                    }
                    Spacer()
                    if session.fillingScreen != fill {
                        Button("应用"){session.setFill(fill);session.choosingScreen=false}
                            .keyboardShortcut(.defaultAction).disabled(session.loadingScreen)
                    }
                }
            }
            if !store.library.photos.isEmpty {
                // 交给系统搜索框管理面板首焦点和清空按钮，避免把焦点回写到呈现中的窗口。
                PhotoSearch(query:$query).frame(height:27)
                ScrollView {
                    LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:6),count:4),spacing:6) {
                        ForEach(results) {photo in
                            ScreenPhotoChoice(photo:photo,current:photo.id==session.screenPhoto) {select(photo.url)}
                        }
                    }.padding(2)
                }.frame(height:244)
                    .overlay {if results.isEmpty {Text("没有匹配的相片").foregroundStyle(.secondary)}}
            }
            if let message=message {
                Text(message).foregroundColor(.red).font(TypeRamp.detail).lineLimit(2)
            }
            HStack(spacing:12) {
                Button("从访达选择…"){chooseFile()}
                Spacer()
                Picker("显示方式",selection:$fill) {
                    Text("完整显示").tag(false)
                    Text("填满屏幕").tag(true)
                }.pickerStyle(.segmented).labelsHidden().frame(width:165)
            }
        }.padding(22).frame(width:540)
            .background(Color(nsColor:.windowBackgroundColor))
            .onDisappear{if session.loadingScreen {session.cancelScreenRequest()}}
    }
    private func chooseFile() {
        let panel=NSOpenPanel()
        panel.allowedContentTypes=[.image,.rawImage]
        panel.allowsMultipleSelection=false
        panel.prompt="显示"
        guard panel.runModal() == .OK,let url=panel.url else {return}
        select(url)
    }
    private func select(_ url:URL) {
        message=nil
        Task {
            do {try await session.loadScreen(url,fill:fill)}
            catch {message="无法显示这张相片。"+error.localizedDescription}
        }
    }
}

struct ScreenPhotoChoice:View {
    let photo:Photo
    let current:Bool
    let action:()->Void
    @State private var over=false
    @Environment(\.accessibilityReduceMotion) private var reduced
    var body:some View {
        Button(action:action) {
            Thumbnail(photo:photo,limit:320)
                .frame(height:76)
                .clipShape(RoundedRectangle(cornerRadius:6,style:.continuous))
                .overlay(RoundedRectangle(cornerRadius:6,style:.continuous)
                    .strokeBorder(Color.accentColor.opacity(current ? 1:over ? 0.7:0),lineWidth:current ? 3:1.5))
                .overlay(alignment:.topTrailing) {
                    if current {
                        Image(systemName:"checkmark.circle.fill").symbolRenderingMode(.palette)
                            .foregroundStyle(.white,Color.accentColor).padding(5)
                    }
                }.contentShape(Rectangle())
        }.buttonStyle(.plain).help(photo.name).accessibilityLabel(photo.name)
            .accessibilityAddTraits(current ? .isSelected:[])
            .onHover{over=$0}.animation(reduced ? nil:.easeOut(duration:0.11),value:over)
    }
}

struct PhotoSearch:NSViewRepresentable {
    @Binding var query:String
    final class Coordinator:NSObject,NSSearchFieldDelegate {
        var query:Binding<String>
        init(_ query:Binding<String>) {self.query=query}
        func controlTextDidChange(_ notification:Notification) {
            guard let field=notification.object as? NSSearchField else {return}
            query.wrappedValue=field.stringValue
        }
    }
    func makeCoordinator()->Coordinator {Coordinator($query)}
    func makeNSView(context:Context)->NSSearchField {
        let field=NSSearchField()
        field.placeholderString="搜索相片"
        field.sendsSearchStringImmediately=true
        field.delegate=context.coordinator
        return field
    }
    func updateNSView(_ field:NSSearchField,context:Context) {
        if field.stringValue != query {field.stringValue=query}
    }
}

// 从当前窗口呈现 AppKit 文稿表单。让面板焦点与三维视口的 SwiftUI 更新分开。
struct ScreenPhotoSheet:NSViewRepresentable {
    let store:Store
    let presented:Bool
    final class Anchor:NSView {
        weak var store:Store?
        private var sheet:NSPanel?
        private var requested=false
        override func hitTest(_ point:NSPoint)->NSView? {nil}
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window==nil {dismiss()} else if requested {schedule()}
        }
        func request(_ value:Bool) {
            guard requested != value else {return}
            requested=value
            schedule()
        }
        private func schedule() {
            DispatchQueue.main.async {[weak self] in self?.updateSheet()}
        }
        private func updateSheet() {
            guard requested,let owner=window,let store=store,store.modelSession.choosingScreen else {
                dismiss();return
            }
            guard sheet==nil,owner.attachedSheet==nil else {return}
            let session=store.modelSession
            let contents=NSHostingView(rootView:ScreenPhotoPicker(session:session).environmentObject(store))
            let size=contents.fittingSize
            let panel=NSPanel(contentRect:NSRect(origin:.zero,size:size),styleMask:[.titled,.fullSizeContentView],backing:.buffered,defer:false)
            panel.isReleasedWhenClosed=false
            panel.titleVisibility = .hidden
            panel.titlebarAppearsTransparent=true
            panel.title="屏幕相片"
            panel.contentView=contents
            panel.setContentSize(size)
            sheet=panel
            owner.beginSheet(panel) { [weak self,weak panel,weak session] _ in
                guard let self=self,self.sheet===panel else {return}
                self.sheet=nil
                session?.choosingScreen=false
            }
        }
        func dismiss() {
            guard let panel=sheet else {return}
            sheet=nil
            panel.sheetParent?.endSheet(panel)
        }
    }
    func makeNSView(context:Context)->Anchor {Anchor()}
    func updateNSView(_ view:Anchor,context:Context) {
        view.store=store
        view.request(presented)
    }
    static func dismantleNSView(_ view:Anchor,coordinator:()) {view.dismiss()}
}
