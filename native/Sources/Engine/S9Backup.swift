import Foundation

// 保留相机返回的字节。文件名仅用于浏览，原始名称与协议编号以 slots.json 为准。
struct S9Backup {
    let rows:[Entry]
    let directory:URL
    let users:[Entry]
    init(_ rows:[Entry],parent:URL,allowEmpty:Bool=false)throws {
        let fs=FileManager.default
        let folder=parent.resolvingSymlinksInPath()
        let v=try folder.resourceValues(forKeys:[.volumeIsInternalKey,.volumeIsLocalKey,.isDirectoryKey])
        let sys=try fs.attributesOfFileSystem(forPath:"/System/Volumes/Data")[.systemNumber] as? NSNumber
        let dst=try fs.attributesOfFileSystem(forPath:folder.path)[.systemNumber] as? NSNumber
        guard v.isDirectory==true,v.volumeIsLocal==true,v.volumeIsInternal==true || (sys != nil && sys==dst)
        else {throw failure("请选择 Mac 上的文件夹")}
        self.rows=rows
        users=rows.filter(\.exportable)
        guard allowEmpty || !users.isEmpty,Set(rows.map(\.position)).count==rows.count else {throw failure("没有可备份的用户 LUT")}
        let date=DateFormatter()
        date.locale=Locale(identifier:"en_US_POSIX");date.dateFormat="yyyyMMdd-HHmmss"
        directory=folder.appendingPathComponent("S9 LUT "+date.string(from:Date())+"-"+UUID().uuidString.prefix(4),isDirectory:true)
        try fs.createDirectory(at:directory,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
    }
    static func filename(_ e:Entry)->String {
        var label=e.name
        if ["cube","vlt"].contains((label as NSString).pathExtension.lowercased()) {
            label=(label as NSString).deletingPathExtension
        }
        label=label.components(separatedBy:CharacterSet(charactersIn:"/:\\").union(.controlCharacters)).joined(separator:"-")
        while label.utf8.count>200 {label.removeLast()}
        return String(format:"%02d ",e.position)+label+".cube"
    }
    func save(_ bytes:Data,entry:Entry)throws->String {
        guard entry.exportable,users.contains(entry) else {throw Fault.protectedEntry}
        let filename=Self.filename(entry)
        let target=directory.appendingPathComponent(filename)
        try bytes.write(to:target,options:.withoutOverwriting)
        guard try Data(contentsOf:target)==bytes else {throw failure("LUT 回读失败")}
        _=try colorCube(target)
        return contentHash(bytes)+"  "+filename
    }
    func finalize(_ hashes:[String],current:[Entry])throws {
        guard rows==current,hashes.count==users.count else {throw failure("机内目录已变化，请重新读取")}
        let encoder=JSONEncoder()
        encoder.outputFormatting=[.prettyPrinted,.sortedKeys]
        try encoder.encode(rows).write(to:directory.appendingPathComponent("slots.json"),options:.withoutOverwriting)
        try Data((hashes.joined(separator:"\n")+"\n").utf8).write(to:directory.appendingPathComponent("SHA256SUMS.txt"),options:.withoutOverwriting)
    }
}
