import Foundation
import zlib

// 仅用于 S5 / S5D 的 Luminol 扩展。参照 LumiMod/Luminol tools/bake_s5l.py。
enum SlotBaker {
    static let tags=["","VLOG","STD","NAT","VIVD","LCLASN","FLAT","LAND","PORT","MONO","LMONO","LMONOD","LMONOS","CNED2","CNEV2","709L","2100HLG"]
    static let addresses:[Int]=[
        0,125,1,126,2,127,3,128,96,405,505,406,506,407,507,408,508,485,
        16,141,17,142,18,143,19,144,100,421,521,422,522,423,523,424,524,489,
        32,157,33,158,34,159,35,160,104,437,537,438,538,439,539,440,540,493,
        48,173,49,174,50,175,51,176,108,453,553,454,554,455,555,456,556,497,
        64,189,65,190,66,191,67,192,116,225,325,226,326,227,327,228,328,305,
        585,665,586,666,587,667,588,668,649,241,341,242,342,243,343,244,344,309,
        601,681,602,682,603,683,604,684,653,257,357,258,358,259,359,260,360,313,
        617,697,618,698,619,699,620,700,657,273,373,274,374,275,375,276,376,317,
        633,713,634,714,635,715,636,716,661,289,389,290,390,291,391,292,392,321,
        4,129,5,130,6,131,7,132,97,409,509,410,510,411,511,412,512,486,
        20,145,21,146,22,147,23,148,101,425,525,426,526,427,527,428,528,490,
        36,161,37,162,38,163,39,164,105,441,541,442,542,443,543,444,544,494,
        52,177,53,178,54,179,55,180,109,457,557,458,558,459,559,460,560,498,
        68,193,69,194,70,195,71,196,117,229,329,230,330,231,331,232,332,306,
        589,669,590,670,591,671,592,672,650,245,345,246,346,247,347,248,348,310,
        605,685,606,686,607,687,608,688,654,261,361,262,362,263,363,264,364,314,
        621,701,622,702,623,703,624,704,658,277,377,278,378,279,379,280,380,318,
        637,717,638,718,639,719,640,720,662,293,393,294,394,295,395,296,396,322,
        8,133,9,134,10,135,11,136,98,413,513,414,514,415,515,416,516,487,
        24,149,25,150,26,151,27,152,102,429,529,430,530,431,531,432,532,491,
        40,165,41,166,42,167,43,168,106,445,545,446,546,447,547,448,548,495,
        56,181,57,182,58,183,59,184,110,461,561,462,562,463,563,464,564,499,
        72,197,73,198,74,199,75,200,118,233,333,234,334,235,335,236,336,307,
        593,673,594,674,595,675,596,676,651,249,349,250,350,251,351,252,352,311,
        609,689,610,690,611,691,612,692,655,265,365,266,366,267,367,268,368,315,
        625,705,626,706,627,707,628,708,659,281,381,282,382,283,383,284,384,319,
        641,721,642,722,643,723,644,724,663,297,397,298,398,299,399,300,400,323,
        12,137,13,138,14,139,15,140,99,417,517,418,518,419,519,420,520,488,
        28,153,29,154,30,155,31,156,103,433,533,434,534,435,535,436,536,492,
        44,169,45,170,46,171,47,172,107,449,549,450,550,451,551,452,552,496,
        60,185,61,186,62,187,63,188,111,465,565,466,566,467,567,468,568,500,
        76,201,77,202,78,203,79,204,119,237,337,238,338,239,339,240,340,308,
        597,677,598,678,599,679,600,680,652,253,353,254,354,255,355,256,356,312,
        613,693,614,694,615,695,616,696,656,269,369,270,370,271,371,272,372,316,
        629,709,630,710,631,711,632,712,660,285,385,286,386,287,387,288,388,320,
        645,725,646,726,647,727,648,728,664,301,401,302,402,303,403,304,404,324,
        80,205,81,206,82,207,83,208,120,469,569,470,570,471,571,472,572,501,
        84,209,85,210,86,211,87,212,121,473,573,474,574,475,575,476,576,502,
        88,213,89,214,90,215,91,216,122,477,577,478,578,479,579,480,580,503,
        92,217,93,218,94,219,95,220,123,481,581,482,582,483,583,484,584,504,
        112,221,113,222,114,223,115,224,124]
    static func bake(_ preset:Preset,grid:Int,community:String?=nil)throws->Data {
        try bake(try Data(contentsOf:preset.url),format:preset.url.pathExtension.lowercased(),name:preset.name,grid:grid,community:community)
    }
    static func bake(_ input:Data,format:String,name:String,grid:Int,community:String?=nil)throws->Data {
        guard [0,17,33].contains(grid) else {throw failure("只支持自动、17 或 33 点")}
        let cube=try BakingCube(input,format:format)
        let grid=grid==0 ? (cube.size<=17 ? 17:33):grid
        let style=try styleCode(input)
        var body=Data(repeating:0,count:2944)
        body[0]=239;body[1]=190;body[2]=1
        func roundInt(_ d:Double)->Int {Int(d.rounded(.toNearestOrEven))}
        func clamp(_ value:Double)->Double {max(0,min(1,value))}
        for i in 0..<729 {
            let rgb=cube.sample(SIMD3(Double(i%9),Double(i/9%9),Double(i/81))/8)
            let r=roundInt(clamp(rgb.x)*63),g=roundInt(clamp(rgb.y)*63),b=roundInt(clamp(rgb.z)*63)
            let bits=r | (b<<6) | (g<<12)
            let offset=4+addresses[i]*4
            for j in 0...2 {body[offset+j]=UInt8(truncatingIfNeeded:bits>>(8*j))}
        }
        let step=256/(grid-1)
        func v(_ index:Int)->Double {Double(min(255,index*step))}
        for i in 0..<(grid*grid*grid) {
            let y=v(i%grid),u=v(i/grid%grid)-128,w=v(i/grid/grid)-128
            let rgb=cube.sample(SIMD3((y+1.402*w)/255,(y-0.344136*u-0.714136*w)/255,(y+1.772*u)/255))
            let r=clamp(rgb.x)*255,g=clamp(rgb.y)*255,b=clamp(rgb.z)*255
            body.append(UInt8(clamping:roundInt(0.299*r+0.587*g+0.114*b)))
            body.append(UInt8(clamping:128+roundInt(-0.168736*r-0.331264*g+0.5*b)))
            body.append(UInt8(clamping:128+roundInt(0.5*r-0.418688*g-0.081312*b)))
            body.append(0)
        }
        var header=Data("S5L1".utf8)
        header.put(1);header.put(grid==17 ? 3:5)
        let crc=body.withUnsafeBytes {crc32(0,$0.bindMemory(to:UInt8.self).baseAddress!,uInt(body.count))}
        header.put(Int(crc))
        header+=Data(title(name,style:style,community:community).utf8)
        header+=Data(repeating:0,count:63-header.count)
        header.append(UInt8(style))
        return header+body
    }
}

struct SlotEdit {
    let target:CardTarget
    let originals:[String:Data]
    let issues:[String]
    var order:[String]
    var mapping:[String:String]
    var additions=[String:Data]()
    static let index="S5L.TXT",map="_MAP.TXT"
    static let capacity=256
    static func manifest(_ data:Data)->[String] {
        String(decoding:data,as:UTF8.self).split(whereSeparator:\.isNewline)
            .map{$0.trimmingCharacters(in:.whitespaces.union(CharacterSet(charactersIn:"\u{feff}")))}
            .filter{!$0.isEmpty && !$0.hasPrefix("#")}
    }
    var directory:URL {target.root.appendingPathComponent("LUT")}
    static func read(_ target:CardTarget)throws->[String:Data] {
        try target.check()
        guard target.supportsSlots else {throw failure("S5L 仅适用于 S5 / S5D 的 Luminol 存储卡")}
        let card=Card(root:target.root)
        guard !card.directory.isLink else {throw failure("LUT 目录不能是替身")}
        var data=[String:Data]()
        let files=try card.files()
        guard files.count<=capacity else {throw failure("Luminol 目录超过 256 项")}
        for file in files {
            guard !file.isLink,!file.stem.isEmpty,file.stem.utf8.count<=8,
                  file.stem.utf8.allSatisfy({(48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0==95 || $0==45}) else {throw failure("请先检查 S5L 文件名")}
            data[file.lastPathComponent]=try Slot.checkedData(file)
        }
        for name in [index,map] {
            let url=card.directory.appendingPathComponent(name)
            guard !url.isLink else {throw failure("索引不能是替身")}
            if FileManager.default.fileExists(atPath:url.path) {
                data[name]=try Data(contentsOf:url)
                guard String(data:data[name]!,encoding:.utf8) != nil else {throw failure("无法识别索引编码")}
            }
        }
        return data
    }
    init(_ target:CardTarget)throws {
        self.target=target
        let files=try Self.read(target)
        originals=files
        let names=files.keys.filter{$0.lowercased().hasSuffix(".s5l")}.sorted()
        var valid=[String](),notes=[String](),rows=[String:String]()
        if let list=files[Self.index] {
            for key in Self.manifest(list) {
                if ["cub","cube","vlt"].contains((key as NSString).pathExtension.lowercased()) {throw failure("混合格式索引仅供浏览，未改动原有列表")}
                if names.contains(key) && !valid.contains(key) {valid.append(key)}
                else {notes.append("索引重复或失效 "+key)}
            }
        }
        for key in names where !valid.contains(key) {valid.append(key);notes.append("未列入索引 "+key)}
        if let map=files[Self.map] {
            for line in String(decoding:map,as:UTF8.self).split(whereSeparator:\.isNewline) {
                let row=String(line),fields=row.components(separatedBy:"\t")
                guard fields.count>=2,let key=fields.first,names.contains(key),rows[key]==nil else {notes.append("无效映射 "+String(line.prefix(12)));continue}
                rows[key]=row
            }
        }
        for key in names where rows[key]==nil {
            let title=String(decoding:files[key]![16..<40].prefix{$0 != 0},as:UTF8.self)
            rows[key]=key+"\t"+Self.clean(title.isEmpty ? key:title)+"\tS5L"
            if files[Self.map] != nil {notes.append("缺少映射 "+key)}
        }
        order=valid;mapping=rows;issues=notes
    }
    static func clean(_ text:String)->String {text.components(separatedBy:.controlCharacters).joined(separator:" ")}
    mutating func add(_ preset:Preset,grid:Int,files:LibraryFiles?=nil,source:CommunityEntry?=nil)throws {
        let native=preset.url.pathExtension.lowercased()=="s5l"
        var data:Data
        let community=source?.style
        if native {data=try Slot.checkedData(preset.url)}
        else if let files=files {data=try Slot.checkedData(files.preparedS5L(preset,grid:grid,community:community))}
        else {data=try SlotBaker.bake(preset,grid:grid,community:community)}
        if order.contains(where:{key in
            guard let old=additions[key] ?? originals[key] else {return false}
            return old[63]==data[63] && old.dropFirst(64)==data.dropFirst(64)
        }) {return}
        let used=Set(order.map{$0.uppercased()})
        guard order.count<Self.capacity,
              let key=(1...Self.capacity).lazy.map({String(format:"%03d.S5L",$0)}).first(where:{!used.contains($0)}) else {throw failure("Luminol 目录已满（256 项）")}
        func label(_ bytes:Data)->String {
            String(decoding:bytes[16..<40].prefix{$0 != 0},as:UTF8.self)
        }
        var title=label(data)
        if !native {
            // 截短后发生重名时，仅调整本次新增的标题。CRC 覆盖的色表从第 64 字节开始。
            let occupied=Set(order.compactMap{additions[$0] ?? originals[$0]}.map{label($0).lowercased()})
            let original=title
            var n=1
            while occupied.contains(title.lowercased()) {
                n+=1
                let suffix="-\(n)"
                title=CameraTitle.fit(original,bytes:23-suffix.utf8.count)+suffix
            }
            if title != original {
                data.replaceSubrange(16..<40,with:Data(title.utf8)+Data(repeating:0,count:24-title.utf8.count))
            }
        }
        order.append(key);additions[key]=data
        var fields=[key,title.isEmpty ? preset.name:title,preset.url.pathExtension.uppercased(),data.count==22660 ? "17":"33"]
        let tag=Int(data[63])
        let style=SlotBaker.tags.indices.contains(tag) ? SlotBaker.tags[tag]:""
        if let entry=source,entry.zip==nil {
            fields += [entry.source+" · "+entry.author,String(ISO8601DateFormatter().string(from:Date()).prefix(10)),style,
                       entry.image?.absoluteString ?? "",entry.original?.absoluteString ?? "",entry.id]
        } else if !style.isEmpty {fields += ["","",style]}
        mapping[key]=fields.map(Self.clean).joined(separator:"\t")
    }
    // 只恢复经过逐槽核验的顺序与映射，后追加的槽位留在末尾。不将快照中的路径或二进制写回卡。
    mutating func restoreIndex(from journal:URL)throws {
        let info=try journal.resourceValues(forKeys:[.fileSizeKey,.isRegularFileKey,.isSymbolicLinkKey])
        guard info.isRegularFile==true,info.isSymbolicLink != true,let length=info.fileSize,length<=200*1024*1024,
              additions.isEmpty,try Self.read(target)==originals else {throw failure("请重新打开当前卡并选择有效的槽位快照")}
        let archive=try JSONDecoder().decode([String:Data].self,from:Data(contentsOf:journal))
        let keys=Set(archive.keys).subtracting([Self.index,Self.map])
        guard !keys.isEmpty,keys.allSatisfy({order.contains($0) && originals[$0]==archive[$0]}),
              let bytes=archive[Self.index],let text=String(data:bytes,encoding:.utf8) else {
            throw failure("快照与当前卡的槽位内容不符，未更改预览")
        }
        let preferred=Self.manifest(Data(text.utf8))
        guard Set(preferred)==keys,preferred.count==keys.count else {throw failure("快照中的顺序不完整")}
        var updated=mapping
        if let data=archive[Self.map] {
            guard let lines=String(data:data,encoding:.utf8) else {throw failure("快照映射编码无效")}
            var seen=Set<String>()
            for line in lines.split(whereSeparator:\.isNewline) {
                let fields=line.split(separator:"\t",omittingEmptySubsequences:false)
                let key=String(fields[0])
                guard fields.count>=2,keys.contains(key),seen.insert(key).inserted,!line.contains("\0")
                else {throw failure("快照映射存在重复或未知槽位")}
                updated[key]=String(line)
            }
        }
        order=preferred+order.filter{!keys.contains($0)}
        mapping=updated
    }
    func commit(backupFolder:URL,after:((String)throws->Void)?=nil)throws {
        let fm=FileManager.default
        guard try Self.read(target)==originals,!order.isEmpty,order.count<=Self.capacity,Set(order).count==order.count,
              Set(order)==Set(mapping.keys) else {throw failure("槽位或映射已发生变化")}
        guard !backupFolder.resolvingSymlinksInPath().pathComponents.starts(with:target.root.resolvingSymlinksInPath().pathComponents) else {throw failure("请选择卡外备份目录")}
        let folderName=ISO8601DateFormatter().string(from:Date()).replacingOccurrences(of:":",with:"-")
        let archive=backupFolder.appendingPathComponent(folderName+"-"+UUID().uuidString.prefix(8))
        try fm.createDirectory(at:archive,withIntermediateDirectories:true)
        let journal=archive.appendingPathComponent("slots.json")
        try JSONEncoder().encode(originals).write(to:journal,options:.withoutOverwriting)
        guard try JSONDecoder().decode([String:Data].self,from:Data(contentsOf:journal))==originals else {throw failure("回滚快照校验失败")}
        try target.check()
        try fm.createDirectory(at:directory,withIntermediateDirectories:true)
        var changed=[String:Data]()
        do {
            let comments=String(decoding:originals[Self.index] ?? Data(),as:UTF8.self).split(whereSeparator:\.isNewline)
                .map(String.init).filter{$0.trimmingCharacters(in:.whitespaces).hasPrefix("#")}
            let newIndex=Data(((comments+order).joined(separator:"\n")+"\n").utf8)
            let map=Data((order.compactMap{mapping[$0]}.joined(separator:"\n")+"\n").utf8)
            var files=additions.sorted{$0.key<$1.key}.map{($0.key,$0.value)}
            files.append((Self.map,map));files.append((Self.index,newIndex))
            for (key,data) in files {
                try target.check()
                let url=directory.appendingPathComponent(key)
                guard !directory.isLink,!url.isLink else {throw failure("目标路径已变化")}
                if let before=originals[key] {
                    guard try Data(contentsOf:url)==before else {throw failure("索引已修改")}
                    try data.write(to:url,options:.atomic)
                } else {try data.write(to:url,options:.withoutOverwriting)}
                changed[key]=data
                guard try Data(contentsOf:url)==data else {throw failure("写后回读失败")}
                try after?(key)
            }
        } catch {
            for (key,data) in changed where (try? target.check()) != nil {
                let url=directory.appendingPathComponent(key)
                guard !directory.isLink,!url.isLink,(try? Data(contentsOf:url))==data else {continue}
                if let before=originals[key] {try? before.write(to:url,options:.atomic)}
                else {try? fm.removeItem(at:url)}
            }
            throw failure(error.localizedDescription+" · 回滚快照 "+journal.path)
        }
    }
}
