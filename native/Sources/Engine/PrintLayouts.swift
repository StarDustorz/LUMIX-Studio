import AppKit
import SceneKit

enum PrintFace:String,CaseIterable,Identifiable {
    case wenKai="LXGWWenKai-Light",xiaoWei="ZCOOLXiaoWei-Regular"
    case garamond="CormorantGaramond-Medium",cursive="CormorantGaramond-Italic",condensed="BarlowCondensed-Medium"
    case modern="AvenirNext-DemiBold",book="Baskerville",italic="Baskerville-Italic"
    case editorial="Didot",number="DINAlternate-Bold",song="Songti SC",mono="Menlo-Regular"
    case kai="Kaiti SC",ping="PingFangSC-Medium"
    case system="SF Pro",digits="SF Figures",light="STSongti-SC-Light"
    var id:String {rawValue}
    var name:String {
        switch self {
        case .wenKai:return "霞鹜文楷"
        case .xiaoWei:return "站酷小薇"
        case .garamond:return "Cormorant"
        case .cursive:return "Cormorant Italic"
        case .condensed:return "Barlow Condensed"
        case .modern:return "Avenir"
        case .book:return "Baskerville"
        case .italic:return "Baskerville Italic"
        case .editorial:return "Didot"
        case .number:return "DIN"
        case .song:return "宋体"
        case .kai:return "楷体"
        case .ping:return "苹方"
        case .mono:return "Menlo"
        case .system:return "SF Pro"
        case .digits:return "等宽数字"
        case .light:return "细宋"
        }
    }
    private static func register(_ path:String) {
        #if SWIFT_PACKAGE
        let root=Bundle.module.resourceURL?.appendingPathComponent("Fonts")
        #else
        let root=Bundle.main.bundleURL.pathExtension=="app"
            ? Bundle.main.resourceURL?.appendingPathComponent("Fonts")
            : URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fonts")
        #endif
        guard let root=root else {return}
        let url=root.appendingPathComponent(path)
        let archive=url.appendingPathExtension("lzfse")
        if FileManager.default.fileExists(atPath:archive.path) {
            guard let bytes=try? NSData(contentsOf:archive,options:.mappedIfSafe).decompressed(using:.lzfse),
                  let source=CGDataProvider(data:bytes as CFData),let font=CGFont(source) else {return}
            CTFontManagerRegisterGraphicsFont(font,nil)
        } else {
            CTFontManagerRegisterFontsForURL(url as CFURL,.process,nil)
        }
    }
    // 静态初始化由 Swift 保证线程安全。系统字体不触发任何文件访问。
    private static let wen:Void=register("WenKai/LXGWWenKai-Light.ttf")
    private static let xiao:Void=register("XiaoWei/ZCOOLXiaoWei-Regular.ttf")
    private static let roman:Void=register("Cormorant/CormorantGaramond-Medium.otf")
    private static let script:Void=register("Cormorant/CormorantGaramond-Italic.otf")
    private static let narrow:Void=register("Barlow/BarlowCondensed-Medium.ttf")
    func face(_ size:CGFloat)->NSFont {
        switch self {
        case .wenKai:_=Self.wen
        case .xiaoWei:_=Self.xiao
        case .garamond:_=Self.roman
        case .cursive:_=Self.script
        case .condensed:_=Self.narrow
        case .system:return .systemFont(ofSize:size,weight:.medium)
        case .digits:return .monospacedDigitSystemFont(ofSize:size,weight:.regular)
        case .song:return NSFont(name:"STSongti-SC-Regular",size:size) ?? .systemFont(ofSize:size)
        case .kai:return NSFont(name:"STKaitiSC-Regular",size:size) ?? .systemFont(ofSize:size)
        default:break
        }
        return NSFont(name:rawValue,size:size) ?? .systemFont(ofSize:size)
    }
}

extension Layout {
    static let prints=["底片签名","画册扉页","暗房","取景之外","光谱","相机手记"].map {
        Layout(name:$0,category:"摄影排版",landscape:[],portrait:[])
    }
    func printSheet(_ photo:Photo,_ index:Int)->Sheet {
        let w=1440.0
        let ratio=Double(photo.height)/Double(max(1,photo.width))
        let model=photo.model.trimmingCharacters(in:.whitespacesAndNewlines)
        let date=String(photo.date.prefix(10))
        let caption=photo.printTitle
        let title=model.isEmpty ? caption:model
        let lens=photo.lens
        let facts=photo.exposure
        let settings=facts.components(separatedBy:"·").map{$0.trimmingCharacters(in:.whitespaces)}
        var sheet=Sheet(w:w,h:w*ratio)
        func type(_ slot:String,_ value:String,_ face:PrintFace,_ size:Double,_ x:Double,_ y:Double,_ width:Double,
                  _ color:String="212224",_ alignment:String="left",_ tracking:Double=0,_ lines:Int=1) {
            guard !value.isEmpty else {return}
            sheet.items.append(Element(role:"text",x:x,y:y,w:width,h:size*1.35*Double(lines),font:face.rawValue,
                ink:color,align:alignment,size:size,tracking:tracking,lines:lines,value:value,source:index,textSlot:slot))
        }
        func rule(_ x:Double,_ y:Double,_ length:Double,_ h:Double,_ color:String) {
            sheet.items.append(Element(role:"box",x:x,y:y,w:length,h:h,fill:color,source:index))
        }
        func photograph(_ x:Double,_ top:Double,_ width:Double)->Double {
            sheet.add("image",x,top,width,width*ratio,source:index)
            return top+width*ratio
        }
        switch name {
        case "底片签名":
            let secondary=lens.isEmpty ? date:lens
            let hasNotes = !title.isEmpty || !secondary.isEmpty || !facts.isEmpty
            let inset=hasNotes ? 0.0:26.0
            let y=photograph(inset,inset,w-2*inset)
            sheet.h=y+(hasNotes ? 100:inset)
            type("title",title,.system,32,42,y+28,352,"191A19","left",1)
            type("lens",secondary,.digits,23,title.isEmpty ? 42:406,y+35,title.isEmpty ? 710:394,"5D6060")
            type("facts",facts,.digits,24,816,y+34,582,"303231","right",0.2)
        case "画册扉页":
            sheet.paper="F7F4EC"
            let margin=ratio>1.2 ? 152.0:174.0
            let width=w-2*margin
            let top=min(214,max(115,width*ratio*0.14))
            let y=photograph(margin,top,width)
            let heading=caption.isEmpty ? model:caption
            let notes=[date,settings.first ?? ""].filter{!$0.isEmpty}.joined(separator:"     /     ")
            sheet.h=y+(heading.isEmpty && notes.isEmpty ? top*1.24:254)
            type("title",heading,.book,57,margin,y+34,width*0.67,"302E29","left",1,2)
            type("date",notes,.italic,30,w-margin-width*0.31,y+91,width*0.31,"625E55","right",0.5)
        case "暗房":
            sheet.paper="141514"
            let margin=32.0
            let edge=1148.0
            let y=photograph(margin,margin,edge)
            sheet.h=max(446,y+margin)
            if sheet.h>y+margin {sheet.items[0].y=(sheet.h-(y-margin))/2}
            let x=1214.0
            type("title",title,.system,27,x,margin-3,194,"EEEFE9","left",1.1,2)
            type("lens",lens,.digits,18,x,margin+79,193,"A3A7A3","left",0,2)
            let step=min(46,max(26,(y-220)/6))
            let foot=sheet.h-margin
            let bottom=foot-(date.isEmpty ? 0:66)
            // 无拍摄参数时，右侧做成同一张底片的三个局部，可逐格重新取景。
            if facts.isEmpty && lens.isEmpty {
                let start=title.isEmpty ? margin:margin+96
                let cell=(bottom-start-24)/3
                for j in 0..<3 {
                    sheet.items.append(Element(role:"image",x:x,y:start+Double(j)*(cell+12),w:191,h:cell,
                        source:index,crop:1.8,panX:Double(j-1)*0.64,panY:Double(j-1)*0.72))
                }
            }
            if !facts.isEmpty {
                let start=bottom-Double(settings.count)*step
                rule(x,start-18,191,1,"575A56")
                for (j,value) in settings.enumerated() {
                    type("parameter-\(j)",value,.digits,step*0.61,x,start+Double(j)*step,194,"D9DAD6")
                }
            }
            type("date",date,.digits,21,x,foot-28,194,"B9BCB7","left",1.2)
        case "取景之外":
            sheet.paper="EFEDE7"
            let width=1040.0
            let y=photograph(0,0,width)
            sheet.h=max(486,y)
            if y<sheet.h {sheet.items[0].y=(sheet.h-y)/2}
            let compact=sheet.h<670
            type("title",title,.book,compact ? 39:48,1082,32,321,"2F302E","left",0.4,2)
            type("lens",lens,.system,20,1083,compact ? 142:170,308,"5D605F","left",0.35,2)
            let bodyW=compact ? 394.0:467.0
            let bodyH=bodyW*0.67
            let baseline=sheet.h*0.77
            sheet.add("device",w-bodyW-8,max(compact ? 198:225,baseline-bodyH*0.785),bodyW,bodyH,source:index)
            if sheet.h>=670 {type("facts",facts,.digits,18,1068,sheet.h-65,343,"585954","center")}
        case "光谱":
            sheet.paper="FAFAF8"
            let margin=68.0
            let y=photograph(margin,margin,w-2*margin)
            sheet.add("spectrum",margin,y+12,w-margin*2,24,source:index)
            sheet.h=y+(title.isEmpty && facts.isEmpty ? 104:171)
            type("title",title,.system,28,margin,y+81,516,"252928","left",2.1)
            type("facts",facts,.digits,23,620,y+85,w-620-margin,"565955","right",0.5)
        default:
            sheet.paper="F4F2EB"
            let rail=470.0
            let y=photograph(rail,0,w-rail)
            sheet.h=max(530,y)
            if y<sheet.h {sheet.items[0].y=(sheet.h-y)/2}
            type("date",date.replacingOccurrences(of:".",with:" / "),.italic,29,45,39,392,"6E5843","left",0.7)
            let start=date.isEmpty ? 22.0:85.0
            type("title",title,.book,52,43,start,385,"272B28","left",0.6,2)
            let bodyW=min(449,(sheet.h-(title.isEmpty ? 124:336))/0.69)
            let bodyH=bodyW*0.69
            let bottom=sheet.h-(facts.isEmpty ? 34:87)
            let lensY=start+145
            if !title.isEmpty && bottom-bodyH>lensY+63 {
                type("lens",lens,.system,21,46,lensY,365,"4D4D43","left",0.35,2)
            }
            type("facts",facts,.digits,20,34,sheet.h-61,402,"5C5D59","center")
            sheet.add("device",(rail-bodyW)/2,bottom-bodyH,bodyW,bodyH,source:index)
        }
        return sheet
    }
}

extension Photo {
    // 不把常见的相机流水号、散列文件名当作题名印在纸面上。
    var printTitle:String {
        let raw=name.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !raw.isEmpty,raw.range(of:"^(?:[0-9a-f]{16,}|_?(?:img|dscf?|p|lumix|pxl|r|l|dcim)[-_ ]?[0-9]{3,}|[0-9]{6,}|wallhaven-)",options:[.regularExpression,.caseInsensitive])==nil else {return ""}
        return raw.count>26 ? String(raw.prefix(25))+"…":raw
    }
}

// 模板只存机身和镜头选择。每个输出尺寸都由同一套三维几何重新渲染。
enum PrintDevice {
    private static let lock=NSLock()
    private static var model:S9Assembly?
    static func render(_ item:Element,photo:CGImage,width:Int,back:Bool)throws->CGImage {
        lock.lock();defer{lock.unlock()}
        try Task.checkCancellation()
        let kit=CameraKit(body:item.value=="S5" ? .s5:.s9,lens:CameraLens(rawValue:item.binding ?? "") ?? .compact)
        if model?.kit != kit {model=S9Assembly(kit:kit)}
        guard let rig=model,let gpu=MTLCreateSystemDefaultDevice() else {throw failure("无法渲染相机")}
        let renderer=SCNRenderer(device:gpu,options:nil)
        // 图层允许单独调整宽高。限制两轴的离屏缓冲尺寸，避免窄图层分配超大纹理。
        let aspect=min(8,max(0.125,item.w/item.h))
        let span=min(Int(3600*min(1,aspect)),max(320,width))
        rig.setScreen(back ? photo:nil,fill:true)
        defer {rig.setScreen(nil)}
        rig.position(back ? S9Pose(azimuth:162,elevation:10):S9Pose(azimuth:-26,elevation:14),aspect:aspect)
        let deep=kit.lens == .zoom || kit.lens == .standard
        let padding=deep ? (back ? 14.0:32.0):0
        let scale=(kit.body == .s5 ? 188.0:166.0)+padding
        rig.lens.camera?.orthographicScale=max(scale,(deep ? 296:252)/aspect)
        renderer.scene=rig.scene;renderer.pointOfView=rig.lens
        SCNTransaction.flush()
        let result=renderer.snapshot(atTime:0,with:CGSize(width:span,height:max(1,Int(Double(span)/aspect))),antialiasingMode:.multisampling4X)
        guard let image=result.cgImage(forProposedRect:nil,context:nil,hints:nil) else {throw failure("相机渲染失败")}
        return image
    }
}
extension Project {
    mutating func setDevice(_ kit:CameraKit,renderBacks:Bool=false) {
        for i in pages.indices {
            // 仅在新套用版式且没有外部机背包时，使用现有的三维背面与屏幕。
            if renderBacks {
                for j in pages[i].items.indices where pages[i].items[j].role=="camera" {
                    pages[i].items[j].role="device"
                    pages[i].items[j].finish = .back
                }
            }
            for j in pages[i].items.indices where pages[i].items[j].role=="device" {
                let source=pages[i].items[j].source ?? 0
                guard photos.indices.contains(source) else {continue}
                let photo=photos[source]
                var matched=kit
                // 只对能确定的型号匹配，不将 S5M2 等同于初代 S5。
                switch CameraBack.match(photo.model) {
                case "s5":matched.body = .s5
                case "s9-black":matched.body = .s9
                default:break
                }
                let lens=photo.lens.lowercased().replacingOccurrences(of:"–",with:"-").replacingOccurrences(of:" ",with:"")
                if lens.contains("lumix") {
                    if lens.contains("18-40") {matched.lens = .compact}
                    else if lens.contains("20-60") {matched.lens = .zoom}
                    else if lens.contains("s50mmf1.8") {matched.lens = .standard}
                    else if lens.contains("s26mmf8") {matched.lens = .pancake}
                }
                pages[i].items[j].value=matched.body == .s5 ? "S5":"S9"
                pages[i].items[j].binding=matched.lens.rawValue
            }
        }
    }
}
