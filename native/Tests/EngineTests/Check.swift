import Foundation
import CoreGraphics
import ImageIO
import ImageIO
import zlib
import SQLite3
#if canImport(XCTest) && SWIFT_PACKAGE
import XCTest
@testable import LumixStudio
final class EngineTests: XCTestCase {
    func testPipeline() throws { try verify(FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)) }
}
#else
@main struct Check {
    static func main() throws { try verify(URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)) }
}
#endif
private func verify(_ dir: URL) throws {
    let fm = FileManager.default
    try fm.createDirectory(at:dir,withIntermediateDirectories:true)
    try transferRegression(dir.appendingPathComponent("ExchangeTest"))
    try verifyUSBCard(dir.appendingPathComponent("Exchange"))
    // 自建合成样本，CI 与精简系统均无需桌面壁纸或私人相片。
    let url=dir.appendingPathComponent("sample.jpg")
    guard let context=CGContext(data:nil,width:1200,height:800,bitsPerComponent:8,bytesPerRow:0,
        space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue),
        let jpeg=CGImageDestinationCreateWithURL(url as CFURL,"public.jpeg" as CFString,1,nil)
        else {throw failure("无法创建回归样本")}
    context.setFillColor(red:0.3,green:0.64,blue:0.85,alpha:1)
    context.fill(CGRect(x:0,y:0,width:1200,height:800))
    context.setFillColor(red:0.96,green:0.72,blue:0.3,alpha:1)
    context.fillEllipse(in:CGRect(x:500,y:300,width:200,height:200))
    CGImageDestinationAddImage(jpeg,context.makeImage()!,nil)
    guard CGImageDestinationFinalize(jpeg) else {throw failure("无法写入样本")}
    let photo=try Photo.read(url)
    try verifyIngest(dir.appendingPathComponent("Ingest"),url)
    let fixture=URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/LegacyLayouts.json")
    precondition(Layout.catalog.count==6 && Layout.catalog.allSatisfy{$0.category=="智能模板"})
    let extra=fm.fileExists(atPath:fixture.path) ? try JSONDecoder().decode([Layout].self,from:Data(contentsOf:fixture)):[]
    let layouts=Layout.catalog+extra
    let pack = CameraBack.available
    var p = Project(photos:[photo])
    p.name = "海岸"
    p.cameraID = pack.first?.id
    var count = 0
    for layout in layouts {
        p.apply(layout)
        if pack.isEmpty && layout.category=="智能模板" {
            p.setDevice(CameraKit(),renderBacks:true)
            precondition(!p.pages.contains{$0.items.contains{$0.role=="camera"}})
        }
        try p.validate()
        for _ in 0..<(p.alternate.isEmpty ? 1 : 2) {
            for index in p.pages.indices {
                p.index = index
                if pack.isEmpty && p.page.items.contains(where: { $0.role=="camera" }) { continue }
                try autoreleasepool {
                    let image = try Renderer.render(p,limit:240)
                    precondition(max(image.width,image.height)==240)
                    count += 1
                }
            }
            p.flip()
        }
    }
    print("通过版式渲染",count)
    var printPhoto=photo
    printPhoto.model="LUMIX S9";printPhoto.lens="LUMIX S 18–40mm F4.5–6.3"
    printPhoto.date="2026.11.23 16:58";printPhoto.exposure="35 mm  ·  ƒ/5.6  ·  1/400 s  ·  ISO 100"
    for face in [PrintFace.wenKai,.xiaoWei,.garamond,.cursive,.condensed] {
        precondition(face.face(60).fontName==face.rawValue,"字体未注册 \(face)")
    }
    for layout in Layout.editions {
        for mode in ["新作","竖版新作","无资料新作"] {
            var input=printPhoto
            input.name=mode=="竖版新作" ? "After the Tide":"山海之间"
            input.width=mode=="竖版新作" ? 1080:1620
            input.height=mode=="竖版新作" ? 1620:1080
            if mode=="无资料新作" {
                input.name="IMG_5266";input.model="";input.lens="";input.exposure="";input.date=""
            }
            var work=Project(photos:[input])
            work.apply(layout);work.setDevice(CameraKit())
            try work.validate()
            if mode=="无资料新作" {
                var titled=work
                let index=titled.page.titleIndex!
                precondition(titled.page.items[index].value=="")
                titled.page.items[index].value="望潮"
                for design in Layout.editions {
                    titled.apply(design)
                    precondition(titled.page.customTitle=="望潮")
                }
            }
            let roundTrip=try JSONDecoder().decode(Project.self,from:JSONEncoder().encode(work))
            precondition(roundTrip==work)
            try Output.png.export(roundTrip,at:dir.appendingPathComponent(mode+layout.name+".png"),scale:1)
        }
    }
    print("应用内五款字体、\(Layout.editions.count) 套独立新作、横竖构图与无 EXIF 导出通过")
    for layout in Layout.prints {
        var design=Project(photos:[printPhoto])
        design.apply(layout);design.setDevice(CameraKit())
        try Output.png.export(design,at:dir.appendingPathComponent(layout.name+".png"),scale:1)
    }
    for dim in [(1440,960),(960,1440),(1600,900),(2400,680)] {
        for layout in Layout.prints {
            var item=printPhoto
            item.width=dim.0;item.height=dim.1
            item.name="山与海之间  Between Tides"
            let page=layout.printSheet(item,0)
            for layer in page.items {
                precondition(layer.x>=0 && layer.y>=0 && layer.frame.maxX<=page.w+0.01 && layer.frame.maxY<=page.h+0.01,"\(layout.name) 元素越界 \(layer)")
            }
            if dim.0==1440 || dim.0==960 {
                var work=Project(photos:[item])
                work.apply(layout);work.setDevice(CameraKit())
                try Output.png.export(work,at:dir.appendingPathComponent((dim.0==1440 ? "横幅":"竖幅")+layout.name+".png"),scale:1)
            }
            item.name="IMG_5266";item.date="";item.exposure="";item.lens="";item.model=""
            let blank=layout.printSheet(item,0)
            precondition(!blank.items.contains{$0.role=="text"})
            if dim.0==1600 {
                var proof=Project(photos:[item])
                proof.apply(layout);proof.setDevice(CameraKit())
                try Output.png.export(proof,at:dir.appendingPathComponent("无参数"+layout.name+".png"),scale:1)
            }
            item.name="长标题测试 山与海之间 The Last Light of the Distant Pacific"
            precondition(item.printTitle.count<=26)
            if dim.0==1440 && layout.name=="画册扉页" {
                var proof=Project(photos:[item]);proof.apply(layout)
                try Output.png.export(proof,at:dir.appendingPathComponent("长标题.png"),scale:1)
            }
        }
    }
    for style in [Layout.prints[3],Layout.prints[5]] {
        var longLens=printPhoto
        longLens.model="DC-S5";longLens.lens="LUMIX S 20–60mm F3.5–5.6"
        var layout=Project(photos:[longLens])
        layout.apply(style)
        layout.setDevice(CameraKit())
        let reopened=try JSONDecoder().decode(Project.self,from:JSONEncoder().encode(layout))
        precondition(reopened.page.items.contains{$0.role=="device" && $0.value=="S5" && $0.binding==CameraLens.zoom.rawValue})
        try Output.png.export(reopened,at:dir.appendingPathComponent("S5"+style.name+".png"),scale:1)
    }
    let folder=dir.appendingPathComponent("batch")
    try fm.createDirectory(at:folder,withIntermediateDirectories:true)
    let cube=folder.appendingPathComponent("Invert.cube")
    try "LUT_3D_SIZE 2\n1 1 1\n0 1 1\n1 0 1\n0 0 1\n1 1 0\n0 1 0\n1 0 0\n0 0 0\n".write(to:cube,atomically:true,encoding:.utf8)
    let forms=folder.appendingPathComponent("forms.cube")
    let rows=Array(repeating:"\t+.5 -1E-1 1.1e+0#ok",count:8).joined(separator:"\r\n")
    try ("\u{FEFF}TITLE \"测试\"\r\nLUT_3D_SIZE 2\nDOMAIN_MIN 0 0 0\nDOMAIN_MAX 1 1 1\n"+rows).write(to:forms,atomically:true,encoding:.utf8)
    let decoded=try colorCube(forms)
    precondition(decoded.data.withUnsafeBytes{Array($0.bindMemory(to:Float.self).prefix(4))}==[0.5,-0.1,1.1,1])
    for (i,row) in ["nan 0 1","1 1","1 2 3 4","1.1.1 1 1","1e100 0 1"].enumerated() {
        let bad=folder.appendingPathComponent("bad-\(i).cube")
        try ("LUT_3D_SIZE 2\n"+Array(repeating:row,count:8).joined(separator:"\n")).write(to:bad,atomically:true,encoding:.utf8)
        do {_=try colorCube(bad);fatalError("错误的网格行被接受")} catch {}
    }
    var graded=Project(photos:[printPhoto])
    graded.grades[0].lut=cube;graded.grades[0].look="Invert"
    var bad=graded;bad.photos[0].url=folder.appendingPathComponent("missing.heic")
    let batch=PhotoOutput.run([graded,bad,graded],folder:folder,format:.jpg){_ in}
    precondition(batch.files.count==2 && Set(batch.files).count==2 && batch.failures.count==1)
    for f in batch.files {let shot=try Photo.read(f);precondition(shot.width==photo.width && shot.height==photo.height)}
    let tiffs=PhotoOutput.run([graded,graded],folder:folder,format:.tiff){_ in}
    precondition(tiffs.files.count==2 && tiffs.failures.isEmpty)
    for f in tiffs.files {let shot=try Photo.read(f);precondition(shot.width==photo.width && shot.height==photo.height)}
    print("六组摄影版式、批量 LUT、原尺寸导出、同名避让和部分失败通过")
    p.apply(layouts[0])
    for back in pack {
        p.cameraID = back.id
        let raw = try back.image()
        precondition(CGRect(x:0,y:0,width:raw.width,height:raw.height).contains(back.screen))
        let _ = try Renderer.render(p,limit:980)
    }
    print("通过机背解码及绘制",pack.count)
    if !pack.isEmpty {
        for (index,id) in [(0,"s9-black"),(1,"s9-silver"),(2,"s9-black"),(3,"s5"),(4,"s5m2"),(5,"s5m2")] {
            guard pack.contains(where: { $0.id==id }) else { continue }
            p.cameraID = id
            p.apply(layouts[index])
            try Output.png.export(p,at:dir.appendingPathComponent("\(p.template).png"),scale:2)
        }
    }
    var page=Sheet(w:480,h:320)
    page.add("image",0,0,480,320)
    var vertical=Sheet(w:320,h:480)
    vertical.add("image",0,0,320,480)
    p.apply(Layout(name:"分页回归",category:"测试",landscape:Array(repeating:page,count:6),portrait:Array(repeating:vertical,count:6)))
    var broken=p
    broken.index=999
    precondition((try? Renderer.render(broken,limit:100))==nil)
    broken=p;broken.pages[0].items[0].source=999
    precondition((try? Renderer.render(broken,limit:100))==nil)
    precondition((try? Renderer.render(p,limit:Int.max))==nil)
    try Output.pdf.export(p,at:dir.appendingPathComponent("book.pdf"),scale:1)
    precondition(CGPDFDocument(dir.appendingPathComponent("book.pdf") as CFURL)?.numberOfPages == 6)
    let prior = p.pages
    p.flip()
    p.pages[0].paper = "000000"
    p.flip()
    precondition(prior==p.pages && p.alternate[0].paper=="000000")
    let fs = LibraryFiles(root:dir.appendingPathComponent(UUID().uuidString))
    var lib = Library()
    lib.projects = [p]
    try lib.save(fs)
    let check = try Library.read(fs)
    if check != lib { print(check.projects[0].photos==p.photos,check.projects[0].pages==p.pages,check.projects[0].grades==p.grades); throw failure("本地图书馆回读不一致") }
    let invalid = dir.appendingPathComponent("broken.S5L")
    try Data(repeating:0,count:22660).write(to:invalid)
    do { _ = try Slot.checkedData(invalid); fatalError("坏文件未拒绝") } catch {}
    let gray = dir.appendingPathComponent("gray.cube")
    try ("LUT_3D_SIZE 2\n"+Array(repeating:"0.5 0.5 0.5",count:8).joined(separator:"\n")).write(to:gray,atomically:true,encoding:.utf8)
    p.apply(nil)
    p.grades[0].lut = try fs.storeLUT(gray)
    p.apply(layouts[2])
    let img = try Renderer.render(p,limit:600)
    let pix = img.dataProvider!.data!
    let channels = CFDataGetBytePtr(pix)!.advanced(by:img.bytesPerRow*140+160*4)
    precondition(abs(Int(channels[0])-Int(channels[1]))<=1 && abs(Int(channels[1])-Int(channels[2]))<=1 && channels[0]>60 && channels[0]<220)
    if !pack.isEmpty {
        var grid=Project(photos:Array(repeating:photo,count:pack.count))
        grid.cameraIDs=pack.map{Optional($0.id)}
        let cols=5
        var catalog=Sheet(w:Double(cols*400),h:Double(((pack.count+cols-1)/cols)*335),paper:"f6f6f6")
        var centers:[CGPoint]=[]
        for (n,back) in pack.enumerated() {
            let x=Double((n%cols)*400),y=Double((n/cols)*335)
            catalog.add("camera",x+26,y+20,348,250,source:n)
            catalog.text(back.title,x+8,y+285,384,16,align:"center",bold:true)
            let z=min(348/Double(back.width),250/Double(back.height))
            centers.append(CGPoint(x:x+200+(back.screen.midX-Double(back.width)/2)*z,
                                   y:y+145+(back.screen.midY-Double(back.height)/2)*z))
        }
        grid.pages=[catalog]
        try Output.png.export(grid,at:dir.appendingPathComponent("机背校样.png"),scale:1)
        grid.grades=Array(repeating:p.grades[0],count:pack.count)
        let sheet=try Renderer.render(grid,limit:Int(max(catalog.w,catalog.h)))
        let pixels=sheet.dataProvider!.data!
        for (n,pt) in centers.enumerated() {
            let start=CFDataGetBytePtr(pixels)!.advanced(by:Int(pt.y)*sheet.bytesPerRow+Int(pt.x)*4)
            precondition((125...130).contains(start[0]) && (125...130).contains(start[1]) && (125...130).contains(start[2]),pack[n].title)
        }
        print("机背屏幕中心 LUT 像素检查",centers.count)
    }
    var second=photo
    second.model="DC-S5M2"
    var mixed=Project(photos:[photo,second])
    mixed.apply(layouts[0])
    precondition(mixed.cameraID==nil)
    mixed.cameraID="s9-silver"
    mixed.index=1
    precondition(mixed.cameraID=="s5m2")
    mixed.apply(layouts[5])
    precondition(mixed.cameraIDs==["s9-silver","s5m2"])
    let labData=Data(#"{"filter":[{"title":"Test","code":"T","creator":{"name":"Sample"},"thumbnail":{"path":"/lut/a.png"}}]}"#.utf8)
    let lab=try Community.parseLab(labData,top:false)
    precondition(lab.first?.author=="Sample")
    let html = #"<li data-small="/photo.jpg"><h2>by Example</h2><a href="https://oss.panasonicshuma.cn/test.zip">test</a></li>"#
    let song=try Community.parseSong(html,address:URL(string:"https://www.panasonicshuma.cn/")!)
    precondition(song.count==1 && song.first?.name=="test")
    let detail=Data(#"{"code":"T","title":"Test","overview":"样片说明","file":{"grid33":"33.zip","grid17":"17.zip"},"photo_style":"STD","thumbnail":{"path_original":"/lut/b.jpg"},"download_number":101}"#.utf8)
    let detailed=try Community.parseDetail(detail,for:lab[0])
    precondition(detailed.author=="Sample" && detailed.style=="STD" && detailed.grids==[17,33] && detailed.image==lab[0].image && detailed.original?.lastPathComponent=="b.jpg" && detailed.downloads==101)
    do {
        var indexed=Library()
        indexed.remember(lab);indexed.remember([detailed]);indexed.remember(lab)
        precondition(indexed.discoveryIndex?.count==1 && indexed.discoveryIndex?.first?.style=="STD")
        let linked=p.grades[0].lut!
        indexed.projects=[p]
        indexed.presets=[Preset(name:"A",url:linked)]
        indexed.presets[0].name="Coast01"
        indexed.presets[0].collection="海岸"
        let folder=LibraryFiles(root:dir.appendingPathComponent(UUID().uuidString))
        try indexed.save(folder)
        let after=try Library.read(folder)
        precondition(after.presets.first?.name=="Coast01" && after.projects[0].grades[0].lut==after.presets[0].url)
        precondition(after.discoveryIndex?.first?.overview=="样片说明")
        print("社区索引增量合并、保存回读与改名后作品引用通过")
    }
    let club = #"<li data-small="/photo.jpg"><h2>by Jon Simo 暮色</h2><p class="dot">电影感</p><a href="https://oss.panasonicshuma.cn/new/sig/uploadfiles/test.zip"></a></li>"#
    let sample=try Community.parseSong(club,address:URL(string:"https://www.panasonicshuma.cn/RealtimeLUTLibrary/list.aspx?lcid=32")!)[0]
    precondition(sample.name=="暮色" && sample.author=="Jon Simo" && sample.overview=="电影感" && sample.key=="/uploadfiles/test.zip" && sample.topic=="人像")
    let old=try JSONDecoder().decode(CommunityEntry.self,from:Data(#"{"id":"T","name":"Test","author":"Sample"}"#.utf8))
    precondition(old.original==nil && old.grids==nil)
    print("通过社区列表、详情、旧收藏、松影作者与临时链接解析")
    let card=Card(root:dir.appendingPathComponent("Simulator"))
    try fm.createDirectory(at:card.root,withIntermediateDirectories:true)
    var bytes=Data(repeating:0,count:22660)
    bytes.replaceSubrange(0..<4,with:"S5L1".utf8)
    let checksum=bytes.withUnsafeBytes { ptr in UInt32(crc32(0,ptr.bindMemory(to:UInt8.self).baseAddress!.advanced(by:64),22596)) }
    withUnsafeBytes(of:checksum.littleEndian) { bytes.replaceSubrange(12..<16,with:$0) }
    let src=dir.appendingPathComponent("good.S5L")
    try bytes.write(to:src)
    let slot1=try card.append(src)
    do {_=try card.append(src);fatalError("相同 S5L 不应重复占用槽位")} catch {}
    var secondBytes=bytes
    secondBytes[16]=65
    let nextSource=dir.appendingPathComponent("second.S5L")
    try secondBytes.write(to:nextSource)
    let slot2=try card.append(nextSource)
    precondition(slot1.stem=="001" && slot2.stem=="002")
    let first=try Data(contentsOf:slot1)
    precondition(first==bytes)
    var handle:OpaquePointer?
    let db=card.root.appendingPathComponent("library.db")
    let sql="CREATE TABLE assets (abs_path TEXT,paired_path TEXT,starred INTEGER,has_edits INTEGER,date_taken TEXT); INSERT INTO assets VALUES ('"+photo.url.path.replacingOccurrences(of:"'",with:"''")+"','',1,1,'');"
    let opened=sqlite3_open(db.path,&handle)
    let created=sqlite3_exec(handle,sql,nil,nil,nil)
    sqlite3_close(handle)
    precondition(opened==SQLITE_OK && created==SQLITE_OK)
    let priorDB=try Data(contentsOf:db)
    let legacy=try Legacy.read(card.root,into:fs)
    let afterDB=try Data(contentsOf:db)
    precondition(priorDB==afterDB && legacy.photos.first?.favorite==true && legacy.recipes==1 && legacy.presets.count==2)
    print("通过旧库副本导入与原库字节一致性检查")
    let backup=try CardArchive.create(from:card,in:dir)
    let other=Card(root:dir.appendingPathComponent("Other"))
    try fm.createDirectory(at:other.root,withIntermediateDirectories:true)
    try CardArchive.restore(from:backup,to:other)
    let stored=try Data(contentsOf:other.directory.appendingPathComponent("001.S5L"))
    precondition(stored==first)
    do {try CardArchive.restore(from:backup,to:other); fatalError("禁止覆盖现有 LUT 目录")} catch {}
    print("通过备份校验、恢复到空卡、拒绝覆盖现有目录")
    let index=card.directory.appendingPathComponent("S5L.TXT")
    try Data("broken".utf8).write(to:index)
    do { _=try card.append(src);fatalError("错误的索引应当阻止写卡") } catch {}
    let files=try card.files()
    precondition(files.count==2)
    print("通过混合机型、社区离线样例和模拟卡空槽、索引冲突检查")
    for kind in [Output.jpg,.png,.tiff,.json] {
        let file = dir.appendingPathComponent("roundtrip."+kind.rawValue)
        try kind.export(p,at:file,scale:2)
        if kind == .json {
            let restored = try JSONDecoder().decode(Project.self,from:Data(contentsOf:file))
            precondition(restored==p)
        } else {
            let result = try Photo.read(file)
            let photoHeight=832.0*Double(photo.height)/Double(photo.width)
            let footer=photo.lens.isEmpty && photo.exposure.isEmpty ? 122.0:167.0
            let expectedHeight=64+photoHeight+footer
            precondition(result.width==1920 && abs(Double(result.height)-2*expectedHeight)<2)
        }
    }
    print("通过横竖版、草稿、LUT、坏文件、JPEG / PNG / TIFF / PDF / JSON 回读")
}

private func verifyUSBCard(_ root:URL) throws {
    let fm=FileManager.default
    try fm.createDirectory(at:root,withIntermediateDirectories:true)
    let card=Card(root:root)
    precondition(Card.lumix(vendor:"MATSHITA ",model:"DC-S9  ")=="DC-S9")
    precondition(Card.lumix(vendor:"Reader",model:"DC-S9")==nil)
    let file=root.appendingPathComponent("test.VLT")
    let header="# panasonic vlt file version 1.0\r\n# source vlt file \"\"\r\nLUT_3D_SIZE 17\r\n\r\n"
    let valid=header+String(repeating:"0 2048 4095\r\n",count:4913)
    try valid.write(to:file,atomically:true,encoding:.utf8)
    try fm.createSymbolicLink(at:root.appendingPathComponent("link.cube"),withDestinationURL:file)
    try fm.createDirectory(at:root.appendingPathComponent("folder.cube"),withIntermediateDirectories:false)
    let urls=try card.exchangeFiles()
    precondition(urls==[file])
    let snapshot=try LibraryFiles(root:root.appendingPathComponent("Local")).storeLUT(file)
    let data=try colorCube(snapshot)
    let rgb=data.data.withUnsafeBytes {Array($0.bindMemory(to:Float.self).prefix(4))}
    precondition(data.size==17 && rgb==[0,Float(2048)/4095,1,1])
    let invalid=root.appendingPathComponent("bad.vlt")
    try (header+String(repeating:"0 4096 1\n",count:4913)).write(to:invalid,atomically:true,encoding:.utf8)
    precondition(ExchangeLUT(invalid).grid==nil)
    let original=try String(contentsOf:file)
    precondition(original==valid)
    print("USB 机型、根目录筛选、VLT 归一化、本地副本、越界拒绝通过")
}

private func verifyIngest(_ dir:URL,_ original:URL)throws {
    let fm=FileManager.default
    let source=dir.appendingPathComponent("Card")
    let other=dir.appendingPathComponent("Card2")
    let dest=dir.appendingPathComponent("Pictures")
    let more=dir.appendingPathComponent("More")
    for folder in [source,other,dest,more] {try fm.createDirectory(at:folder,withIntermediateDirectories:true)}
    let first=source.appendingPathComponent("P100.heic")
    let again=other.appendingPathComponent("renamed.heic")
    try fm.copyItem(at:original,to:first)
    try fm.copyItem(at:original,to:again)
    precondition(PhotoIngest.cameraVolume(URL(fileURLWithPath:"/Volumes/TestCard/DCIM/110_PANA/f.jpg"))?.lastPathComponent=="TestCard")
    precondition(PhotoIngest.cameraVolume(URL(fileURLWithPath:"/Volumes/TestCard/dcim")) != nil)
    precondition(PhotoIngest.cameraVolume(URL(fileURLWithPath:"/Users/Test/Pictures/archive/DCIM/f.jpg"))==nil)
    precondition((try? PhotoIngest(existing:[],card:source))==nil)
    do {_=try PhotoIngest(existing:[],destination:source,card:source);fatalError("禁止复制回源卡")} catch {}
    var ingest=try PhotoIngest(existing:[],destination:dest,card:source)
    let output=ingest.run([first,again])
    precondition(output.added.count==1 && output.skipped==1 && output.failed==0)
    var library=Library()
    output.merge(into:&library)
    library.photos[0].favorite=true
    let local=library.photos[0].url
    let originalData=try Data(contentsOf:local)
    precondition(local.lastPathComponent=="P100.heic" && local.path.hasPrefix(dest.path))
    var second=try PhotoIngest(existing:library.photos,destination:more,card:other)
    let copy=second.run([again])
    let empty=try fm.contentsOfDirectory(atPath:more.path)
    precondition(copy.added.isEmpty && copy.skipped==1 && empty.isEmpty && copy.photos[0].favorite)
    let raw=source.appendingPathComponent("P100.RW2")
    try Data("raw bytes".utf8).write(to:raw)
    var third=try PhotoIngest(existing:library.photos,destination:dest,card:source)
    let pair=third.run([source])
    pair.merge(into:&library)
    precondition(library.photos.count==1 && library.photos[0].favorite && library.photos[0].raw != nil && pair.updates.count==1)
    var fourth=try PhotoIngest(existing:library.photos,destination:dest,card:source)
    let repeated=fourth.run([source])
    precondition(repeated.skipped==1 && repeated.added.isEmpty)
    // 在另一个目标文件夹再次导入，原片和配对 RAW 都不应重复制。
    var across=try PhotoIngest(existing:library.photos,destination:more,card:source)
    let matched=across.run([source])
    let copied=try fm.contentsOfDirectory(atPath:more.path)
    precondition(matched.skipped==1 && copied.isEmpty)
    let conflict=other.appendingPathComponent("P100.heic")
    var changed=originalData
    changed[changed.count-1] ^= 1
    try changed.write(to:conflict)
    var fifth=try PhotoIngest(existing:library.photos,destination:dest,card:other)
    let another=fifth.run([conflict])
    let after=try Data(contentsOf:local)
    precondition(another.added.count==1 && another.added[0].url.lastPathComponent=="P100-2.heic" && after==originalData)
    var direct=try PhotoIngest(existing:library.photos)
    let directResult=direct.run([again])
    precondition(directResult.skipped==1 && directResult.photos.first?.url==local)
    for model in ["DC-S9","DC-S5M2","DC-S5M2X","DC-GH7","DC-G9M2","DC-S1M2","DC-S1M2ES","DC-S1RM2"] {
        let spec=CameraLUTProfile.profile(model)
        precondition(spec == .library && spec?.warning(format:"cube",grid:25)==nil && spec?.warning(format:"CUBE",grid:65) != nil)
    }
    precondition(CameraLUTProfile.profile("DC-GH6")?.warning(format:"cube",grid:25) != nil)
    precondition(CameraLUTProfile.profile("DC-S5")?.warning(format:"cube",grid:17) != nil)
    precondition(CameraLUTProfile.profile("DC-GH5M2") == .logVLT && CameraLUTProfile.profile("DC-UNKNOWN")==nil)
    print("11 款机型规则、跨卡改名、重复批次、RAW 补齐、同名同大小异片与原件保护通过")
}

private func transferRegression(_ dir:URL)throws {
    let fm=FileManager.default
    let root=dir.appendingPathComponent("Mock")
    let archiveRoot=dir.appendingPathComponent("Saved")
    let dcim=root.appendingPathComponent("DCIM")
    try fm.createDirectory(at:dcim,withIntermediateDirectories:true)
    try fm.createDirectory(at:archiveRoot,withIntermediateDirectories:true)
    let marker=dcim.appendingPathComponent("DoNotTouch")
    try Data([4,6]).write(to:marker)
    let target=try CardTarget(root,fixture:"exfat")
    let cube="LUT_3D_SIZE 2\n0 0 0\n1 0 0\n0 1 0\n1 1 0\n0 0 1\n1 0 1\n0 1 1\n1 1 1\n"
    func preset(_ name:String,_ header:String="")throws->Preset {
        let url=dir.appendingPathComponent(name+".cube")
        try (header+cube).write(to:url,atomically:true,encoding:.utf8)
        return Preset(name:name,url:url)
    }
    let a=try preset("Sun","#LUMIXPHOTOSTYLE STD\n")
    let b=try preset("Moon")
    let c=try preset("Cloud","#valid\n")
    let d=try preset("LongName9","#tag\n")
    let emptyStyle=CubeStyle(Data(("#LUMIXPHOTOSTYLE \n"+cube).utf8))
    precondition(emptyStyle.issue==nil && emptyStyle.declared==nil)
    precondition(CubeStyle(Data("#LUMIXPHOTOSTYLE \n#LUMIXPHOTOSTYLE STD\n".utf8)).issue != nil)
    let cameraRows=[Entry(position:0,name:"A",kind:1,style:0),Entry(position:2,name:"../A:Test.vlt",kind:3,style:0)]
    let cameraBackup=try S9Backup(cameraRows,parent:archiveRoot)
    let blob=try Data(contentsOf:a.url)
    do {_=try cameraBackup.save(blob,entry:cameraRows[0]);fatalError("不能导出内置项")} catch Fault.protectedEntry {}
    let line=try cameraBackup.save(blob,entry:cameraRows[1])
    precondition(!S9Backup.filename(cameraRows[1]).contains("/") && S9Backup.filename(cameraRows[1]).hasSuffix(".cube"))
    do {_=try cameraBackup.save(blob,entry:cameraRows[1]);fatalError("不允许覆盖文件")} catch {}
    do {try cameraBackup.finalize([line],current:[cameraRows[0]]);fatalError("未检测到目录变化")} catch {}
    precondition(!fm.fileExists(atPath:cameraBackup.directory.appendingPathComponent("SHA256SUMS.txt").path))
    try cameraBackup.finalize([line],current:cameraRows)
    let repo=LibraryFiles(root:dir.appendingPathComponent("CameraStore"))
    let diff=try CameraComparison.inspect(cameraBackup.directory,against:[])
    precondition(diff.map(\.status)==[.new])
    let subset=try CameraComparison.export([diff[0]],to:cameraBackup.directory.deletingLastPathComponent())
    let readBack=try CameraComparison.inspect(subset,against:[])
    precondition(readBack.count==1 && readBack[0].digest==diff[0].digest && readBack[0].id==diff[0].id)
    let imported=try CameraComparison.additions(diff,existing:[],files:repo)
    let secondImport=try CameraComparison.additions(diff,existing:imported,files:repo)
    let identical=try CameraComparison.inspect(cameraBackup.directory,against:imported)
    let similar=try CameraComparison.inspect(cameraBackup.directory,against:[b])
    let conflictMatch=try CameraComparison.inspect(cameraBackup.directory,against:[Preset(name:cameraRows[1].name,url:b.url)])
    precondition(secondImport.isEmpty && imported.count==1 && identical.first?.status == .same)
    precondition(similar.first?.status == .similar && conflictMatch.first?.status == .different)
    try Data("changed".utf8).write(to:diff[0].file)
    do {_=try CameraComparison.additions(diff,existing:[],files:repo);fatalError("不能导入已变化的备份")} catch {}
    do {_=try CameraComparison.inspect(cameraBackup.directory,against:[]);fatalError("不能打开校验不符的备份")} catch {}
    print("机内与本地差异、新增、近似、同名冲突、二次导入和清单篡改检查通过")
    print("S9 只读备份、路径、固定项、保护已有文件、目录变化及空格调通过")
    let baked=try SlotBaker.bake(b,grid:17)
    let big=try SlotBaker.bake(b,grid:33)
    precondition(contentHash(baked)=="941f8536e99dfa0d524f6f9a71fe2c98593820bd8ddbdcef2f2e823a48ed6a92")
    precondition(contentHash(big)=="36738e066b149034741b32a6eabd56eff8298daf36902a59e420ab0c9846c2a8")
    precondition(baked.count==22660 && big.count==146756)
    precondition(CameraSupport.models.count==16 && CameraLUTProfile.profile("DC-L10") == .library)
    precondition(CameraLUTProfile.profile("DC-GH5S") == .logVLT && CameraLUTProfile.profile("DC-S1H") == .logVLT)
    precondition(CameraSupport(model:"DC-S5D",route:.luminol).supportsExtension && CameraLUTProfile.profile("DC-S5D")==nil)
    precondition(CameraSupport(model:"DC-S9",firmware:"2.0",route:.labUSB).canProbe)
    precondition(!CameraSupport(model:"DC-S9",firmware:"1.2",route:.tether).canProbe)
    let fixed=Entry(position:0,name:"VLog",kind:1,style:40)
    let firstSlot=Entry(position:2,name:"One",kind:3,style:0)
    let secondSlot=Entry(position:3,name:"Two",kind:3,style:0)
    let users=[fixed,firstSlot,secondSlot]
    let tc=CameraTexture.Cache(device:"Mock-A",version:"2.1",root:dir)!
    let td=CameraTexture.Cache(device:"Mock-B",version:"2.1",root:dir)!
    let sourceLook=CameraLook(entry:firstSlot,file:a.url,digest:contentHash(blob),grid:2,style:"STD",status:.new,local:nil)
    tc.store(sourceLook)
    guard let texture=tc.read(firstSlot) else {throw failure("缓存缺失")}
    let decoded=try colorCube(texture.file)
    let referenceCube=try colorCube(a.url)
    precondition(decoded.data==referenceCube.data && texture.digest==sourceLook.digest)
    precondition(td.read(firstSlot)==nil && CameraTexture.Cache(device:nil,version:"2.1",root:dir)==nil)
    precondition(tc.read(Entry(position:2,name:"Other",kind:3,style:0))==nil)
    precondition(tc.read(Entry(position:2,name:firstSlot.name,kind:3,style:42))==nil)
    try Data("broken".utf8).write(to:texture.file)
    precondition(tc.read(firstSlot)==nil)
    tc.remove(firstSlot.position)
    print("纹理缓存同片保真、设备隔离、格调变化、名称变更、损坏回退和清理通过")
    let send=try S9Upload(a.url,name:"New")
    let packet=try S9Change.upload(send,4,replace:false).packets(users)
    precondition(packet.count==2 && packet[0].body?.count==256 && packet[1].body==send.data)
    precondition(packet[1].command(4).le(12)==send.data.count)
    try send.verify(send.data)
    let afterSize=cube.replacingOccurrences(of:"LUT_3D_SIZE 2",with:"TITLE \"Loen\"\nLUT_3D_SIZE 2\n#LUMIXPHOTOSTYLE STD\n#GRAINEFFECT L50\n#COLORNOISE L1")
    try send.verify(Data(afterSize.utf8))
    let mismatch=afterSize.replacingOccurrences(of:"STYLE STD",with:"STYLE NAT")
    precondition((try? send.verify(Data(mismatch.utf8)))==nil)
    precondition(CubeStyle(Data(mismatch.replacingOccurrences(of:"NAT",with:"Vlog").utf8)).declared=="VLOG")
    let selection=S9Selection(rows:[fixed,secondSlot],urls:[a.url,b.url])
    let edits=try selection.plan([b,c,a])
    guard edits.count==2,case let .upload(u0,2,false)=edits[0],case let .upload(u1,4,false)=edits[1] else {fatalError("优先填充空位")}
    precondition(u0.name=="Moon" && u1.name=="STD-Sun" && u1.data==blob && a.name=="Sun")
    precondition(CameraTitle.preview(a,community:"VLOG")==u1.name)
    precondition(CameraTitle.preview(b,community:"V-Log")=="VLOG-Moon")
    precondition(CameraTitle.make("vlog-VLOG-Summer-V",declared:"VLOG")=="VLOG-Summer-V")
    precondition(CameraTitle.make("V-Log-Summer",declared:"VLOG")=="VLOG-Summer")
    precondition(CameraTitle.make("Plain",declared:"UNKNOWN",community:"VLOG")=="Plain")
    precondition(CameraTitle.make("Plain",declared:nil,community:"UNKNOWN")=="Plain")
    let longName=CameraTitle.make(String(repeating:"T",count:255),declared:"STD")
    precondition(longName.utf8.count==255 && longName.hasPrefix("STD-"))
    let prior=Entry(position:2,name:"std-sun",kind:3,style:2)
    precondition((try? S9Selection(rows:[prior],urls:[a.url]).plan([a]))==nil)
    let duplicateLabel=Preset(name:"STD-Sun",url:b.url)
    precondition((try? selection.plan([a,duplicateLabel]))==nil)
    let named=try S9Selection(rows:[],urls:[b.url],styles:[b.url:"VLOG"]).plan([b])
    guard case let .upload(fallback,_,_)=named[0] else {fatalError()}
    precondition(fallback.name=="VLOG-Moon" && fallback.style==nil)
    print("S9 格调命名、选择预览、冲突拒写、无声明回退、保留原名和数据通过")
    let added=Entry(position:2,name:u0.name,kind:3,style:0)
    let step1=[fixed,added,secondSlot]
    try edits[0].validate(before:selection.rows,after:step1,step:1)
    try edits[1].validate(before:step1,after:step1+[Entry(position:4,name:u1.name,kind:3,style:0)],step:1)
    precondition((try? edits[1].packets(step1+[Entry(position:4,name:"other",kind:3,style:0)]))==nil)
    precondition((try? selection.plan([b]))==nil)
    precondition((try? selection.plan([Preset(name:"two",url:a.url),b]))==nil)
    let duplicate=try preset("Duplicate")
    precondition((try? S9Selection(rows:users,urls:[b.url,duplicate.url]).plan([b,duplicate]))==nil)
    let full=(2...40).map{Entry(position:$0,name:"test-\($0)",kind:3,style:0)}
    precondition((try? S9Selection(rows:full,urls:[a.url]).plan([a]))==nil)
    if let path=ProcessInfo.processInfo.environment["VERIFY_LOCAL_CUBE"],let slot=ProcessInfo.processInfo.environment["VERIFY_S9_CUBE"] {
        let original=try S9Upload(URL(fileURLWithPath:path),name:"Loen")
        try original.verify(Data(contentsOf:URL(fileURLWithPath:slot)))
        print("Loen 本地文件与 S9 位置 25 的真实回读通过，格调",original.style ?? "-")
    }
    print("尺寸后格调、真实格调差异、混合大小写、批选空位、同名拒绝、重复文件、满库和中途占位通过")
    for cmd:S9Change in [.delete([0,2]),.rename(2,"Two"),.rename(2,"坏名字"),.move(2,0),.move(0,2),.upload(send,2,replace:false),.upload(send,4,replace:true),.upload(send,1,replace:false)] {
        precondition((try? cmd.packets(users))==nil)
    }
    let deleting=S9Change.delete([2,3])
    let removals=try deleting.packets(users)
    precondition(removals.map{$0.body!.le(8,2)}==[3,2])
    try deleting.validate(before:users,after:[fixed,firstSlot],step:0)
    precondition((try? deleting.validate(before:users,after:[fixed,secondSlot],step:0))==nil)
    let swapped=[fixed,Entry(position:2,name:"Two",kind:3,style:0),Entry(position:3,name:"One",kind:3,style:0)]
    try S9Change.move(3,2).validate(before:users,after:swapped,step:0)
    print("S9 写入封装、固定位置、同名拒绝、替换保护、逆序批删与逐步回读通过")
    let extensionFolder=dir.appendingPathComponent("Luminol")
    try fm.createDirectory(at:extensionFolder,withIntermediateDirectories:true)
    let extTarget=try CardTarget(extensionFolder,fixture:"msdos")
    var edit=try SlotEdit(extTarget)
    try edit.add(a,grid:17);try edit.add(b,grid:33)
    try edit.commit(backupFolder:archiveRoot)
    var reorder=try SlotEdit(extTarget)
    precondition(reorder.issues.isEmpty && reorder.order.count==2)
    reorder.order.reverse()
    try reorder.commit(backupFolder:archiveRoot)
    let proposed=dir.appendingPathComponent("Source.S5L")
    try baked.write(to:proposed)
    _=try Card(root:extensionFolder).append(proposed)
    let ordered=try SlotEdit(extTarget)
    precondition(ordered.order==["002.S5L","001.S5L","003.S5L"])
    let savedSlots=dir.appendingPathComponent("original-slots.json")
    try JSONEncoder().encode(reorder.originals).write(to:savedSlots)
    var recovered=ordered
    try recovered.restoreIndex(from:savedSlots)
    precondition(recovered.order==["001.S5L","002.S5L","003.S5L"] && recovered.additions.isEmpty)
    let afterPreview=try SlotEdit.read(extTarget)
    precondition(afterPreview==ordered.originals)
    var corrupt=reorder.originals
    corrupt["001.S5L"]=Data([1,2,3])
    try JSONEncoder().encode(corrupt).write(to:savedSlots)
    do {try recovered.restoreIndex(from:savedSlots);fatalError("必须拒绝不同槽位的快照")} catch {}
    let priorSlots=ordered.originals
    do {try ordered.commit(backupFolder:archiveRoot,after:{_ in throw failure("模拟回滚")});fatalError("应当中止")} catch {}
    let rolled=try SlotEdit.read(extTarget)
    precondition(rolled==priorSlots)
    try ordered.commit(backupFolder:archiveRoot)
    let repaired=try SlotEdit(extTarget)
    precondition(repaired.issues.isEmpty && repaired.mapping.count==3 && repaired.order==ordered.order)
    print("模拟 Luminol 转换、批次、重排、追加保序、映射补齐和中断回滚通过")
    let conflict=root.appendingPathComponent("CLOUD.CUBE")
    try Data([7]).write(to:conflict)
    let plan=try CardTransfer(target:target,model:"DC-S9",presets:[a,b,c],styles:[a.url:"NAT"])
    precondition(plan.pending.count==2 && plan.items.first?.style=="STD" && plan.items.first?.community=="NAT" && plan.items[1].style==nil)
    let fat=try CardTransfer(target:CardTarget(root,fixture:"msdos"),model:"DC-S9",presets:[d])
    precondition(fat.pending.isEmpty)
    do {try plan.commit(after:{_ in throw failure("模拟中断")});fatalError("未中断")} catch {}
    let retry=try CardTransfer(target:target,model:"DC-S9",presets:[a,b,c])
    precondition(retry.pending.map(\.id)==[b.url])
    try retry.commit()
    let final=try CardTransfer(target:target,model:"DC-S9",presets:[a,b,c])
    let same=try Data(contentsOf:conflict)
    precondition(final.pending.isEmpty && same==Data([7]))
    let card=Card(root:root)
    let backup=try CardArchive.create(from:card,in:archiveRoot)
    let restore=dir.appendingPathComponent("Restore")
    try fm.createDirectory(at:restore,withIntermediateDirectories:true)
    try CardArchive.restore(from:backup,to:Card(root:restore))
    let legacyRoot=dir.appendingPathComponent("Version1")
    let sub=legacyRoot.appendingPathComponent("MODS")
    try fm.createDirectory(at:sub,withIntermediateDirectories:true)
    try Data([3]).write(to:sub.appendingPathComponent("old"))
    let v1=try CardArchive(date:Date(),entries:CardArchive.inventory(legacyRoot))
    try JSONEncoder().encode(v1).write(to:legacyRoot.appendingPathComponent("archive.json"))
    let clean=dir.appendingPathComponent("Empty")
    try fm.createDirectory(at:clean,withIntermediateDirectories:true)
    try CardArchive.restore(from:legacyRoot,to:Card(root:clean))
    let v1data=try Data(contentsOf:clean.appendingPathComponent("MODS/old"))
    precondition(v1data==Data([3]))
    let restored=try CardArchive.inventory(restore)
    let before=try CardArchive.inventory(root)
    precondition(before==restored && before.count==3 && !fm.fileExists(atPath:restore.appendingPathComponent("DCIM").path))
    let old=try CardTransfer(target:target,model:"DC-S9",presets:[d])
    try fm.moveItem(at:root,to:dir.appendingPathComponent("Removed"))
    try fm.createDirectory(at:root,withIntermediateDirectories:true)
    do {try old.commit();fatalError("不能向已换卡的路径提交")} catch {}
    let blank=try fm.contentsOfDirectory(atPath:root.path)
    precondition(blank.isEmpty)
    print("模拟卡差异、格调来源、同名冲突、断连恢复、身份更换、根 LUT 回读与 DCIM 隔离通过")
}
