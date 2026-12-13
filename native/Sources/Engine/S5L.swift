import Foundation

// Luminol 的采样顺序是 R 最快，按小数坐标从大到小选取四面体的四个顶点。
struct BakingCube {
    typealias RGB=SIMD3<Double>
    let size:Int
    private var table:[RGB]
    init(_ input:Data,format:String)throws {
        let values:[Double],low:RGB,high:RGB
        switch format {
        case "cube":(size,values,low,high)=try cubeComponents(input,as:Double.self)
        case "vlt":
            values=try vltChannels(input).map{Double($0)/4095}
            size=17;low = .zero;high=RGB(repeating:1)
        default:throw failure("仅能将 CUBE 或 VLT 转为 S5L")
        }
        var t=[RGB]()
        t.reserveCapacity(values.count/4)
        func limit(_ v:Double)->Double {max(0,min(1,v))}
        for k in stride(from:0,to:values.count,by:4) {
            t.append(RGB(limit(values[k]),limit(values[k+1]),limit(values[k+2])))
        }
        table=t
        let span=high-low
        if low != .zero || high != RGB(repeating:1) {
            guard span.min()>0.000001 else {throw failure("输入范围过小，无法转换")}
            let scale=Double(size-1)
            for i in t.indices {
                let p=RGB(Double(i%size),Double(i/size%size),Double(i/size/size))
                t[i]=sample((p/scale-low)/span)
            }
            table=t
        }
    }
    func sample(_ p:RGB)->RGB {
        func axis(_ n:Double)->Double {max(0,min(1,n))*Double(size-1)}
        let v=RGB(axis(p.x),axis(p.y),axis(p.z))
        let i=min(Int(v.x),size-2),j=min(Int(v.y),size-2),k=min(Int(v.z),size-2)
        let x=v.x-Double(i),y=v.y-Double(j),z=v.z-Double(k)
        let n=size,m=n*n,b=i+j*n+k*m
        let a:Int,c:Int,u:Double,w:Double,t:Double
        if x>=y {
            if y>=z {(a,c,u,w,t)=(1,1+n,x,y,z)}
            else if x>=z {(a,c,u,w,t)=(1,1+m,x,z,y)}
            else {(a,c,u,w,t)=(m,m+1,z,x,y)}
        } else {
            if z>y {(a,c,u,w,t)=(m,m+n,z,y,x)}
            else if z>x {(a,c,u,w,t)=(n,n+m,y,z,x)}
            else {(a,c,u,w,t)=(n,n+1,y,x,z)}
        }
        let p0=table[b],p1=table[b+a],p2=table[b+c],p3=table[b+m+n+1]
        let first=p0+(p1-p0)*u
        return first+(p2-p1)*w+(p3-p2)*t
    }
}

extension SlotBaker {
    static func title(_ raw:String,style:Int,community:String?)->String {
        let label=CameraTitle.make(SlotEdit.clean(raw),declared:style>0 ? tags[style]:nil,community:community,limit:23)
        return label.isEmpty ? "LUT":label
    }
    static func styleCode(_ input:Data)throws->Int {
        var result:Int?
        for line in String(decoding:input.prefix(65536),as:UTF8.self).split(whereSeparator:\.isNewline) {
            let l=line.drop(while:{$0.isWhitespace || $0=="\u{FEFF}"})
            if let c=l.first,c.isNumber || "+-.".contains(c) {break}
            guard l.first=="#" else {continue}
            let words=l.dropFirst().uppercased().split(whereSeparator:\.isWhitespace)
            guard words.first=="LUMIXPHOTOSTYLE" else {continue}
            guard result==nil,words.count<=2 else {throw failure("请检查文件格调声明")}
            let token=words.count==2 ? String(words[1]):""
            guard let code=CameraTitle.code(token) else {throw failure("扩展不支持格调 "+token)}
            result=code
        }
        return result ?? 0
    }
}

// 派生文件与资料库条目分离。缓存按源内容、机内标题和网格隔离，卡号只在写卡时分配。
extension LibraryFiles {
    func preparedS5L(_ preset:Preset,grid:Int=0,community:String?=nil)throws->URL {
        let url=preset.url,format=url.pathExtension.lowercased()
        guard ["cube","vlt"].contains(format),!url.isLink,
              let size=try url.resourceValues(forKeys:[.fileSizeKey]).fileSize,size<128*1024*1024 else {throw failure("请选择有效的 CUBE 或 VLT")}
        let input=try Data(contentsOf:url)
        let style=try SlotBaker.styleCode(input)
        let title=SlotBaker.title(preset.name,style:style,community:community)
        let key=contentHash(Data("v1/\(format)/\(grid)/\(contentHash(input))/\(title)".utf8))
        let folder=root.appendingPathComponent("S5L").appendingPathComponent(key)
        let output=folder.appendingPathComponent("001.S5L")
        let checksum=folder.appendingPathComponent("SHA256")
        guard !root.appendingPathComponent("S5L").isLink,!folder.isLink,!output.isLink,!checksum.isLink else {throw failure("S5L 缓存路径无效")}
        if let bytes=try? Slot.checkedData(output),(try? String(contentsOf:checksum,encoding:.utf8))==contentHash(bytes),
           bytes[4..<12].elementsEqual([1,0,0,0,bytes.count==22660 ? 3:5,0,0,0]),
           Int(bytes[63])==style,
           bytes[16..<40].prefix(while:{$0 != 0}).elementsEqual(title.utf8) {return output}
        let bytes=try SlotBaker.bake(input,format:format,name:preset.name,grid:grid,community:community)
        try Task.checkCancellation()
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        try bytes.write(to:output,options:.atomic)
        guard try Slot.checkedData(output)==bytes else {throw failure("本地 S5L 回读失败")}
        try contentHash(bytes).write(to:checksum,atomically:true,encoding:.utf8)
        return output
    }
}
