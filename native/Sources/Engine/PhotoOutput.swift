import Foundation

struct PhotoOutput {
    struct Result {
        var files=[URL]()
        var failures=[String]()
        var cancelled=false
    }
    // 一个文件完成后再创建下一幅的渲染上下文。临时文件与目标在同一个卷内。
    static func run(_ projects:[Project],folder:URL,format:Output,
                    progress:@escaping (Int)->Void) ->Result {
        var report=Result()
        let fm=FileManager.default
        for (offset,p) in projects.enumerated() {
            if Task.isCancelled {report.cancelled=true;break}
            do {
                let file=try autoreleasepool { () throws->URL in
                    let temp=folder.appendingPathComponent("."+UUID().uuidString+"."+format.rawValue)
                    defer {try? fm.removeItem(at:temp)}
                    try p.validate()
                    let source=p.page.items.compactMap(\.source).first ?? 0
                    let name=[p.photos[source].url.stem,p.grades[source].look=="原图" ? "":p.grades[source].look,
                              p.template=="原幅" ? "":p.template].filter{!$0.isEmpty}.joined(separator:" - ")
                    var stem=String(name.replacingOccurrences(of:"/",with:"-").replacingOccurrences(of:":",with:"-").prefix(90))
                    while stem.utf8.count>226 {stem.removeLast()}
                    if stem.isEmpty {stem="相片"}
                    if stem.first=="." {stem="相片 "+stem}
                    let scale=p.template=="原幅" ? 1:min(2,max(1,Int(7000/max(p.page.w,p.page.h))))
                    try format.export(p,at:temp,scale:scale)
                    try Task.checkCancellation()
                    for index in 1...10000 {
                        let target=folder.appendingPathComponent(stem+(index==1 ? "":" \(index)")+"."+format.rawValue)
                        if fm.fileExists(atPath:target.path) || target.isLink {continue}
                        try fm.moveItem(at:temp,to:target)
                        return target
                    }
                    throw failure("重名文件过多")
                }
                report.files.append(file)
            } catch is CancellationError {report.cancelled=true;break}
            catch {report.failures.append(p.name+" · "+error.localizedDescription)}
            progress(offset+1)
        }
        return report
    }
}
