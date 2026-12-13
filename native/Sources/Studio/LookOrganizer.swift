import SwiftUI
import UniformTypeIdentifiers

struct LookOrganizer:View {
    @EnvironmentObject var store:Store
    @Environment(\.dismiss) var dismiss
    @State private var list=[Preset]()
    @State private var selected=Set<URL>()
    @State private var query=""
    @State private var collection=""
    @State private var tags=""
    @State private var author=""
    @State private var family=""
    @State private var rename=""
    @State private var sample:URL?
    @State private var similar=[URL:String]()
    @State private var comparing=false
    @State private var searching=false
    @State private var comparison:Photo?
    @State private var message=""
    var visible:[Preset] {
        list.filter{$0.matchesSearch(query)}
    }
    private func move(_ delta:Int) {
        let order=delta<0 ? Array(list.indices):Array(list.indices.reversed())
        for index in order where selected.contains(list[index].url) {
            let to=index+delta
            if list.indices.contains(to),!selected.contains(list[to].url) {list.swapAt(index,to)}
        }
    }
    private func clear<Value>(_ field:WritableKeyPath<Preset,Value?>) {
        for i in list.indices where selected.contains(list[i].url) {list[i][keyPath:field]=nil}
    }
    private var chosen:[Preset] {list.filter{selected.contains($0.url)}}
    private func pick(_ isComparison:Bool) {
        let panel=NSOpenPanel()
        panel.allowedContentTypes=[.image,.rawImage]
        guard panel.runModal() == .OK,let url=panel.url else {return}
        do {
            let photo=try Photo.read(url)
            if isComparison {comparison=photo;comparing=true} else {sample=url}
        } catch {message=error.localizedDescription}
    }
    private var pending:Bool {sample != nil || ![collection,author,tags,family,rename].allSatisfy(\.isEmpty)}
    private var selection:Binding<Set<URL>> {
        Binding(get:{selected},set:{next in
            if selected != next && pending && !selected.isEmpty {apply()}
            selected=next
        })
    }
    private func apply() {
        var index=0
        for i in list.indices where selected.contains(list[i].url) {
            index+=1
            if !collection.isEmpty {list[i].collection=collection}
            if !author.isEmpty {list[i].author=author}
            if !tags.isEmpty {list[i].tags=tags.split(whereSeparator:{" ,，".contains($0)}).map(String.init)}
            if !family.isEmpty {list[i].family=family}
            if let sample=sample {list[i].sample=sample}
            if !rename.isEmpty {list[i].name=rename+(selected.count>1 ? String(format:" %02d",index):"")}
        }
        collection="";author="";tags="";family="";sample=nil;rename="";message="已暂存 \(index) 项"
    }
    private func save() {
        if !selected.isEmpty && pending {apply()}
        let ids=Set(list.map(\.url))
        let new=store.library.presets.filter{!ids.contains($0.url)}
        store.library.presets=Array(list.reversed())+new
        store.saveSoon();dismiss()
    }
    private func manifest() {
        let panel=NSSavePanel()
        panel.nameFieldStringValue="LUT.json"
        guard panel.runModal() == .OK,let url=panel.url else {return}
        do {
            guard url != store.files.manifest,!list.contains(where:{$0.url==url}) else {throw failure("不能覆盖本地库")}
            if pending && !selected.isEmpty {apply()}
            let data=(selected.isEmpty ? list:chosen).map {p in
                ["name":p.name,"author":p.author ?? store.localSources[p.id]?.author ?? "","collection":p.collection ?? "",
                 "tags":p.tags?.joined(separator:",") ?? "","versionGroup":p.family ?? "","id":p.snapshotKey ?? ""]
            }
            try JSONSerialization.data(withJSONObject:data,options:[.prettyPrinted,.sortedKeys]).write(to:url,options:.atomic)
        } catch {message=error.localizedDescription}
    }
    var body:some View {
        VStack(spacing:14) {
            HStack {
                Text("整理 LUT").font(TypeRamp.title)
                Spacer()
                if comparing {Button("返回列表"){comparing=false}}
                else {
                    TextField("搜索名称、集合、版本组或标签",text:$query).frame(width:222)
                    HStack(spacing:0) {
                        Icon("arrow.up","向上移动"){move(-1)}
                        Icon("arrow.down","向下移动"){move(1)}
                    }.disabled(selected.isEmpty || !query.isEmpty)
                    Button("按名称排序"){list.sort{$0.name.localizedStandardCompare($1.name) == .orderedAscending}}
                    Button(searching ? "正在比较…":"查找近似"){
                        searching=true;let items=list
                        Task {
                            similar=await Task.detached(priority:.utility){LUTMatch.similar(items)}.value
                            searching=false;message=similar.isEmpty ? "没有近似项":"\(similar.count) 项效果近似"
                        }
                    }.disabled(searching)
                }
            }
            Divider()
            if comparing,let photo=comparison {
                HStack {
                    ForEach(chosen.prefix(2)) {item in
                        VStack {
                            Thumbnail(photo:photo,grade:Grade(look:item.name,lut:item.url),limit:960,fit:true)
                            Text(item.name)
                        }
                    }
                }
            } else {
                HStack(alignment:.top,spacing:20) {
                    List(visible,selection:selection){item in
                        HStack {
                            PresetChip(url:item.url,width:45)
                            VStack(alignment:.leading,spacing:3) {
                                Text(item.name).lineLimit(1)
                                let details=[item.collection,item.family,item.author,item.tags?.joined(separator:" ")].compactMap{$0}.joined(separator:" · ")
                                if !details.isEmpty {Text(details).foregroundStyle(.secondary).font(TypeRamp.detail).lineLimit(1)}
                            }
                            Spacer()
                            if let partner=similar[item.url] {Text("近似 "+partner).font(TypeRamp.detail).lineLimit(1).foregroundStyle(.secondary)}
                        }.frame(height:37).tag(item.url)
                    }.listStyle(.plain)
                    .onChange(of:query){_ in selection.wrappedValue=selected.intersection(visible.map(\.url))}
                    .contextMenu {
                        Button("清除集合"){clear(\.collection);collection=""}
                        Button("清除标签"){clear(\.tags);tags=""}
                        Button("移出版本组"){clear(\.family);family=""}
                        Button("清除作者"){clear(\.author);author=""}
                        Button("移除样片关联"){clear(\.sample);sample=nil}
                    }
                    if !selected.isEmpty {
                    VStack(alignment:.leading,spacing:12) {
                        let item=selected.count==1 ? chosen.first:nil
                        Text(item?.name ?? "已选 \(selected.count) 项").font(TypeRamp.section).lineLimit(1)
                        Group {
                            TextField(item==nil ? "批量前缀":"名称",text:$rename)
                            TextField("集合",text:$collection)
                            TextField("标签",text:$tags)
                            TextField("版本组",text:$family)
                            TextField("作者",text:$author)
                        }
                        Button(sample?.lastPathComponent ?? "选择样片…"){pick(false)}.lineLimit(1)
                        Button("应用到所选项"){apply()}.disabled(!pending)
                        Divider()
                        if selected.count==1,let family=chosen.first?.family {
                            let related=list.filter{$0.family==family}
                            if related.count==2 {
                                Button("对比同组版本…"){selection.wrappedValue=Set(related.map(\.url));pick(true)}
                            }
                        }
                        if selected.count==2 {Button("同片比较…"){pick(true)}}
                    }.frame(width:205)
                    }
                }
            }
            Divider()
            HStack {
                Button("导出清单…"){manifest()}
                Text(message).foregroundStyle(.secondary).lineLimit(1)
                Spacer();Button("取消"){dismiss()}.keyboardShortcut(.cancelAction)
                Button("完成"){save()}.keyboardShortcut(.defaultAction)
            }
        }.padding(20).frame(width:800,height:522).onAppear {
            list=store.localPresets
            if let current=store.looks.selection,list.contains(where:{$0.url==current}) {selected=[current]}
        }
    }
}
