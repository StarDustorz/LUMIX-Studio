import ImageCaptureCore
import Foundation

// 相机会话只在一次操作期间持有。超时后不重发写命令，以免重复执行。
@MainActor final class S9Writer {
    let device:ICCameraDevice
    let connected:()->Bool
    var transaction=0
    private var opened=false
    private var verifiedForWrite=false
    private var pending:CheckedContinuation<Data,Error>?
    init(_ device:ICCameraDevice,connected:@escaping ()->Bool) {
        self.device=device;self.connected=connected
    }
    func interrupt() {resolve(.failure(failure("已断开连接，请重新核对机身目录")),transaction)}
    private func resolve(_ result:Result<Data,Error>,_ id:Int) {
        guard transaction==id,let request=pending else {return}
        pending=nil
        request.resume(with:result)
    }
    private func request(_ packet:Data?,body:Data?=nil) async throws->Data {
        guard connected(),pending==nil else {throw failure("相机连接已变化")}
        let ticket=transaction
        return try await withCheckedThrowingContinuation { token in
            pending=token
            DispatchQueue.main.asyncAfter(deadline:.now()+(body==nil ? 18:65)) {[weak self] in
                self?.resolve(.failure(failure("相机响应超时，未重试。请刷新核对")),ticket)
            }
            if let cmd=packet {
                device.requestSendPTPCommand(cmd,outData:body){a,b,error in
                    DispatchQueue.main.async {
                        self.resolve(Result {
                            if let error=error {throw error}
                            return try Read.payload(a,b)
                        },ticket)
                    }
                }
            } else {
                let cam=device
                cam.requestOpenSession(options:nil){err in DispatchQueue.main.async {
                    guard self.pending != nil,self.transaction==ticket else {
                        if err==nil {cam.requestCloseSession()}
                        return
                    }
                    self.resolve(err.map{.failure($0)} ?? .success(Data()),ticket)
                }}
            }
        }
    }
    func read(_ command:Read) async throws->Data {
        transaction+=1
        return try await request(command.command(transaction))
    }
    private func send(_ part:S9Packet) async throws {
        transaction+=1
        _=try await request(part.command(transaction),body:part.body)
    }
    func previewSession() async throws->String {
        guard device.usbVendorID==0x04da,[0x2387,0x2382].contains(device.usbProductID),device.name?.uppercased()=="DC-S9",
              !device.hasOpenSession else {throw failure("相机正在使用中")}
        _=try await request(nil)
        opened=true
        return try Read.identity(try await read(.info)).1
    }
    func open() async throws {
        let version=try await previewSession()
        guard version=="2.1",device.usbProductID==0x2387 else {throw failure("写入仅支持 S9 固件 2.1 的 LUMIX Lab 模式")}
        verifiedForWrite=true
    }
    func close() {
        if opened && device.hasOpenSession {device.requestCloseSession()}
        opened=false;verifiedForWrite=false
    }
    func catalog() async throws->[Entry] {try S9Change.checkCatalog(try await read(.catalog))}
    func file(_ row:Entry) async throws->Data {try Read.fileData(try await read(.file(row)))}
    func commit(_ change:S9Change,expected:[Entry],known:[Int:String],
                progress:(String)->Void,received:(Entry,Data)->Void={_,_ in}) async throws->[Entry] {
        guard verifiedForWrite,connected() else {throw Fault.unsupported}
        var rows=try await catalog()
        guard rows==expected else {throw failure("机内目录已变化，未写入")}
        let packets=try change.packets(rows)
        // 只读取会被删除或覆盖的原件，不创建备份。目录检查仍覆盖所有位置。
        let targets:[Int]
        switch change {
        case .delete(let indices):targets=indices.sorted(by:>)
        case .upload(_,let slot,true):targets=[slot]
        default:targets=[]
        }
        for slot in targets {
            guard let item=rows.first(where:{$0.position==slot && $0.exportable}),
                  let digest=known[slot] else {throw failure("请先读取所选 LUT")}
            progress("正在核对「"+item.name+"」")
            guard contentHash(try await file(item))==digest else {
                throw failure("「"+item.name+"」已变化，操作已停止")
            }
        }
        if !targets.isEmpty {
            guard try await catalog()==rows else {throw failure("机内目录已变化，操作已停止")}
        }
        for (index,packet) in packets.enumerated() {
            try Task.checkCancellation()
            progress("正在写入")
            do {try await send(packet)}
            catch Fault.rejected(let code) {
                if packet.operation==0x9924 {try? await send(S9Packet(operation:0x9923,parameter:nil,body:nil))}
                throw failure(String(format:"相机拒绝操作 0x%04X，请重新读取",code))
            }
            if packet.operation==0x9922 {continue}
            progress("正在回读")
            let latest=try await catalog()
            try change.validate(before:rows,after:latest,step:index)
            rows=latest
        }
        if case let .upload(input,position,_)=change {
            guard let row=rows.first(where:{$0.position==position}) else {throw Fault.malformed}
            let response=try await file(row)
            try await Task.detached {try input.verify(response)}.value
            received(row,response)
        }
        return rows
    }
}
