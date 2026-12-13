import Foundation
import CryptoKit

// 归档只包含相机预设与插件，不扫描 DCIM。恢复只向空位置新增目录。
struct CardArchive: Codable {
    struct File: Codable, Equatable {
        let name: String
        let sha256: String
    }
    let date: Date
    let entries: [File]
    var version:Int?=nil
    static let folders = ["LUT","MODS"]

    static func inventory(_ root: URL,includeRoot:Bool=true) throws -> [File] {
        var files:[File]=[]
        let manager=FileManager.default
        for folder in folders {
            let base=root.appendingPathComponent(folder)
            guard !base.isLink else {throw failure("备份目录包含符号链接")}
            if !manager.fileExists(atPath:base.path){ continue }
            var walkError:Error?
            guard let walk=manager.enumerator(at:base,includingPropertiesForKeys:[.isRegularFileKey,.isDirectoryKey],
                errorHandler:{_,error in walkError=error;return false}) else {throw failure("无法列出存储卡内容")}
            for case let url as URL in walk {
                guard !url.isLink else {throw failure("无法归档符号链接")}
                let attrs=try url.resourceValues(forKeys:[.isRegularFileKey,.isDirectoryKey])
                if attrs.isDirectory==true {continue}
                guard attrs.isRegularFile==true else {throw failure("存储卡包含无法归档的条目")}
                let handle=try FileHandle(forReadingFrom:url)
                defer {try? handle.close()}
                var hash=SHA256()
                while let piece=try handle.read(upToCount:1024*1024),!piece.isEmpty { hash.update(data:piece) }
                let name=([folder]+url.pathComponents.dropFirst(base.pathComponents.count)).joined(separator:"/")
                files.append(File(name:name,sha256:hash.finalize().map{String(format:"%02x",$0)}.joined()))
            }
            if let error=walkError {throw error}
        }
        if includeRoot {
            for url in try Card(root:root).exchangeFiles() {
                let input=try FileHandle(forReadingFrom:url)
                defer {try? input.close()}
                var digest=SHA256()
                while let bytes=try input.read(upToCount:1<<20),!bytes.isEmpty {digest.update(data:bytes)}
                files.append(File(name:url.lastPathComponent,sha256:digest.finalize().map{String(format:"%02x",$0)}.joined()))
            }
        }
        return files.sorted{$0.name<$1.name}
    }

    static func create(from card:Card,in parent:URL) throws -> URL {
        let manager=FileManager.default
        let data=try inventory(card.root)
        guard !data.isEmpty else {throw failure("没有可备份的 LUT 或 MODS 文件")}
        let base=parent.resolvingSymlinksInPath().standardizedFileURL
        guard !base.pathComponents.starts(with:card.root.resolvingSymlinksInPath().standardizedFileURL.pathComponents)
            else {throw failure("请选择存储卡以外的备份目录")}
        let destination=base.appendingPathComponent("LUMIX-"+String(UUID().uuidString.prefix(10)))
        try manager.createDirectory(at:destination,withIntermediateDirectories:false)
        do {
            for folder in folders where data.contains(where:{$0.name.hasPrefix(folder+"/")}) {
                try manager.copyItem(at:card.root.appendingPathComponent(folder),to:destination.appendingPathComponent(folder))
            }
            for entry in data where !entry.name.contains("/") {
                try manager.copyItem(at:card.root.appendingPathComponent(entry.name),to:destination.appendingPathComponent(entry.name))
            }
            guard try inventory(destination)==data else {throw failure("备份校验未通过")}
            let record=CardArchive(date:Date(),entries:data,version:2)
            try JSONEncoder().encode(record).write(to:destination.appendingPathComponent("archive.json"),options:.atomic)
            return destination
        } catch {
            try? manager.removeItem(at:destination)
            throw error
        }
    }

    static func restore(from directory:URL,to card:Card,identity:CardTarget?=nil) throws {
        try identity?.check()
        let manager=FileManager.default
        let record=try JSONDecoder().decode(CardArchive.self,from:Data(contentsOf:directory.appendingPathComponent("archive.json")))
        guard record.version==nil || record.version==2 else {throw failure("不支持的备份版本")}
        let data=try inventory(directory,includeRoot:record.version==2)
        guard !data.isEmpty,record.entries==data else {throw failure("备份内容与清单不符")}
        let names=folders.filter { folder in data.contains(where:{$0.name.hasPrefix(folder+"/")}) } + data.map(\.name).filter{!$0.contains("/")}
        let existing=try manager.contentsOfDirectory(atPath:card.root.path).map{$0.lowercased()}
        guard !names.contains(where:{existing.contains($0.lowercased())}) else {throw failure("目标已有同名项目，未恢复")}
        guard !card.root.isLink, names.allSatisfy({ !manager.fileExists(atPath:card.root.appendingPathComponent($0).path) }) else {
            throw failure("目标卡已有同名目录。请使用空卡，以保留现有文件。")
        }
        let tmp=card.root.appendingPathComponent(".restore-"+UUID().uuidString)
        try identity?.check()
        try manager.createDirectory(at:tmp,withIntermediateDirectories:false)
        defer {if identity==nil || (try? identity!.check()) != nil {try? manager.removeItem(at:tmp)}}
        for name in names {
            try identity?.check()
            try manager.copyItem(at:directory.appendingPathComponent(name),to:tmp.appendingPathComponent(name))
        }
        guard try inventory(tmp)==data else {throw failure("恢复校验失败")}
        var moved:[String]=[]
        do {
            for name in names {
                try identity?.check()
                try manager.moveItem(at:tmp.appendingPathComponent(name),to:card.root.appendingPathComponent(name))
                moved.append(name)
            }
        } catch {
            try identity?.check()
            for name in moved.reversed() { try? manager.moveItem(at:card.root.appendingPathComponent(name),to:tmp.appendingPathComponent(name)) }
            throw error
        }
    }
}
