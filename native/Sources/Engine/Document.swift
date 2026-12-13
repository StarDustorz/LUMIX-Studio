import Foundation

struct Element: Codable, Equatable {
    var role: String
    var x, y, w, h: Double
    var fill, border, font, ink, align: String?
    var size, weight, tracking, turn: Double?
    var capacity, lines: Int?
    var value: String?
    var source: Int?
    var hidden: Bool?
    var opacity: Double?
    var crop: Double?
    var binding: String?
    var textSlot: String?
    var finish: PrintFinish?
    var panX, panY: Double?
    var frame: CGRect { CGRect(x:x,y:y,width:w,height:h) }
    var label: String {
        switch role {
        case "image": return "相片"
        case "device": return "三维相机"
        case "camera": return "相机机背"
        case "spectrum","palette": return "相片色卡"
        case "box": return "色块"
        default: return (value ?? "").isEmpty ? (binding ?? "文字") : value!
        }
    }
}

struct Sheet: Codable, Equatable {
    var w, h: Double
    var paper = "ffffff"
    var editionCaption:String?
    var items: [Element] = []
    mutating func add(_ role: String, _ x: Double, _ y: Double, _ width: Double, _ height: Double,
                      source: Int = 0, turn: Double = 0) {
        items.append(Element(role:role,x:x,y:y,w:width,h:height,turn:turn,source:source))
    }
    mutating func text(_ value: String, _ x: Double, _ y: Double, _ width: Double, _ size: Double,
                       align: String = "left", bold: Bool = false, binding: String? = nil, turn: Double = 0) {
        items.append(Element(role:"text",x:x,y:y,w:width,h:size*1.6,font:bold ? "sans":"mono",ink:"252525",
                  align:align,size:size,weight:bold ? 780:400, tracking:bold ? 0.3:0.65,turn:turn,value:value,binding:binding,textSlot:binding))
    }
}

struct Layout: Codable, Identifiable {
    var name, category: String
    var landscape, portrait: [Sheet]
    var id: String { name }
    static let smart = ["镜中景","侧影","留白","光影注脚","一日手记","光的对页"]
    static let catalog = smart.map { Layout(name:$0,category:"智能模板",landscape:[],portrait:[]) }

    func compose(_ photos: [Photo], title: String, vertical: Bool) -> [Sheet] {
        if Self.editions.contains(where:{$0.name==name}) {
            return photos.indices.map {i in
                let caption=photos.count==1 && title != photos[i].name ? title:photos[i].printTitle
                return editionSheet(photos[i],i,caption)
            }
        }
        if Self.prints.contains(where:{$0.name==name}) {return photos.indices.map{printSheet(photos[$0],$0)}}
        if Self.smart.contains(name) { return photos.indices.map { smartSheet($0,photo:photos[$0],title:photos.count==1 && title != photos[0].name ? title:photos[$0].printTitle) } }
        var pages = vertical ? portrait : landscape
        var slot = 0
        for page in pages.indices {
            let number = String(format:"%02d",page+1)
            var serial = 0
            for index in pages[page].items.indices {
                var layer = pages[page].items[index]
                if layer.role == "image" {
                    layer.source = slot % max(1,photos.count)
                    slot += 1
                } else if ["text","heading"].contains(layer.role) {
                    let length = layer.capacity ?? 0
                    if name == "四季照片日历" {
                        let labels = ["A YEAR IN PICTURES", "", number,
                                      Calendar(identifier:.gregorian).monthSymbols[page].uppercased(), ""] + Array("SMTWTFS").map(String.init)
                        let calendar = Calendar(identifier:.gregorian)
                        let dt = calendar.date(from:DateComponents(year:2027,month:page+1,day:1))!
                        let count = calendar.range(of:.day,in:.month,for:dt)!.count
                        layer.value = index < labels.count ? labels[index] : (index < count+12 ? String(index-11) : "2027")
                    } else if length <= 2 {
                        serial += 1
                        layer.value = String(format:"%02d",serial == 1 && pages.count > 1 ? page+1 : serial)
                    } else if layer.role == "heading" {
                        layer.value = title
                    } else if length > 32 {
                        layer.value = "把沿途的光影留在这里。\n\n" + title
                    } else {
                        let captions = [title, "FIELD NOTES", photos.first?.date ?? "", "Nº " + number]
                        layer.value = index == 0 ? "PHOTO JOURNAL   /   " + number : captions[index % captions.count]
                        if layer.value?.isEmpty == true { layer.value = title }
                    }
                }
                pages[page].items[index] = layer
            }
        }
        return pages
    }

    private func smartSheet(_ n:Int,photo:Photo,title:String)->Sheet {
        var s=Sheet(w:960,h:1280)
        let date=String(photo.date.prefix(10))
        func label(_ field:String,_ text:String,_ face:PrintFace,_ size:Double,_ x:Double,_ y:Double,_ w:Double,
                   _ align:String="left",_ ink:String="242622",_ lines:Int=1,_ turn:Double=0) {
            if text.isEmpty && field != "机型" {return}
            let binding=field=="题名" ? nil:field
            s.items.append(Element(role:"text",x:x,y:y,w:w,h:1.34*size*Double(lines),font:face.rawValue,ink:ink,
                                    align:align,size:size,tracking:face == .system ? 0.45:0.2,turn:turn,lines:lines,
                                    value:text,source:n,binding:binding,textSlot:field))
        }
        switch name {
        case "镜中景":
            s.paper="F6F5F0"
            label("机型",photo.model,.book,34,80,73,800,"center")
            s.add("camera",206,165,548,327,source:n)
            label("参数",photo.exposure,.digits,18,60,536,840,"center","54564D")
            s.add("image",0,photo.exposure.isEmpty ? 556:620,960,photo.exposure.isEmpty ? 724:660,source:n)
        case "侧影":
            s.paper="ECEEEB"
            label("题名",title,.book,35,60,46,834)
            s.add("camera",28,367,904,530,source:n,turn:-90)
            label("机型",photo.model,.system,22,-65,359,314,"center","323634",1,-90)
            s.add("spectrum",-25,1000,220,14,source:n,turn:-90)
            label("参数",photo.exposure,.digits,18,781,969,144,"right","555C58",4)
        case "留白":
            let height=832*Double(photo.height)/Double(max(1,photo.width))
            let edge=height+64
            let notes = !photo.lens.isEmpty || !photo.exposure.isEmpty
            s.h=edge+(notes ? 167:122)
            s.add("image",64,64,832,height,source:n)
            label("题名",title,.light,29,64,edge+37,482)
            if !photo.model.isEmpty {label("机型",photo.model,.system,21,578,edge+43,318,"right")}
            label("时间",photo.date,.italic,19,64,edge+91,237,"left","64635F")
            label("镜头",photo.lens,.system,14,311,edge+94,239,"right","64635F")
            label("参数",photo.exposure,.digits,14,572,edge+94,324,"right","565551")
        case "光影注脚":
            s.h=859
            s.add("image",26,26,908,668,source:n)
            label("机型",photo.model,.system,24,43,742,232,"left","242624",2)
            label("参数",photo.exposure,.digits,17,290,743,435)
            label("镜头",photo.lens,.system,15,290,782,435,"left","636561")
            s.add("camera",753,723,169,101,source:n)
        case "一日手记":
            s.paper="F5F1E7"
            let edge=960*Double(photo.height)/Double(max(1,photo.width))
            s.add("image",0,0,960,edge,source:n)
            let notes = !title.isEmpty || !date.isEmpty || !photo.exposure.isEmpty
            s.h=edge+(notes ? 210:94)
            label("题名",title,.book,40,44,edge+16,508,"left","302D28",2)
            label("时间",photo.date,.italic,24,574,edge+47,342,"right","744A38")
            label("参数",photo.exposure,.digits,15,535,edge+(date.isEmpty ? 53:98),380,"right","494A44")
            s.add("spectrum",46,s.h-54,206,10,source:n)
        default:
            s.paper="F6F5EF"
            s.h=720
            s.add("image",0,0,480,720,source:n)
            label("题名",title,.book,31,527,28,388,"left","282825",2)
            label("机型",photo.model,.system,19,528,115,379,"left","54534C")
            s.add("camera",532,230,376,243,source:n,turn:90)
            s.add("spectrum",529,584,381,11,source:n)
            label("时间",photo.date,.italic,22,529,640,381,"right","54534C")
        }
        return s
    }
}

struct Grade: Equatable, Codable, Hashable {
    var look = "原图"
    var lut: URL?
    var intensity = 1.0
    var exposure = 0.0
    var saturation = 1.0
}
struct Project: Equatable, Codable, Identifiable {
    var id = UUID()
    var name: String
    var photos: [Photo]
    var grades: [Grade]
    var template = "原幅"
    // 机型与配色按照片分别保存。同一张照片的屏幕和文字用同一份选择。
    var cameraIDs: [String?]
    var cameraID: String? {
        get { cameraIDs[page.items.compactMap(\.source).first ?? 0] }
        set { cameraIDs[page.items.compactMap(\.source).first ?? 0] = newValue }
    }
    var signature = ""
    var pages: [Sheet]
    var alternate: [Sheet] = []
    var portrait = true
    var index = 0
    var page: Sheet {
        get { pages[index] }
        set { pages[index] = newValue }
    }
    init(photos: [Photo]) {
        self.photos = photos
        cameraIDs = photos.map { CameraBack.match($0.model) }
        self.grades = photos.map { _ in Grade() }
        name = photos.count == 1 ? photos[0].name : "摄影手记"
        pages = Self.originals(photos)
    }
    static func originals(_ photos: [Photo]) -> [Sheet] {
        photos.enumerated().map { index,photo in
            var s = Sheet(w:Double(photo.width),h:Double(photo.height))
            s.add("image",0,0,s.w,s.h,source:index)
            return s
        }
    }
    mutating func apply(_ layout: Layout?) {
        index = 0
        template = layout?.name ?? "原幅"
        portrait = true
        if let layout=layout,Layout.editions.contains(where:{$0.name==layout.name}) {
            let previous=pages
            pages=photos.indices.map {i in
                let caption=photos.count==1 && name != photos[i].name ? name:photos[i].printTitle
                let custom=previous.indices.contains(i) ? previous[i].customTitle:nil
                return layout.editionSheet(photos[i],i,caption,custom:custom)
            }
        } else {
            pages = layout?.compose(photos,title:name,vertical:true) ?? Self.originals(photos)
        }
        alternate = layout == nil || layout!.landscape.isEmpty ? [] : layout!.compose(photos,title:name,vertical:false)
    }
    mutating func flip() {
        guard !alternate.isEmpty else { return }
        (pages, alternate) = (alternate,pages)
        index = min(index,pages.count - 1)
        portrait.toggle()
    }
    func validate() throws {
        guard !photos.isEmpty, grades.count == photos.count, cameraIDs.count == photos.count,
              pages.indices.contains(index), (alternate.isEmpty || pages.count == alternate.count),
              photos.allSatisfy({ $0.url.isFileURL && (1...1000000).contains($0.width) && (1...1000000).contains($0.height) }), grades.allSatisfy({ $0.lut?.isFileURL != false && (0...1).contains($0.intensity) }) else {
            throw failure("作品素材或当前页不完整")
        }
        for page in pages + alternate {
            guard page.w>=1, page.h>=1, page.w<=65536, page.h<=65536,
                  page.items.allSatisfy({ ($0.source.map { photos.indices.contains($0) } ?? true)
                      && abs($0.x)<=1000000 && abs($0.y)<=1000000
                      && (0...1).contains($0.opacity ?? 1) && abs($0.turn ?? 0)<=36000
                      && (0...100000).contains($0.w) && (0...100000).contains($0.h)
                      && (0.01...10000).contains($0.size ?? 12) && (1...4).contains($0.crop ?? 1) })
            else { throw failure("作品页面或图层索引无效") }
        }
    }
}

struct Preset: Codable, Hashable, Identifiable {
    var name: String
    var url: URL
    var favorite = false
    var collection:String?
    var tags:[String]?
    var author:String?
    var sample:URL?
    var previewPhoto:Photo?
    var family:String?
    var id: URL { url }
}
struct Library: Codable, Equatable {
    var schema = 1
    var photos: [Photo] = []
    var projects: [Project] = []
    var presets: [Preset] = []
    var active: UUID?
    var favorites: Set<String> = []
    var downloads: [CommunityEntry] = []
    var savedLooks: [CommunityEntry] = []
    var discoveryIndex:[CommunityEntry]?
    var cameraCovers:[String:CameraCover]?
    static func read(_ files: LibraryFiles) throws -> Library {
        guard FileManager.default.fileExists(atPath:files.manifest.path) else { return Library() }
        let library = try JSONDecoder().decode(Library.self,from:Data(contentsOf:files.manifest))
        guard library.schema == 1 else { throw failure("无法读取该版本的图库") }
        for project in library.projects { try project.validate() }
        return library
    }
    func save(_ files: LibraryFiles) throws {
        try FileManager.default.createDirectory(at:files.root,withIntermediateDirectories:true)
        try JSONEncoder().encode(self).write(to:files.manifest,options:.atomic)
    }
}
