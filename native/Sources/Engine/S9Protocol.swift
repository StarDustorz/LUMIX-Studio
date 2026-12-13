import Foundation
// 目录和读取协议。来源与边界见 Notices/lumix-lut-tools.txt。
enum Fault:Error {case malformed, unsupported, protectedEntry, rejected(Int)}
extension Data {
    func le(_ offset:Int,_ count:Int=4)->Int {
        (0..<count).reduce(0){ $0 | Int(self[startIndex+offset+$1]) << ($1*8) }
    }
    mutating func put(_ n:Int,_ count:Int=4) {
        for i in 0..<count {append(UInt8(truncatingIfNeeded:n >> (8*i)))}
    }
}

struct Entry:Codable,Equatable {
    let position:Int, name:String, kind:Int, style:Int
    var exportable:Bool {position>=2 && position<=40 && kind==3}
}
enum Read {
    case info, catalog, file(Entry)
    func command(_ transaction:Int)throws->Data {
        var packet=Data()
        switch self {
        case .info:
            packet.put(12);packet.put(1,2);packet.put(0x1001,2);packet.put(transaction)
        case .catalog:
            packet.put(16);packet.put(1,2);packet.put(0x9414,2);packet.put(transaction);packet.put(0x53000011)
        case .file(let entry):
            guard entry.exportable else {throw Fault.protectedEntry}
            // Apple ImageCaptureCore 下，S9 2.1 Lab 的槽位需按完整 PTP 参数传输。
            packet.put(20);packet.put(1,2);packet.put(0x9921,2);packet.put(transaction);packet.put(0x53000012);packet.put(entry.position)
        }
        return packet
    }
    static func payload(_ a:Data,_ b:Data)throws->Data {
        func response(_ value:Data)->Bool {
            value.count>=12 && value.le(0)==value.count && value.le(4,2)==3
        }
        let (reply,body)=response(b) ? (b,a):(a,b)
        guard response(reply) else {throw Fault.malformed}
        guard reply.le(6,2)==0x2001 else {throw Fault.rejected(reply.le(6,2))}
        return body
    }
    static func entries(_ data:Data)throws->[Entry] {
        guard data.count>=9,data.le(0)==0x53000011,data.le(4)==data.count-8,
              (data.count-9)%41==0 else {throw Fault.malformed}
        let stride=(data.count-9)/41
        guard stride==262 || stride==272 else {throw Fault.unsupported}
        var rows=[Entry]()
        for index in 0..<41 {
            let start=9+index*stride
            let bytes=data[(start+2)..<(start+258)].prefix(while:{$0 != 0})
            if bytes.isEmpty {continue}
            guard let name=String(bytes:bytes,encoding:.utf8), !name.unicodeScalars.contains(where:CharacterSet.controlCharacters.contains) else {throw Fault.malformed}
            rows.append(Entry(position:index,name:name,kind:data.le(start+260,2),style:data.le(start+258,2)))
        }
        return rows
    }
    static func fileData(_ data:Data)throws->Data {
        guard data.count>12,data.count<=9437184+12,data.le(0)==0x53000012,
              data.le(4)==data.count-8,data.le(8)==data.count-12 else {throw Fault.malformed}
        let file=Data(data.dropFirst(12))
        guard let text=String(data:file,encoding:.utf8),text.contains("LUT_3D_SIZE") else {throw Fault.malformed}
        return file
    }
    static func identity(_ data:Data)throws->(String,String) {
        var i=8
        func string()throws->String {
            guard i<data.count else {throw Fault.malformed}
            let n=Int(data[i])*2;i+=1
            guard i+n<=data.count else {throw Fault.malformed}
            defer {i+=n}
            return String(data:data[i..<(i+n)],encoding:.utf16LittleEndian)?.trimmingCharacters(in:.controlCharacters) ?? ""
        }
        _=try string();i+=2
        for _ in 0..<5 {guard i+4<=data.count else {throw Fault.malformed};i+=4+data.le(i)*2}
        _=try string()
        let model=try string(),fw=try string()
        guard model=="DC-S9" && !fw.isEmpty else {throw Fault.unsupported}
        return (model,fw)
    }
}
