import SwiftUI

struct ExportView:View {
    @EnvironmentObject var store:Store
    @Environment(\.dismiss) var dismiss
    @State private var format=Output.jpg
    @State private var scale=1
    private var missing:(page:Int,layer:Int)? {
        guard var project=store.current,format != .json else {return nil}
        let indices=format == .pdf ? Array(project.pages.indices):[project.index]
        for index in indices {
            project.index=index
            if let layer=project.missingCamera {return (index,layer)}
        }
        return nil
    }
    var body:some View {
        VStack(alignment:.leading,spacing:19) {
            Text("导出作品").font(.title2.bold())
            Picker("文件格式",selection:$format) {ForEach(Output.allCases,id:\.self) { Text($0.rawValue.uppercased()).tag($0) }}.pickerStyle(.segmented)
            if format != .json {
                Picker("输出倍率",selection:$scale) {ForEach(1...4,id:\.self){Text("\($0)×").tag($0)}}.pickerStyle(.segmented)
            }
            if let p=store.current {
                Text(format == .json ? "设计文件保存编辑参数与本机原片路径。" :
                        format == .pdf ? "合并全部 \(p.pages.count) 页" : "当前页   ·   \(Int(p.page.w)*scale) × \(Int(p.page.h)*scale) px")
                    .foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button("取消"){dismiss()}.keyboardShortcut(.cancelAction)
                if let target=missing {
                    Button("选择机型…"){
                        dismiss()
                        if let project=store.current {
                            store.stepPage(target.page-project.index)
                            store.session.focusMode=false
                            store.selectLayer(target.layer)
                        }
                    }.keyboardShortcut(.defaultAction)
                } else {
                    Button("选择位置…"){dismiss(); DispatchQueue.main.async {store.export(format,scale)} }.keyboardShortcut(.defaultAction)
                }
            }
        }.padding(28).frame(width:420)
    }
}
