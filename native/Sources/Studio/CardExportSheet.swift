import SwiftUI

struct CardExportSheet:View {
    @EnvironmentObject var store:Store
    @Environment(\.dismiss) private var dismiss
    let target:CardTarget
    let done:()->Void
    var defaultModel=""
    var preferSlots=false
    private let extensionMode=CardModel.slots
    @State private var hints=Set<String>()
    @State private var choosing=false
    @State private var initialized=false
    @State private var model=""
    @State private var selected=Set<URL>()
    @State private var labels=[URL:String]()
    @State private var query=""
    @State private var group=""
    @State private var plan:CardTransfer?
    @State private var problem:String?
    @State private var busy=false
    private var candidates:[Preset] {store.localPresets.filter{["cube","vlt"].contains($0.url.pathExtension.lowercased())}}
    private var visible:[Preset] {candidates.filter {p in
        (group.isEmpty || group==p.collection) && p.matchesSearch(query)
    }}
    private var groups:[String] {Array(Set(candidates.compactMap(\.collection))).sorted()}
    private func preview() {
        let chosen=candidates.filter{selected.contains($0.url)}
        let styles=store.localSources.compactMapValues(\.style)
        let labels=labels,target=target,model=model
        busy=true;problem=nil
        Task {
            defer {busy=false}
            do {
                plan=try await Task.detached {
                    try CardTransfer(target:target,model:model,presets:chosen,labels:labels,styles:styles)
                }.value
            } catch {problem=error.localizedDescription}
        }
    }
    private func commit(_ plan:CardTransfer) {
        busy=true;problem=nil
        Task {
            defer {busy=false}
            do {
                try await Task.detached {try plan.commit()}.value
                store.info="已写入并校验 \(plan.pending.count) 个 LUT"
                dismiss();done()
            } catch {problem=error.localizedDescription;self.plan=nil;done()}
        }
    }
    private func select(_ code:String) {
        guard CardModel.allowed(code,on:target) else {return}
        do {try target.check()} catch {problem=error.localizedDescription;return}
        store.cardModels.choose(code,for:target)
        model=code;choosing=false;problem=nil
    }
    private func change() {choosing=true;problem=nil}
    var body:some View {
        Group {
            if !initialized {ProgressView().controlSize(.small).frame(width:734,height:516)}
            else if choosing {chooser}
            else if model==extensionMode {
                SlotSheet(target:target,done:done,switchMode:target.device=="DC-S5D" ? nil:change)
            } else {standard}
        }.task(id:target.id) {
            guard !initialized else {return}
            let card=target
            if card.device==nil && defaultModel.isEmpty {
                hints=(try? await Task.detached(priority:.userInitiated){try CardModel.sources(card)}.value) ?? []
            }
            guard !Task.isCancelled else {return}
            if !defaultModel.isEmpty && CardModel.allowed(defaultModel,on:card) {model=defaultModel}
            else {model=CardModel.initial(card,saved:store.cardModels.saved(card),sources:hints,hasSlots:preferSlots) ?? ""}
            choosing=model.isEmpty
            initialized=true
        }
    }
    private var chooser:some View {
        let permitted=CameraSupport.models.filter{CardModel.allowed($0,on:target)}
        let saved=store.cardModels.saved(target)
        return VStack(alignment:.leading,spacing:16) {
            HStack {
                Text("选择目标机型").font(TypeRamp.title)
                Spacer()
                Text(target.root.lastPathComponent).foregroundStyle(.secondary).lineLimit(1)
            }
            ScrollView {
                VStack(alignment:.leading,spacing:18) {
                    family("实时 LUT",permitted.filter{CameraLUTProfile.profile($0) == .library},saved)
                    family("Log 监看",permitted.filter{CameraLUTProfile.profile($0) != .library},saved)
                    if target.supportsSlots {family("扩展",[extensionMode],saved)}
                }
            }
            if let problem=problem {Text(problem).foregroundStyle(.red)}
            HStack {
                if saved != nil {
                    Button("忘记此卡的机型"){store.cardModels.choose(nil,for:target);model=""}.buttonStyle(Quiet())
                }
                Spacer()
                Button("取消"){dismiss()}.keyboardShortcut(.cancelAction)
            }
        }.padding(24).frame(width:734,height:516)
    }
    @ViewBuilder private func family(_ name:String,_ codes:[String],_ saved:String?)->some View {
        if !codes.isEmpty {
            VStack(alignment:.leading,spacing:5) {
                Text(name).font(TypeRamp.section).foregroundStyle(.secondary)
                LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:12),count:3),spacing:4) {
                    ForEach(codes,id:\.self) {code in
                        Button {select(code)} label:{
                            HStack(spacing:5) {
                                Text(CardModel.label(code)).font(TypeRamp.control)
                                if code==saved {Text("上次").font(TypeRamp.detail).foregroundStyle(.secondary)}
                                else if code==extensionMode && preferSlots {Text("卡内 S5L").font(TypeRamp.detail).foregroundStyle(.secondary)}
                                else if hints.contains(code) || (code==extensionMode && hints.contains("DC-S5D")) {
                                    Text("卡内相片").font(TypeRamp.detail).foregroundStyle(.secondary)
                                }
                                Spacer(minLength:0)
                            }.lineLimit(1).padding(.horizontal,10).frame(height:34).contentShape(Rectangle())
                        }.buttonStyle(Quiet(selected:code==saved))
                    }
                }
            }
        }
    }
    private var standard:some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Text(target.root.lastPathComponent).font(TypeRamp.title)
                Text(target.system.uppercased()).foregroundStyle(.secondary)
                Spacer()
                if (target.device==nil || target.supportsSlots) && plan==nil {
                    Button(action:change) {
                        HStack(spacing:6) {
                            Text(CardModel.label(model))
                            Image(systemName:"arrow.left.arrow.right").font(.caption)
                        }.padding(.horizontal,7).frame(height:28).contentShape(Rectangle())
                    }.buttonStyle(Quiet()).help("更换目标机型")
                } else {Text(model)}
            }
            if let plan=plan {review(plan)} else {selection}
            if let problem=problem {Text(problem).foregroundStyle(.red).lineLimit(2)}
            HStack {
                if busy {ProgressView().controlSize(.small)}
                if let plan=plan {
                    Text("新增 \(plan.pending.count) · 跳过 \(plan.items.count-plan.pending.count)").foregroundStyle(.secondary)
                } else {Text("已选 \(selected.count)").foregroundStyle(.secondary)}
                Spacer()
                Button("取消"){dismiss()}.keyboardShortcut(.cancelAction)
                if let plan=plan {
                    Button("上一步"){self.plan=nil}
                    Button("写入存储卡"){commit(plan)}.disabled(plan.pending.isEmpty).buttonStyle(.borderedProminent)
                } else {
                    Button("预览差异"){preview()}.disabled(selected.isEmpty || model.isEmpty).keyboardShortcut(.defaultAction)
                }
            }
        }.padding(22).frame(width:734,height:516).disabled(busy).interactiveDismissDisabled(busy)
    }
    private var selection:some View {
        VStack(spacing:8) {
            HStack {
                TextField("搜索 LUT",text:$query).frame(maxWidth:180)
                if !groups.isEmpty {
                    Picker("集合",selection:$group) {
                        Text("全部").tag("")
                        ForEach(groups,id:\.self){Text($0).tag($0)}
                    }.frame(width:190)
                }
                Spacer()
                Button("选中当前结果"){selected.formUnion(visible.map(\.url))}
                Button("清空"){selected.removeAll()}
            }
            Divider()
            ScrollView {
                LazyVStack(spacing:4) {
                    ForEach(visible) {p in
                        HStack(spacing:10) {
                            Toggle("",isOn:Binding(get:{selected.contains(p.url)},set:{v in
                                if v {selected.insert(p.url)} else {selected.remove(p.url)}
                            })).labelsHidden().accessibilityLabel(p.name)
                            PresetChip(url:p.url)
                            Text(p.name).lineLimit(1).truncationMode(.middle)
                            Spacer()
                            if selected.contains(p.url) {
                                TextField("卡上名称",text:Binding(get:{labels[p.url] ?? p.name},set:{labels[p.url]=$0})).frame(width:165)
                            }
                            Text(p.url.pathExtension.uppercased()).foregroundStyle(.secondary).frame(width:46)
                        }.frame(height:37)
                    }
                }
            }
        }
    }
    private func review(_ plan:CardTransfer)->some View {
        VStack(alignment:.leading,spacing:8) {
            Text("存储卡根目录").font(TypeRamp.section)
            Divider()
            ScrollView {
                LazyVStack(spacing:6) {
                    ForEach(plan.items) {row in
                        HStack {
                            VStack(alignment:.leading,spacing:3) {
                                Text(row.filename).lineLimit(1)
                                HStack {
                                    if let grid=row.grid {Text("\(grid)³")}
                                    if row.id.pathExtension.lowercased()=="cube" {Text("文件格调 "+(row.style ?? "未声明"))}
                                    if let source=row.community {Text("社区 "+source)}
                                }.font(TypeRamp.detail).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(row.problem ?? "新增").foregroundStyle(row.allowed ? Color.primary:Color.secondary).lineLimit(2)
                        }.frame(minHeight:42)
                    }
                }
            }
        }
    }
}
