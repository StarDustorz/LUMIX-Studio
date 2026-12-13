import SwiftUI

struct SlotSheet:View {
    @EnvironmentObject var store:Store
    @Environment(\.dismiss) var dismiss
    let target:CardTarget
    let done:()->Void
    var switchMode:(()->Void)?
    @State private var edit:SlotEdit?
    @State private var selected=Set<URL>()
    @State private var grid=0
    @State private var busy=false
    @State private var prompt=false
    @State private var problem:String?
    @State private var changed=false
    private func apply() {
        guard let snapshot=edit else {return}
        busy=true;problem=nil
        let folder=store.files.root.appendingPathComponent("SlotBackups")
        Task {
            defer {busy=false}
            do {
                try await Task.detached {try snapshot.commit(backupFolder:folder)}.value
                store.info="已校验槽位与映射";dismiss();done()
            } catch {problem=error.localizedDescription}
        }
    }
    private func recover() {
        guard let current=edit else {return}
        let picker=NSOpenPanel()
        picker.directoryURL=store.files.root.appendingPathComponent("SlotBackups")
        picker.allowedContentTypes=[.json];picker.prompt="预览快照"
        guard picker.runModal() == .OK,let url=picker.url else {return}
        busy=true;problem=nil
        Task {
            defer {busy=false}
            do {
                let restored=try await Task.detached {
                    var next=current
                    try next.restoreIndex(from:url)
                    return next
                }.value
                changed=current.order != restored.order || current.mapping != restored.mapping
                edit=restored
                if !changed {problem="顺序和映射与快照一致"}
            } catch {problem=error.localizedDescription}
        }
    }
    private func stage() {
        guard let snapshot=edit else {return}
        busy=true;problem=nil
        let files=store.files,sources=store.localSources
        let items=store.localPresets.filter{selected.contains($0.id)},grid=grid
        Task {
            defer {busy=false}
            do {
                let result=try await Task.detached {
                    var next=snapshot
                    for item in items {
                        do {try next.add(item,grid:grid,files:files,source:sources[item.url])}
                        catch {throw failure(item.name+" · "+error.localizedDescription)}
                    }
                    return next
                }.value
                if result.order==snapshot.order {problem="所选效果已在槽位中"} else {changed=true}
                edit=result;selected.removeAll()
            } catch {problem=error.localizedDescription}
        }
    }
    private func unstage(_ key:String) {
        guard var e=edit,e.additions.removeValue(forKey:key) != nil else {return}
        e.order.removeAll{$0==key};e.mapping[key]=nil
        edit=e
        changed = !e.additions.isEmpty || e.order != initialOrder || e.mapping != initialMapping
    }
    @State private var initialOrder=[String]()
    @State private var initialMapping=[String:String]()
    private func shift(_ index:Int,_ delta:Int) {
        guard var e=edit,e.order.indices.contains(index+delta) else {return}
        e.order.swapAt(index,index+delta);edit=e;changed = !e.additions.isEmpty || e.order != initialOrder || e.mapping != initialMapping
    }
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                if let back=switchMode,!changed {Icon("chevron.left","更换机型"){back()}}
                Text("S5 / S5D · Luminol").font(TypeRamp.title)
                Spacer()
                Text(target.root.lastPathComponent).foregroundStyle(.secondary)
            }
            if let e=edit {
                if !e.issues.isEmpty {
                    DisclosureGroup("待修复 \(e.issues.count) 项") {
                        ScrollView {Text(e.issues.joined(separator:"\n")).textSelection(.enabled)}.frame(maxHeight:75)
                    }
                }
                HStack(alignment:.top,spacing:18) {
                    VStack(alignment:.leading) {
                        Text("本地 LUT").font(TypeRamp.section)
                        List(store.localPresets,selection:$selected){p in
                            HStack {PresetChip(url:p.url);Text(p.name).lineLimit(1)}.tag(p.id)
                        }
                        HStack {
                            Picker("转换",selection:$grid){Text("自动").tag(0);Text("17³").tag(17);Text("33³").tag(33)}.pickerStyle(.segmented)
                            Button("添加到预览"){stage()}.disabled(selected.isEmpty)
                        }
                    }
                    VStack(alignment:.leading) {
                        Text("槽位顺序  \(e.order.count) / \(SlotEdit.capacity)").font(TypeRamp.section)
                        List(Array(e.order.enumerated()),id:\.element){i,name in
                            HStack {
                                Text((name as NSString).deletingPathExtension).font(TypeRamp.detail.monospacedDigit()).foregroundStyle(.secondary).help(name)
                                Text(e.mapping[name]?.components(separatedBy:"\t").dropFirst().first ?? "").lineLimit(1)
                                Spacer()
                                if let bytes=e.additions[name] ?? e.originals[name] {
                                    Text(bytes.count==22660 ? "17³":"33³").font(TypeRamp.detail).foregroundStyle(.secondary)
                                }
                                if e.order.count>1 {
                                    Icon("chevron.up","上移"){shift(i,-1)}.disabled(i==0)
                                    Icon("chevron.down","下移"){shift(i,1)}.disabled(i==e.order.count-1)
                                }
                                if e.additions[name] != nil {Icon("xmark","取消添加"){unstage(name)}}
                            }
                        }
                    }
                }
            } else {Spacer()}
            if let problem=problem {Text(problem).textSelection(.enabled).foregroundStyle(.red).lineLimit(3)}
            HStack {
                if !initialOrder.isEmpty && !changed {Button("从快照恢复顺序…"){recover()}.buttonStyle(Quiet())}
                if busy {ProgressView().controlSize(.small)}
                Spacer()
                Button("取消"){dismiss()}
                Button("写入存储卡…"){prompt=true}.buttonStyle(.borderedProminent).disabled(edit?.order.isEmpty != false || (!changed && edit?.issues.isEmpty != false))
            }
        }.padding(22).frame(width:734,height:516).disabled(busy).interactiveDismissDisabled(busy)
            .task {
                let target=target
                do {
                    let original=try await Task.detached {try SlotEdit(target)}.value
                    initialOrder=original.order;initialMapping=original.mapping;edit=original
                }
                catch {problem=error.localizedDescription}
            }.alert("写入 Luminol 扩展卡？",isPresented:$prompt) {
                Button("取消",role:.cancel){}
                Button("写入"){apply()}
            } message:{
                Text("新增 \(edit?.additions.count ?? 0) 个槽位，更新 S5L.TXT 和 _MAP.TXT。原始数据将备份到 Mac。")
            }
    }
}
