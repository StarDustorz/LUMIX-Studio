import Foundation

// 格调只用于生成机内标题。社区标注不能改写 CUBE 声明和 S5L 的格调字节。
enum CameraTitle {
    static let aliases=["V-LOG":1,"V_LOG":1,"STANDARD":2,"NATURAL":3,"VIVID":4,"SCENERY":7,"LANDSCAPE":7,"PORTRAIT":8,"LIKE709":15,"HLG":16,"2100HLGF":16]
    static func code(_ style:String)->Int? {
        let tag=style.trimmingCharacters(in:.whitespacesAndNewlines).uppercased()
        return SlotBaker.tags.firstIndex(of:tag) ?? aliases[tag]
    }
    static func fit(_ text:String,bytes:Int)->String {
        var left=bytes,result=""
        for ch in text {
            left-=String(ch).utf8.count
            if left<0 {break}
            result.append(ch)
        }
        return result.trimmingCharacters(in:.whitespacesAndNewlines)
    }
    static func make(_ name:String,declared:String?,community:String?=nil,limit:Int=255)->String {
        var base=name.trimmingCharacters(in:.whitespacesAndNewlines)
        if let tag=declared ?? community,let index=code(tag),index>0 {
            let canonical=SlotBaker.tags[index]
            // 已经带有同义前缀时只保留一份。保留标题正文中的短横线。
            let prefixes=[canonical]+aliases.compactMap{$0.value==index ? $0.key:nil}
            while let old=prefixes.first(where:{base.uppercased().hasPrefix($0+"-")}) {
                base=String(base.dropFirst(old.count+1)).trimmingCharacters(in:.whitespaces)
            }
            base=canonical+"-"+(base.isEmpty ? "LUT":base)
        }
        return fit(base,bytes:limit)
    }

    // 只为选择页读取文件头。真正提交时仍按同一份待上传数据重新解析、判重。
    static func preview(_ preset:Preset,community:String?)->String {
        let file=preset.url
        guard file.pathExtension.lowercased()=="cube",!file.isLink,
              (try? file.resourceValues(forKeys:[.isRegularFileKey]))?.isRegularFile==true,
              let handle=try? FileHandle(forReadingFrom:file) else {return preset.name}
        defer {try? handle.close()}
        guard let bytes=try? handle.read(upToCount:65536) else {return preset.name}
        let style=CubeStyle(bytes)
        guard style.issue==nil else {return preset.name}
        return make(preset.name,declared:style.declared,community:community)
    }
}
