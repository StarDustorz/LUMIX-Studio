import CoreGraphics
import Foundation
import ImageIO

// 机背外壳和屏幕是两个独立对象。屏幕坐标使用对应原文件的左上像素原点。
struct CameraBack: Identifiable, Hashable {
    let id: String
    let model: String
    let color: String
    let width, height: Int
    let screen: CGRect
    var title: String { color.isEmpty ? model : model + " · " + color }
    var url: URL { Resources.backs.appendingPathComponent(id + ".webp") }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
    private init(_ id:String, _ model:String, _ color:String, _ w:Int, _ h:Int,
                 _ left:Int,_ top:Int,_ right:Int,_ bottom:Int) {
        self.id = id; self.model = model; self.color = color
        width = w; height = h
        screen = CGRect(x:left,y:top,width:right-left,height:bottom-top)
    }
    static let catalog = [
        CameraBack("s9-black","LUMIX S9","黑色",1450,816,249,285,950,755),
        CameraBack("s9-silver","LUMIX S9","银黑",1450,814,249,284,951,756),
        CameraBack("s9-blue","LUMIX S9","夜蓝",1450,818,249,285,950,754),
        CameraBack("s9-red","LUMIX S9","深红",1450,818,249,285,950,754),
        CameraBack("s9-olive","LUMIX S9","橄榄绿",1450,818,249,285,951,754),
        CameraBack("s9-mint","LUMIX S9","薄荷绿",1450,814,250,285,950,754),
        CameraBack("s9-pink","LUMIX S9","樱花粉",1450,818,250,285,950,756),
        CameraBack("s9-titanium","LUMIX S9","钛金",1300,750,222,259,854,683),
        CameraBack("s9-orange","LUMIX S9","驼驼橙",1300,736,221,261,854,682),
        CameraBack("s5","LUMIX S5","",1438,1000,230,503,885,942),
        CameraBack("s5m2","LUMIX S5 II","",1322,1000,216,527,832,940),
        CameraBack("s1m2","LUMIX S1 II","",1338,1000,216,531,841,950),
        CameraBack("s1r2","LUMIX S1R II","",1328,1000,215,527,834,942),
        CameraBack("lumix-g100","LUMIX G100","",1400,951,263,394,994,884),
        CameraBack("lumix-g100d","LUMIX G100D","",1400,945,263,394,992,882),
        CameraBack("lumix-g6","LUMIX G6","",1400,987,268,430,1001,921),
        CameraBack("lumix-g7","LUMIX G7","",1400,918,296,398,962,846),
        CameraBack("lumix-g85","LUMIX G85","",1400,917,254,412,902,848),
        CameraBack("lumix-g9","LUMIX G9","",1400,918,233,458,822,850),
        CameraBack("lumix-g9-ii","LUMIX G9 II","",1400,1057,225,562,879,1001),
        CameraBack("lumix-g95","LUMIX G95","",1400,944,240,444,888,879),
        CameraBack("lumix-g97","LUMIX G97","",1400,947,224,457,863,884),
        CameraBack("lumix-gf10-black","LUMIX GF10","",1400,775,165,200,917,706),
        CameraBack("lumix-gf7","LUMIX GF7","",1400,775,165,197,917,702),
        CameraBack("lumix-gf8","LUMIX GF8","",1400,775,165,200,917,705),
        CameraBack("lumix-gf9-black","LUMIX GF9","",1400,777,166,199,917,703),
        CameraBack("lumix-gh4","LUMIX GH4","",1400,922,275,447,895,860),
        CameraBack("lumix-gh5","LUMIX GH5","",1400,931,255,438,896,868),
        CameraBack("lumix-gh5s","LUMIX GH5S","",1400,927,255,437,896,867),
        CameraBack("lumix-gh6","LUMIX GH6","",1400,980,198,503,822,923),
        CameraBack("lumix-gh7","LUMIX GH7","",1400,980,195,502,821,923),
        CameraBack("lumix-gm1-silver-black","LUMIX GM1","",1400,746,205,139,1018,687),
        CameraBack("lumix-gx7","LUMIX GX7","",1400,782,166,266,838,718),
        CameraBack("lumix-gx8","LUMIX GX8","",1400,791,285,310,910,727),
        CameraBack("lumix-gx85-silver-black","LUMIX GX85","",1400,776,179,255,860,712),
        CameraBack("lumix-gx9-black","LUMIX GX9","",1400,794,173,280,836,722),
        CameraBack("lumix-l10","LUMIX L10","",1400,777,231,266,897,719),
        CameraBack("lumix-lx100","LUMIX LX100","",1400,752,275,231,974,689),
        CameraBack("lumix-lx100-ii","LUMIX LX100 II","",1400,757,271,237,975,704)
    ]
    static var available: [CameraBack] { catalog.filter { FileManager.default.fileExists(atPath:$0.url.path) } }
    static func match(_ model: String) -> String? {
        let key = model.uppercased().trimmingCharacters(in:.whitespacesAndNewlines)
            .replacingOccurrences(of:"DC-",with:"").replacingOccurrences(of:"DMC-",with:"")
            .replacingOccurrences(of:"LUMIX ",with:"")
        if let exact = catalog.first(where:{ $0.model == "LUMIX " + key }) { return exact.id }
        return ["S5M2":"s5m2","S1M2":"s1m2","S1RM2":"s1r2","G9M2":"lumix-g9-ii","LX100M2":"lumix-lx100-ii"][key]
    }
    func image() throws -> CGImage {
        guard let source = CGImageSourceCreateWithURL(url as CFURL,nil),
              let image = CGImageSourceCreateImageAtIndex(source,0,nil),
              CGImageSourceGetStatusAtIndex(source,0) == .statusComplete,
              image.width == width, image.height == height else {
            throw failure("缺少或无法验证「\(title)」原始机背，请更换素材。")
        }
        return image
    }
}

enum Resources {
    static var directory: URL {
        let bundle = Bundle.main.resourceURL ?? Bundle.main.bundleURL
        if Bundle.main.bundleURL.pathExtension=="app" { return bundle }
        return URL(fileURLWithPath:#filePath).absoluteURL.deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Resources")
    }
    static var backs: URL {
        let external = directory.deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("CameraBacks")
        if FileManager.default.fileExists(atPath:external.path) { return external }
        return directory.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("_build/native/CameraBacks")
    }
}

// 取景器和导出使用相同的等比填充范围。位移用两边可裁掉的距离归一化。
struct PhotoFraming {
    let bounds:CGRect
    let overflow:CGSize
    init(source:CGSize,viewport:CGRect,zoom:Double) {
        bounds=viewport
        let factor=max(viewport.width/source.width,viewport.height/source.height)*zoom
        overflow=CGSize(width:max(0,source.width*factor-viewport.width)/2,
                        height:max(0,source.height*factor-viewport.height)/2)
    }
    func frame(x:Double,y:Double)->CGRect {
        bounds.insetBy(dx:-overflow.width,dy:-overflow.height)
            .offsetBy(dx:overflow.width*min(1,max(-1,x)),dy:overflow.height*min(1,max(-1,y)))
    }
    func pan(from start:CGPoint,by delta:CGSize)->CGPoint {
        func position(_ value:Double,_ change:Double,_ maximum:Double)->Double {
            maximum<0.001 ? 0:min(1,max(-1,value+change/maximum))
        }
        return CGPoint(x:position(start.x,delta.width,overflow.width),y:position(start.y,delta.height,overflow.height))
    }
}
