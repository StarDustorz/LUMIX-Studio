import Foundation

// DC-S9 2.1 Lab USB。仅由校验过当前目录的会话提交，协议来源见 Notices/lumix-lut-tools.txt。
struct S9Packet {
    let operation:Int
    let parameter:Int?
    let body:Data?
    func command(_ id:Int)->Data {
        var data=Data()
        data.put(parameter==nil ? 12:16);data.put(1,2);data.put(operation,2);data.put(id)
        if let parameter=parameter {data.put(parameter)}
        return data
    }
}

struct S9Upload {
    let source:URL
    var name:String
    let data:Data
    let cube:ColorCube
    let style:String?
    init(_ url:URL,name:String,automatic:Bool=false,community:String?=nil)throws {
        guard url.pathExtension.lowercased()=="cube",!url.isLink,
              let length=try url.resourceValues(forKeys:[.fileSizeKey]).fileSize,(1...9437184).contains(length) else {throw failure("请选择 9 MB 以内的 CUBE 文件")}
        source=url
        data=try Data(contentsOf:url)
        guard data.count==length,!data.contains(0) else {throw failure("文件长度或编码异常")}
        let declaration=CubeStyle(data)
        guard declaration.issue==nil else {throw failure("格调声明异常")}
        style=declaration.declared
        self.name=automatic ? CameraTitle.make(name,declared:declaration.declared,community:community):name
        cube=try decodeCube(data)
        guard (2...33).contains(cube.size) else {throw failure("S9 需使用 2 至 33 点网格")}
    }
    func verify(_ bytes:Data)throws {
        let actual=try decodeCube(bytes)
        let returned=CubeStyle(bytes)
        try verify(actual,declared:returned.declared,invalid:returned.issue != nil)
    }
    func verify(_ actual:ColorCube,declared:String?,invalid:Bool=false)throws {
        guard actual.size==cube.size,actual.data.count==cube.data.count else {
            throw failure("「\(name)」已写入，机内网格为 \(actual.size)³，原文件为 \(cube.size)³")
        }
        guard actual.minimum==cube.minimum,actual.maximum==cube.maximum else {throw failure("「\(name)」已写入，机内输入范围与原文件不同")}
        guard !invalid,declared==style else {
            throw failure("「\(name)」已写入，机内格调为 \(declared ?? "未指定")，原文件为 \(style ?? "未指定")")
        }
        let error=cube.data.withUnsafeBytes {a in actual.data.withUnsafeBytes {b in
            zip(a.bindMemory(to:Float.self),b.bindMemory(to:Float.self)).reduce(Float(0)){max($0,abs($1.0-$1.1))}
        }}
        guard error<=0.001 else {throw failure("「\(name)」已写入，机内颜色与原文件有偏差")}
    }
}

enum S9Change {
    case upload(S9Upload,Int,replace:Bool)
    case rename(Int,String)
    case move(Int,Int)
    case delete(Set<Int>)
    static func nameBytes(_ value:String)throws->Data {
        let bytes=Data(value.utf8)
        guard (1...255).contains(bytes.count),bytes.allSatisfy({(32...126).contains($0)}),
              value==value.trimmingCharacters(in:.whitespaces),!value.contains("/"),!value.contains("\\") else {
            throw failure("名称请使用 1 至 255 个英文字符、数字或符号，去掉首尾空格和斜杠")
        }
        return bytes+Data(repeating:0,count:256-bytes.count)
    }
    static func checkCatalog(_ raw:Data)throws->[Entry] {
        let rows=try Read.entries(raw)
        guard raw.count==9+41*272,Int(raw[8])==rows.count,rows.first?.position==0,rows.first?.kind==1,
              rows.dropFirst().first?.position==1,rows.dropFirst().first?.kind==2,
              rows.dropFirst(2).allSatisfy(\.exportable) else {throw failure("目录布局或固定项有变，已禁止写入")}
        for i in 0...40 {
            let offset=9+272*i
            guard raw.le(offset,2)==i else {throw failure("槽位编号不连续")}
            if !rows.contains(where:{$0.position==i}) {
                guard raw.le(offset+260,2)==3,raw[offset+2..<offset+258].allSatisfy({$0==0}) else {throw failure("未能确认空槽位")}
            }
        }
        return rows
    }
    func packets(_ rows:[Entry])throws->[S9Packet] {
        func user(_ i:Int)->Bool {rows.contains{$0.position==i && $0.exportable}}
        func label(_ text:String)throws->Data {
            guard !rows.contains(where:{$0.name.caseInsensitiveCompare(text) == .orderedSame}) else {throw failure("机身中已有同名 LUT")}
            return try Self.nameBytes(text)
        }
        func set(_ key:Int,_ slot:Int,_ extra:Data=Data())->S9Packet {
            var data=Data()
            data.put(key);data.put(2+extra.count);data.put(slot,2);data+=extra
            return S9Packet(operation:0x9415,parameter:key,body:data)
        }
        switch self {
        case let .upload(input,i,replace):
            guard (2...40).contains(i),replace ? user(i):!rows.contains(where:{$0.position==i}) else {throw failure("目标槽位已变化")}
            let name=try replace && rows.contains(where:{$0.position==i && $0.name==input.name}) ? Self.nameBytes(input.name):label(input.name)
            return [S9Packet(operation:0x9922,parameter:i,body:name),S9Packet(operation:0x9924,parameter:input.data.count,body:input.data)]
        case let .rename(i,text):
            guard user(i) else {throw Fault.protectedEntry}
            return [set(0x53000013,i,try label(text))]
        case let .delete(indices):
            guard !indices.isEmpty,indices.allSatisfy(user) else {throw Fault.protectedEntry}
            return indices.sorted(by:>).map{set(0x53000014,$0)}
        case let .move(i,j):
            guard user(i),(2...40).contains(j),i != j,!rows.contains(where:{$0.position==j && !$0.exportable}) else {throw Fault.protectedEntry}
            var destination=Data();destination.put(j,2)
            return [set(0x53000015,i,destination)]
        }
    }
    // 批删先处理靠后的槽位；每一步都比对完整目录，禁止根据过期索引继续。
    func validate(before:[Entry],after:[Entry],step:Int)throws {
        var expected=before
        switch self {
        case let .delete(indices):
            let order=indices.sorted(by:>)
            guard order.indices.contains(step) else {throw Fault.malformed}
            expected.removeAll{$0.position==order[step]}
        case let .upload(input,i,_):
            guard let actual=after.first(where:{$0.position==i}),actual.exportable,actual.name==input.name else {throw failure("写入后的名称或位置不匹配")}
            expected.removeAll{$0.position==i}
            expected.append(actual)
        case let .rename(i,text):
            guard let n=expected.firstIndex(where:{$0.position==i}) else {throw Fault.malformed}
            expected[n]=Entry(position:i,name:text,kind:3,style:expected[n].style)
        case let .move(i,j):
            expected=before.map {e in
                var slot=e.position
                if slot==i {slot=j}
                else if i<j && slot>i && slot<=j {slot-=1}
                else if i>j && slot>=j && slot<i {slot+=1}
                return Entry(position:slot,name:e.name,kind:e.kind,style:e.style)
            }
        }
        guard expected.sorted(by:{$0.position<$1.position})==after else {throw failure("回读目录与预期不一致，已停止。请刷新后核对")}
    }
}


// 新增只使用已确认的空位。批中任何一项不合规时，不发出第一条写命令。
struct S9Selection {
    let rows:[Entry]
    var urls=Set<URL>()
    var styles=[URL:String]()
    var free:[Int] {(2...40).filter {slot in !rows.contains{$0.position==slot}}}
    func conflict(_ p:Preset,title:String?=nil)->String? {
        if p.url.pathExtension.lowercased() != "cube" {return "仅支持 CUBE"}
        if rows.contains(where:{$0.name.caseInsensitiveCompare(p.name) == .orderedSame || $0.name.caseInsensitiveCompare(title ?? p.name) == .orderedSame}) {return "机内已有同名 LUT"}
        return nil
    }
    func plan(_ presets:[Preset])throws->[S9Change] {
        let choices=presets.filter{urls.contains($0.url)}
        guard !choices.isEmpty,choices.count==urls.count else {throw failure("本地选项已变化，请重新选择")}
        let slots=free
        guard choices.count<=slots.count else {throw failure("相机还可添加 \(slots.count) 个 LUT")}
        var names=Set<String>(),files=Set<String>()
        return try zip(choices,slots).map {p,slot in
            do {
                let input=try S9Upload(p.url,name:p.name,automatic:true,community:styles[p.url])
                if let issue=conflict(p,title:input.name) {throw failure(issue)}
                guard names.insert(input.name.lowercased()).inserted,files.insert(contentHash(input.data)).inserted else {
                    throw failure("所选 LUT 中有重名或重复文件")
                }
                let edit=S9Change.upload(input,slot,replace:false)
                _=try edit.packets(rows)
                return edit
            } catch {throw failure("「\(p.name)」"+error.localizedDescription)}
        }
    }
}
