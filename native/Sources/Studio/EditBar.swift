import SwiftUI

extension Store {
    func toggleSidebar() {
        if editing {session.focusMode=false;session.layersVisible.toggle()}
        else {showSidebar.toggle()}
    }
    func toggleFocus() {
        guard editing else {return}
        clearPreview()
        framing=nil;session.focusMode.toggle()
    }
    func toggleInspector() {
        clearPreview()
        framing=nil;session.focusMode=false;session.inspectorVisible.toggle()
    }
    func fitCanvas() {session.zoom=1;session.pan = .zero}
}

// 标题栏和下方的三列共用宽度。图层栏收起时仍为窗口按钮保留独立空间。
struct EditorColumns {
    let width:CGFloat
    var layers:CGFloat {min(226,max(200,(width*0.16).rounded()))}
    var inspector:CGFloat {min(320,max(296,(width*0.235).rounded()))}
}

struct EditBar:View {
    @EnvironmentObject var store:Store
    let p:Project
    let columns:EditorColumns
    @State private var renaming=false
    @State private var draft=""
    var body:some View {
        HStack(spacing:12) {
            if store.batch != nil {
                Button("取消"){store.batch=nil}.buttonStyle(Quiet()).help("取消  Esc")
            } else {back}
            HStack(spacing:2) {
                Icon("arrow.uturn.backward","撤销  ⌘Z"){store.history(redo:false)}.disabled(store.past.isEmpty)
                Icon("arrow.uturn.forward","重做  ⇧⌘Z"){store.history(redo:true)}.disabled(store.future.isEmpty)
            }
            Spacer(minLength:6)
            if let draft=store.batch {
                Text(p.name).font(TypeRamp.control).lineLimit(1).truncationMode(.middle)
                if draft.count>1 {
                    Text("\(draft.index+1) / \(draft.count)").monospacedDigit().foregroundStyle(.secondary)
                }
            } else {document}
            Spacer(minLength:6)
            if store.framing==nil {
                Button("对比"){store.session.compare.toggle()}
                    .buttonStyle(Quiet(selected:store.session.compare)).help("对比  S")
            }
            Button((store.batch?.count ?? 0)>1 ? "导出 \(store.batch?.count ?? 0) 张":"导出") {
                store.clearPreview()
                if let draft=store.batch {store.exportPhotos(draft.results)}
                else {store.showExport=true}
            }.buttonStyle(Quiet()).disabled(store.outputCount>0)
            if store.batch != nil {Button("完成"){store.saveBatch()}.buttonStyle(Primary())}
        }.padding(.leading,86).padding(.trailing,18).frame(height:52)
    }
    private var back:some View {
        let label=store.navigation.backLabel
        return Button {store.leaveEditor()} label:{
            HStack(spacing:5) {
                Image(systemName:"chevron.left").font(.system(size:13,weight:.medium))
                Text(label).font(TypeRamp.control)
            }.padding(.horizontal,9).frame(height:32).contentShape(Rectangle())
        }.buttonStyle(Quiet()).disabled(!store.navigation.canGoBack)
            .fixedSize().help("返回"+label).accessibilityLabel("返回"+label)
            .accessibilityIdentifier("editor.back")
    }
    private var document:some View {
        Group {
            if renaming {
                TextField("作品名称",text:$draft).textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.center).focused($editingName)
                    .onAppear {editingName=true}
                    .onSubmit {commitName()}.onExitCommand {renaming=false}
                    .onChange(of:editingName){if !$0 {renaming=false}}
            } else {
                Button {draft=p.name;renaming=true} label:{
                    Text(p.name).font(TypeRamp.section).lineLimit(1).truncationMode(.middle)
                        .padding(.horizontal,8).frame(height:30)
                }.buttonStyle(Quiet()).help("重命名")
                    .contextMenu {
                        Button("替换相片…"){store.importPictures(replace:store.slot)}
                        Button("追加相片…"){store.importPictures(append:true)}
                        Divider()
                        PageActions(p:p)
                    }
            }
        }.frame(maxWidth:min(226,max(106,columns.width-934)))
    }
    @FocusState private var editingName:Bool
    private var name:String {draft.trimmingCharacters(in:.whitespacesAndNewlines)}
    private func commitName() {
        guard !name.isEmpty else {return}
        store.edit{$0.name=name};renaming=false
    }
}
