import SwiftUI
import UniformTypeIdentifiers

extension Preset {
    func matchesSearch(_ search:String,source:CommunityEntry?=nil)->Bool {
        guard !search.isEmpty else {return true}
        let values:[String?]=[name,collection,author,family,tags?.joined(separator:" "),source?.author,url.lastPathComponent]
        let text=values.compactMap{$0}.joined(separator:" ")
        return search.split(whereSeparator:\.isWhitespace).allSatisfy{text.localizedCaseInsensitiveContains(String($0))}
    }
}
extension Store {
    var localSources:[URL:CommunityEntry] {
        var sources=[URL:CommunityEntry]()
        let legacy=library.downloads.filter{$0.files==nil}
        // 旧记录没有路径。名称两端都唯一时才允许回填，避免给同名预设错误署名。
        if !legacy.isEmpty {
            let records=Dictionary(grouping:legacy,by: \.name)
            let presets=Dictionary(grouping:library.presets,by: \.name)
            for (name,rows) in records where rows.count==1 {
                if let matches=presets[name],matches.count==1 {sources[matches[0].url]=rows[0]}
            }
        }
        for row in library.downloads.reversed() {
            for url in row.files ?? [] {sources[url]=row}
        }
        return sources
    }
    // 编辑器与 LUT 页共用来源和顺序，搜索和收藏筛选各自独立。
    var localPresets:[Preset] {Array(library.presets.reversed())}
    var localLooks:[LookItem] {
        let sources=localSources
        let query=looks.query.trimmingCharacters(in:.whitespacesAndNewlines)
        return localPresets.compactMap {preset in
            guard looks.filter?.includes(preset) != false,!looks.favorites || preset.favorite else {return nil}
            let source=sources[preset.url]
            guard preset.matchesSearch(query,source:source) else {return nil}
            return LookItem(preset,source:source)
        }
    }
    var visiblePresets:[Preset] {localLooks.compactMap(\.preset)}
    func inspectSelectedPreset() {
        let items=localLooks
        guard let current=items.first(where:{$0.preset?.id==looks.selection}) else {return}
        looks.inspect(current,in:items)
    }
    func favoritePreset(_ preset:Preset) {
        if let i=library.presets.firstIndex(where:{$0.id==preset.id}) {
            library.presets[i].favorite.toggle()
            saveSoon()
        }
    }
    func previewSelection(_ url:URL) {
        guard let photo=library.photos.first(where:{$0.url==url}) else {return}
        setReference(photo)
    }
    func previewCurrent() {
        guard editing,let work=current else {return}
        setReference(work.photos[slot],target:work.id,index:slot)
    }
    func clearReference() {
        looks.reference=nil;looks.target=nil;looks.targetSlot=nil;looks.compare=false
    }
    func setReference(_ photo:Photo,target:UUID?=nil,index:Int?=nil,focus:Bool=true) {
        guard !photo.isBundledAsset else {return}
        looks.reference=photo
        looks.target=target
        looks.targetSlot=index
        looks.tab="本地预设"
        looks.compare=false
        looks.split=0.5
        if !visiblePresets.contains(where:{$0.id==looks.selection}) {looks.selection=visiblePresets.first?.id}
        visit(.area(.looks))
        if focus {inspectSelectedPreset()}
    }
    func chooseReference(focus:Bool=false) {
        let panel=NSOpenPanel()
        panel.allowedContentTypes=[.image,.rawImage]
        panel.prompt="预览"
        guard panel.runModal() == .OK,let url=panel.url else {return}
        loadReference(url,focus:focus)
    }
    func loadReference(_ url:URL,focus:Bool=false) {
        do {setReference(try Photo.read(url),focus:focus)}
        catch {self.error=error.localizedDescription}
    }
    // 作品中的曝光、饱和度、强度也要进入预览，否则应用后会变色。
    func previewGrade(_ preset:Preset)->Grade {
        var grade=Grade()
        if let id=looks.target,let slot=looks.targetSlot,
           let work=library.projects.first(where:{$0.id==id}),work.grades.indices.contains(slot),
           work.photos[slot].url==looks.reference?.url {grade=work.grades[slot]}
        grade.lut=preset.url
        grade.look=preset.name
        return grade
    }
    func applyPreview(_ preset:Preset) {
        guard let photo=looks.reference else {return}
        if let id=looks.target,let slot=looks.targetSlot {
            guard let work=projects.first(where:{$0.id==id}),work.photos.indices.contains(slot),work.photos[slot].url==photo.url
            else {error="这张相片已被替换，请从作品重新选择。";return}
            let result=previewGrade(preset)
            open(id)
            edit {p in p.grades[slot]=result}
            session.compare=false;session.inspectorVisible=true;activeLayer=nil
        } else {
            start([photo])
            use(preset)
        }
    }
    func changePreset(_ delta:Int) {
        let presets=visiblePresets
        guard !presets.isEmpty else {return}
        let index=presets.firstIndex(where:{$0.id==looks.selection}).map{min(max(0,$0+delta),presets.count-1)} ?? 0
        looks.selection=presets[index].id
    }
}

// 大型 LUT 逐个解码，复用底层色彩网格，滚出视野后跳过排队的项目。
private actor PresetPalette {
    static let shared=PresetPalette()
    func load(_ url:URL)throws->CGImage {
        try Task.checkCancellation()
        return try Renderer.palette(for:url)
    }
}

struct PresetChip:View {
    let url:URL
    var width:CGFloat=60
    @State private var colors:CGImage?
    var body:some View {
        ZStack {
            if let output=colors {
                Image(decorative:output,scale:1).resizable().interpolation(.none)
            } else {Color.secondary.opacity(0.09)}
        }.frame(width:width,height:25)
            .clipShape(RoundedRectangle(cornerRadius:6,style:.continuous))
            .overlay(RoundedRectangle(cornerRadius:6,style:.continuous).strokeBorder(Color.primary.opacity(0.085),lineWidth:0.7))
            .help("相同的六种参考色经过此 LUT 后的颜色")
            .task(id:url,priority:.utility) {
                let strip=try? await PresetPalette.shared.load(url)
                if !Task.isCancelled {colors=strip}
            }
    }
}

struct PresetSwatch:View {
    let preset:Preset
    @State private var strip:CGImage?
    @State private var failed=false
    var body:some View {
        ZStack {
            Color.primary.opacity(0.025)
            if let strip=strip {
                Canvas {context,size in
                    context.withCGContext {cg in
                        cg.interpolationQuality = .none
                        cg.draw(strip,in:CGRect(origin:.zero,size:size))
                    }
                }
            } else if failed {Text("文件不可用").foregroundStyle(.secondary)}
        }.task(id:preset.url,priority:.utility) {
            let value=try? await PresetPalette.shared.load(preset.url)
            if !Task.isCancelled {strip=value;failed=value==nil}
        }
    }
}
