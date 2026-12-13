import Foundation
import SQLite3

// 仅供独立迁移校验使用。将 SQLite 主库和尚未并入的 WAL 复制到
// 临时目录，任何共享内存文件或恢复写操作都只发生在临时副本。
enum Legacy {
    struct Result {
        var photos:[Photo]=[]
        var presets:[Preset]=[]
        var skipped=0
        var recipes=0
    }
    static func read(_ folder: URL, into files:LibraryFiles) throws -> Result {
        let fm=FileManager.default
        var result=Result()
        let db=folder.appendingPathComponent("library.db")
        let lut=folder.appendingPathComponent("LUT")
        let temp=fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at:temp,withIntermediateDirectories:true)
        defer { try? fm.removeItem(at:temp) }
        if fm.fileExists(atPath:db.path) {
            let parts=[db,folder.appendingPathComponent("library.db-wal")]
            let before=parts.map{try? fileKey($0)}
            for path in parts where fm.fileExists(atPath:path.path) {
                guard !path.isLink else { throw failure("请直接选择旧版数据目录") }
                try fm.copyItem(at:path,to:temp.appendingPathComponent(path.lastPathComponent))
            }
            guard before==parts.map({try? fileKey($0)}) else {throw failure("旧图库正在变化，请停止旧版扫描后重试。")}
            var handle:OpaquePointer?
            defer { sqlite3_close(handle) }
            guard sqlite3_open_v2(temp.appendingPathComponent("library.db").path,&handle,SQLITE_OPEN_READONLY,nil)==SQLITE_OK else {
                throw failure("无法打开旧版图库副本")
            }
            var statement:OpaquePointer?
            defer { sqlite3_finalize(statement) }
            let sql="SELECT abs_path,paired_path,starred,has_edits FROM assets ORDER BY date_taken DESC"
            guard sqlite3_prepare_v2(handle,sql,-1,&statement,nil)==SQLITE_OK else {throw failure("无法识别旧版图库结构")}
            var code=sqlite3_step(statement)
            while code==SQLITE_ROW {
                defer {code=sqlite3_step(statement)}
                let path=sqlite3_column_text(statement,0).map{String(cString:$0)} ?? ""
                guard path.hasPrefix("/"),var photo=try? Photo.read(URL(fileURLWithPath:path)) else {result.skipped+=1;continue}
                if let paired=sqlite3_column_text(statement,1),String(cString:paired).hasPrefix("/") {
                    photo.raw=URL(fileURLWithPath:String(cString:paired))
                }
                photo.favorite=sqlite3_column_int(statement,2) != 0
                if sqlite3_column_int(statement,3) != 0 {result.recipes+=1}
                result.photos.append(photo)
            }
            if code != SQLITE_DONE {throw failure("无法完整读取旧版索引")}
        }
        if !lut.isLink && fm.fileExists(atPath:lut.path) {
            let entries=try fm.contentsOfDirectory(at:lut,includingPropertiesForKeys:nil,options:.skipsHiddenFiles)
            for url in entries where !url.isLink && ["s5l","cube"].contains(url.pathExtension.lowercased()) {
                do {
                    let name=url.pathExtension.lowercased()=="s5l" ? try Slot.read(url).name : url.stem
                    result.presets.append(Preset(name:name,url:try files.storeLUT(url)))
                } catch {result.skipped+=1}
            }
        }
        guard !result.photos.isEmpty || !result.presets.isEmpty else {throw failure("未找到可读取的旧版图库或 LUT。请检查原片是否在线。")}
        return result
    }
}
