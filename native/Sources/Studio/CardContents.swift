import SwiftUI

struct CardContents:View {
    let slots:[Slot]
    let bad:[String]
    let presets:[Preset]
    var exchange:[URL]=[]
    var model:String?=nil
    let add:([URL])->Void
    @State private var results=[URL:ExchangeLUT]()
    var newFiles:[URL] {
        var seen=local
        var files=[URL]()
        for file in exchange {
            if let key=results[file]?.snapshotKey,seen.insert(key).inserted {files.append(file)}
        }
        for slot in slots where seen.insert(slot.snapshotKey).inserted {files.append(slot.url)}
        return files
    }
    @State private var localKeys=[URL:String]()
    @State private var indexed=false
    var local:Set<String> {Set(localKeys.values)}
    var body:some View {
        let known=local, pending=newFiles
        return ScrollView {
            VStack(alignment:.leading,spacing:0) {
                if !bad.isEmpty {
                    Text("未通过校验 · "+bad.joined(separator:"、")).foregroundColor(.orange)
                        .textSelection(.enabled).padding(.bottom,14)
                }
                HStack {
                    Text("卡上 LUT").font(TypeRamp.section)
                    Text("\(slots.count+exchange.count)").font(TypeRamp.reading).foregroundStyle(.secondary)
                    Spacer()
                    if indexed && results.count==exchange.count && pending.count>1 {
                        Button("加入 \(pending.count) 个新 LUT"){add(pending)}.buttonStyle(Quiet()).padding(.horizontal,5)
                    }
                }.frame(height:38)
                Divider()
                if slots.isEmpty && exchange.isEmpty && bad.isEmpty {
                    Text("暂无 LUT").font(TypeRamp.control).foregroundStyle(.secondary).frame(height:54)
                }
                LazyVStack(alignment:.leading,spacing:0) {
                    ForEach(exchange,id:\.self){file in
                        CardLUTRow(file:file,model:model,known:known,add:{add([$0])},result:results[file])
                    }
                    ForEach(slots){slot in
                        HStack(spacing:14) {
                            Text(slot.url.lastPathComponent).font(.system(.callout,design:.monospaced))
                                .frame(width:90,alignment:.leading).foregroundStyle(.secondary)
                            PresetChip(url:slot.url)
                            Text(slot.name).font(TypeRamp.control).lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Text("\(slot.grid)³").foregroundStyle(.secondary).monospacedDigit()
                            CardImportAction(imported:known.contains(slot.snapshotKey)){add([slot.url])}
                        }.frame(height:52)
                    }
                }
            }
        }
        .disabled(!indexed)
        .task(id:presets.map(\.url),priority:.userInitiated) {
            indexed=false
            let list=presets
            let keys=await Task.detached(priority:.userInitiated) {
                var values=[URL:String]()
                for preset in list {values[preset.url]=preset.snapshotKey}
                return values
            }.value
            if !Task.isCancelled {localKeys=keys;indexed=true}
        }
        .task(id:exchange,priority:.utility) {
            results=[:]
            for file in exchange {
                guard let value=await CardLUTReader.shared.read(file), !Task.isCancelled else {return}
                results[file]=value
            }
        }
    }
}

// 串行解码存储卡上的 LUT，避免多张大网格同时读取 USB 卡。切卡或退出时丢弃旧结果。
private actor CardLUTReader {
    static let shared=CardLUTReader()
    func read(_ url:URL)->ExchangeLUT? {
        guard !Task.isCancelled else {return nil}
        return ExchangeLUT(url)
    }
}

private struct CardLUTRow:View {
    let file:URL
    let model:String?
    let known:Set<String>
    let add:(URL)->Void
    let result:ExchangeLUT?
    var body:some View {
        HStack(spacing:14) {
            Text(file.pathExtension.uppercased()).font(TypeRamp.detail).foregroundStyle(.secondary)
                .frame(width:54,alignment:.leading)
            if result?.grid != nil {
                PresetChip(url:file)
            } else {Color.clear.frame(width:60,height:25)}
            Text(file.stem).font(TypeRamp.control).lineLimit(1).truncationMode(.middle).help(file.lastPathComponent)
            Spacer()
            if let result=result {
                if let size=result.grid {
                    if let reason=result.warning(model) {
                        Text((model?.replacingOccurrences(of:"DC-",with:"") ?? "")+" "+reason).font(TypeRamp.detail).foregroundStyle(.secondary)
                    }
                    Text("\(size)³").foregroundStyle(.secondary).monospacedDigit()
                    CardImportAction(imported:known.contains(result.snapshotKey ?? "")){add(file)}
                } else {
                    Text("无法读取").font(TypeRamp.control).foregroundStyle(.secondary)
                }
            } else {
                Text("读取中…").font(TypeRamp.detail).foregroundStyle(.secondary)
            }
        }.frame(height:52)

    }
}


private struct CardImportAction:View {
    let imported:Bool
    let add:()->Void
    var body:some View {
        Group {
            if imported {Text("已在本地").font(TypeRamp.detail).foregroundStyle(.secondary)}
            else {Button("加入 LUT 库",action:add).controlSize(.small)}
        }.frame(width:94,alignment:.trailing)
    }
}
