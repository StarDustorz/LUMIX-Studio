// 单独编译本文件、Engine 和 S9Writer。测试模块内的同名设备仅在内存中处理请求。
// 不枚举也不连接 USB。与生产构建的 ImageCaptureCore 类型隔离。
import Foundation

final class ICCameraDevice {
    let usbVendorID=0x04da,usbProductID=0x2387
    let name:String?="DC-S9"
    var hasOpenSession=false
    var rows=[Entry(position:0,name:"Fixed",kind:1,style:40),
              Entry(position:1,name:"Sample",kind:2,style:0),
              Entry(position:3,name:"Keep",kind:3,style:0)]
    var payloads=[Int:Data]()
    var pending:(Int,String)?
    var writes=[Int]()
    var reads=[Int]()
    var alterStyle=false
    func requestOpenSession(options:Int?,completion:(Error?)->Void){hasOpenSession=true;completion(nil)}
    func requestCloseSession(){hasOpenSession=false}
    func requestSendPTPCommand(_ command:Data,outData:Data?,completion:(Data,Data,Error?)->Void) {
        precondition(hasOpenSession)
        var bytes=Data(),reply=Data()
        reply.put(12);reply.put(3,2);reply.put(0x2001,2);reply.put(command.le(8))
        switch command.le(6,2) {
        case 0x1001:
            bytes=Data(repeating:0,count:32)
            for s in ["DC-S9","2.1"] {bytes.append(UInt8(s.utf16.count));bytes+=s.data(using:.utf16LittleEndian)!}
        case 0x9414:
            bytes.put(0x53000011);bytes.put(1+41*272);bytes.append(UInt8(rows.count))
            for i in 0...40 {
                let entry=rows.first{$0.position==i}
                bytes.put(i,2)
                let name=Data((entry?.name ?? "").utf8)
                bytes+=name+Data(repeating:0,count:256-name.count)
                bytes.put(entry?.style ?? 0,2);bytes.put(entry?.kind ?? 3,2)
                bytes+=Data(repeating:0,count:10)
            }
        case 0x9922:
            let slot=command.le(12)
            precondition(pending==nil && !rows.contains{$0.position==slot})
            pending=(slot,String(decoding:outData!.prefix{$0 != 0},as:UTF8.self))
        case 0x9924:
            let (slot,label)=pending!
            precondition(command.le(12)==outData!.count)
            writes.append(slot)
            let header=alterStyle ? "NAT":"STD"
            let text=String(decoding:outData!,as:UTF8.self).replacingOccurrences(of:"LUT_3D_SIZE 2\n#LUMIXPHOTOSTYLE STD",with:"#LUMIXPHOTOSTYLE "+header+"\nLUT_3D_SIZE 2")
            payloads[slot]=Data(text.utf8)
            rows.append(Entry(position:slot,name:label,kind:3,style:0))
            rows.sort{$0.position<$1.position}
            pending=nil
        case 0x9415:
            let slot=outData!.le(8,2)
            guard let n=rows.firstIndex(where:{$0.position==slot && $0.exportable}) else {fatalError("固定项或空位置")}
            writes.append(slot)
            switch command.le(12) {
            case 0x53000014:rows.remove(at:n);payloads.removeValue(forKey:slot)
            case 0x53000013:
                let name=String(decoding:outData!.dropFirst(10).prefix{$0 != 0},as:UTF8.self)
                rows[n]=Entry(position:slot,name:name,kind:3,style:rows[n].style)
            case 0x53000015:
                let end=outData!.le(10,2)
                let range=min(slot,end)...max(slot,end)
                let order=rows.filter{range.contains($0.position)}.map(\.position)
                let files=payloads
                for i in rows.indices where order.contains(rows[i].position) {
                    let row=rows[i]
                    let position=row.position==slot ? end:row.position+(slot<end ? -1:1)
                    rows[i]=Entry(position:position,name:row.name,kind:row.kind,style:row.style)
                    payloads[position]=files[row.position]
                }
                rows.sort{$0.position<$1.position}
            default:fatalError("意外命令")
            }
        case 0x9921:
            let slot=command.le(16)
            reads.append(slot)
            let file=payloads[slot]!
            bytes.put(0x53000012);bytes.put(file.count+4);bytes.put(file.count);bytes+=file
        default:fatalError("未知命令")
        }
        completion(bytes,reply,nil)
    }
}

@main struct BatchCheck {
    @MainActor static func main() async throws {
        let temp=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:temp,withIntermediateDirectories:false)
        defer {try? FileManager.default.removeItem(at:temp)}
        let samples=try ["A","B","C"].map {name -> Preset in
            let file=temp.appendingPathComponent(name+".cube")
            try Data("TITLE \"\(name)\"\nLUT_3D_SIZE 2\n#LUMIXPHOTOSTYLE STD\n0 0 0\n1 0 0\n0 1 0\n1 1 0\n0 0 1\n1 0 1\n0 1 1\n1 1 1\n".utf8).write(to:file)
            return Preset(name:name,url:file)
        }
        for mode in ["正常","外部占位","断开","格调变化"] {
            let mock=ICCameraDevice()
            var attached=true
            let session=S9Writer(mock){attached}
            try await session.open()
            var rows=try await session.catalog()
            let plan=try S9Selection(rows:rows,urls:Set(samples.map(\.url))).plan(samples)
            var completed=0
            do {
                for change in plan {
                    if completed==1 {
                        if mode=="外部占位" {mock.rows.append(Entry(position:4,name:"Unknown",kind:3,style:0))}
                        if mode=="断开" {attached=false}
                        if mode=="格调变化" {mock.alterStyle=true}
                    }
                    rows=try await session.commit(change,expected:rows,known:[:],progress:{_ in})
                    completed+=1
                }
                precondition(mode=="正常")
            } catch {
                precondition(mode != "正常" && completed==1)
            }
            session.close()
            let positions=mode=="正常" ? [2,4,5]:mode=="格调变化" ? [2,4]:[2]
            precondition(mock.writes==positions && mock.reads==positions && mock.rows[3].name=="Keep")
            if mode=="正常" {
                let titles=mock.rows.filter{positions.contains($0.position)}.map(\.name)
                precondition(titles==["STD-A","STD-B","STD-C"])
                print("模拟 S9 写入后读取目录",titles)
            }
            print("模拟",mode,"写入和回读",positions,"确认",completed,"未覆盖、未重发、未复制整库")
        }
        let device=ICCameraDevice()
        let session=S9Writer(device){true}
        try await session.open()
        let bytes=try Data(contentsOf:samples.first!.url)
        let digest=contentHash(bytes)
        device.rows.removeLast()
        for slot in 2...25 {
            device.rows.append(Entry(position:slot,name:"Test \(slot)",kind:3,style:0))
            device.payloads[slot]=bytes
        }
        var rows=try await session.catalog()
        func noBackup(_ text:String){precondition(!text.contains("备份"))}
        do {
            _=try await session.commit(.delete([5]),expected:rows,known:[5:"旧摘要"],progress:noBackup)
            fatalError("不允许删除内容发生变化的项")
        } catch {precondition(device.writes.isEmpty)}
        device.reads=[]
        rows=try await session.commit(.delete([5]),expected:rows,known:[5:digest],progress:noBackup)
        precondition(device.reads==[5] && device.writes==[5] && rows.count==25)
        print("模拟 24 款中删除单项：仅读取所选文件 1 次、删除 1 次、未备份、未读其余文件")
        device.reads=[];device.writes=[]
        rows=try await session.commit(.rename(6,"New"),expected:rows,known:[:],progress:noBackup)
        precondition(device.reads.isEmpty && device.writes==[6])
        device.writes=[]
        rows=try await session.commit(.delete([10,23]),expected:rows,known:[10:digest,23:digest],progress:noBackup)
        precondition(device.writes==[23,10] && device.reads==[23,10])
        device.reads=[];device.writes=[]
        let startName=rows.first{$0.position==12}!.name
        rows=try await session.commit(.move(12,17),expected:rows,known:[:],progress:noBackup)
        precondition(rows.first{$0.position==17}!.name==startName && device.reads.isEmpty && device.writes==[12])
        rows=try await session.commit(.move(17,12),expected:rows,known:[:],progress:noBackup)
        precondition(rows.first{$0.position==12}!.name==startName && device.reads.isEmpty && device.writes==[12,17])
        print("模拟向前和向后移动各发一条指令、只核对目录、不传输文件")
        var library=Library()
        library.presets=samples
        let urls=[samples[2].url,samples[0].url]
        precondition(library.reorderPresets(urls[0],to:urls[1],visible:urls))
        precondition(library.presets.map(\.url)==samples.reversed().map(\.url))
        precondition(!library.reorderPresets(urls[0],to:urls[1],visible:urls))
        let local=Photo(url:temp.appendingPathComponent("One.jpg"),name:"One",width:10,height:10,model:"",lens:"",exposure:"",date:"")
        var other=local;other.url=temp.appendingPathComponent("Two.jpg")
        library.presets[2].previewPhoto=local
        let cube=try colorCube(samples[0].url)
        func look(_ pos:Int,_ name:String)->CameraLook {
            CameraLook(entry:Entry(position:pos,name:name,kind:3,style:0),file:samples[0].url,digest:"rewritten title",grid:2,style:"STD",status:.new,local:nil,effectID:cube.effectID)
        }
        let a=look(2,"A"),b=look(3,"B")
        precondition(a.verifiedSource(in:samples)==samples[0].url)
        let named=look(2,"STD-A")
        precondition(named.verifiedSource(in:samples)==samples[0].url)
        precondition(named.verifiedSource(in:samples+[Preset(name:"STD-A",url:samples[1].url)])==nil)
        precondition(look(2,"VLOG-A").verifiedSource(in:samples)==nil)
        print("格调前缀回读匹配原样片，同名歧义与格调不符时不串图")
        let wrong=CameraLook(entry:a.entry,file:a.file,digest:a.digest,grid:a.grid,style:"NAT",status:.new,local:nil)
        precondition(wrong.verifiedSource(in:samples)==nil)
        library.linkCover(a,local:samples[0].url)
        precondition(library.previewPhoto(for:a)==local)
        library.setSharedPreview(other,for:samples[0].url)
        precondition(library.previewPhoto(for:b)==nil && library.presets[2].previewPhoto==other)
        let restored=try JSONDecoder().decode(Library.self,from:JSONEncoder().encode(library))
        var moved=restored
        precondition(moved.previewPhoto(for:look(7,"A"))==other)
        moved.relabelCover(a,to:"New")
        precondition(moved.previewPhoto(for:look(7,"New"))==other)
        moved.setSharedPreview(nil,for:samples[0].url)
        precondition(moved.previewPhoto(for:look(7,"New"))==nil)
        print("本地筛选排序、同色不同名、单独选片、重启、移动、改名与恢复默认通过")
        print("模拟同名换内容拒删、重命名不读文件、两项删除只读两项通过")
        session.close()
    }
}
