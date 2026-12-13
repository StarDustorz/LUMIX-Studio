import SwiftUI

enum Destination: Equatable {
    case area(SectionID), starred, project(UUID)
    var section:SectionID {
        switch self {
        case .area(let area): return area
        case .starred: return .gallery
        case .project: return .gallery
        }
    }
}

struct Navigation {
    private(set) var destination = Destination.area(.home)
    private var back:[Destination] = []
    private var forward:[Destination] = []
    var canGoBack:Bool { !back.isEmpty }
    // 标题栏返回到进入编辑前的位置，前进/后退快捷键仍逐项遍历。
    private var origin:Destination? {
        back.last { if case .project = $0 {return false};return true }
    }
    mutating func exitEditor() {
        guard let target=origin else {step(forward:false);return}
        while canGoBack && destination != target {step(forward:false)}
    }
    var backLabel:String {
        switch origin ?? back.last {
        case .area(let area):return area.rawValue
        case .starred:return "已加星"
        case .project:return "上一作品"
        case nil:return "返回"
        }
    }
    var canGoForward:Bool { !forward.isEmpty }
    mutating func show(_ next:Destination) {
        guard next != destination else { return }
        back.append(destination)
        if back.count > 100 { back.removeFirst() }
        forward.removeAll()
        destination=next
    }
    mutating func step(forward advancing:Bool) {
        if advancing, let next=forward.popLast() { back.append(destination);destination=next }
        if !advancing, let previous=back.popLast() { forward.append(destination);destination=previous }
    }
}

struct EditingSession {
    var activeLayer:Int?
    var layersVisible=false
    var focusMode=false
    var zoom=1.0
    var pan=CGSize.zero
    var compare=false
    var split=0.5
    var held=false
    var inspectorVisible=true
    var past:[Project]=[]
    var future:[Project]=[]
}

// 手动导入没有社区条目，同一下载包也可能包含多份本地文件。
struct LookItem:Identifiable {
    var entry:CommunityEntry?
    var preset:Preset?
    let id:String
    let name:String
    init(_ entry:CommunityEntry) {
        self.entry=entry;id=entry.key;name=entry.name
    }
    init(_ preset:Preset,source:CommunityEntry?) {
        self.preset=preset;entry=source;id=preset.url.absoluteString;name=preset.name
    }
}

struct LookFilter:Hashable {
    enum Kind:Int {case collection,family,tag}
    let kind:Kind
    let value:String
    var label:String {
        switch kind {
        case .collection:return value
        case .family:return value+" 系列"
        case .tag:return "#"+value
        }
    }
    func includes(_ p:Preset)->Bool {
        switch kind {
        case .collection:return p.collection==value
        case .family:return p.family==value
        case .tag:return p.tags?.contains(value)==true
        }
    }
    static func choices(_ list:[Preset])->[LookFilter] {
        var set=Set<LookFilter>()
        for p in list {
            if let c=p.collection,!c.isEmpty {set.insert(Self(kind:.collection,value:c))}
            if let f=p.family,!f.isEmpty {set.insert(Self(kind:.family,value:f))}
            for tag in p.tags ?? [] where !tag.isEmpty {set.insert(Self(kind:.tag,value:tag))}
        }
        return set.sorted {a,b in
            if a.kind != b.kind {return a.kind.rawValue<b.kind.rawValue}
            return a.value.localizedStandardCompare(b.value) == .orderedAscending
        }
    }
}
struct LookState {
    var filter:LookFilter?
    // 本地与发现是两个浏览范围。收藏只过滤当前范围，退出后回到原来源与页码。
    var tab="本地预设" {
        didSet {
            guard oldValue != tab else {return}
            closeDetail()
            if !local && tab != "收藏" {lastSource=tab}
        }
    }
    private(set) var lastSource="LUMIX Lab"
    var local:Bool {tab=="本地预设"}
    var showingFavorites:Bool {local ? favorites:tab=="收藏"}
    mutating func chooseScope(local:Bool) {
        guard local != self.local else {return}
        tab=local ? "本地预设":lastSource
    }
    mutating func filterFavorites() {
        if local {favorites.toggle()}
        else {tab=showingFavorites ? lastSource:"收藏"}
    }
    var browsing:[LookItem]=[]
    var position=0
    var comparing=false
    var inspected:LookItem? {browsing.indices.contains(position) ? browsing[position]:nil}
    var detail:CommunityEntry? {inspected?.entry}
    mutating func inspect(_ item:LookItem,in list:[LookItem]) {
        guard let i=list.firstIndex(where:{$0.id==item.id}) else {return}
        browsing=list;position=i;comparing=false;compare=false
        if let preset=item.preset {selection=preset.id}
    }
    mutating func step(_ delta:Int) {
        guard browsing.indices.contains(position+delta) else {return}
        position+=delta;comparing=false
        if let preset=inspected?.preset {selection=preset.id}
    }
    mutating func closeDetail(){browsing=[];position=0;comparing=false;compare=false}
    var query="", communityQuery=""
    var topic=0, offset=0
    var favorites=false, compare=false
    var reference:Photo?
    var target:UUID?
    var targetSlot:Int?
    var split=0.5
    var selection:URL?
}

struct GalleryState {
    var query=""
    var width=195.0
    var uncropped=false
    var newest=true
    var cameraModel:String?
    var filterRaw=false
    var onlyNew=false
    var editedOnly=false
    var selected:[URL]=[]
    var anchor:URL?
    var cursor:URL?
    private var reviewStart:URL?
    var preview=false {
        didSet {
            if preview && !oldValue {reviewStart=cursor}
            if !preview && oldValue {
                if selected.count>1 {cursor=reviewStart.flatMap { selected.contains($0) ? $0:nil } ?? selected.last}
                reviewStart=nil
            }
        }
    }
    var columns=1

    mutating func clear() {
        selected=[];anchor=nil;cursor=nil;preview=false
    }
    mutating func select(_ url:URL, in order:[URL], modifiers:NSEvent.ModifierFlags = []) {
        guard let index=order.firstIndex(of:url) else {return}
        let additive=modifiers.contains(.command)
        if modifiers.contains(.shift),let start=anchor.flatMap(order.firstIndex(of:)) {
            let range=order[min(index,start)...max(index,start)]
            if additive {
                let old=Set(selected)
                selected.append(contentsOf:range.filter{!old.contains($0)})
            } else { selected=Array(range) }
        } else {
            anchor=url
            if additive {
                if selected.contains(url) { selected.removeAll{$0==url} }
                else { selected.append(url) }
            } else { selected=[url] }
        }
        cursor=selected.contains(url) ? url : selected.last
        if selected.isEmpty {preview=false}
    }
    mutating func prune(_ urls:[URL]) {
        guard !selected.isEmpty || anchor != nil || cursor != nil || preview else {return}
        let available=Set(urls)
        selected.removeAll{!available.contains($0)}
        if let url=anchor,!available.contains(url) {anchor=selected.first}
        if let url=cursor,!available.contains(url) {cursor=selected.last}
        if selected.isEmpty {preview=false}
    }
    mutating func selectAll(_ urls:[URL]) {
        selected=urls;anchor=urls.first;cursor=urls.last
    }
    mutating func move(_ delta:Int,in urls:[URL],extend:Bool) {
        guard !urls.isEmpty else { return }
        let index=cursor.flatMap(urls.firstIndex(of:)).map{max(0,min(urls.count-1,$0+delta))} ?? 0
        if preview && selected.count>1 && !extend {cursor=urls[index]}
        else {select(urls[index],in:urls,modifiers:extend ? .shift:[])}
    }
}

extension Store {
    var destination:Destination { navigation.destination }
    var section:SectionID { destination.section }
    var editing:Bool { if batch != nil {return true};if case .project = destination {return true}; return false }
    var starOnly:Bool { destination == .starred }
    var gallery:GalleryState {
        get {browsingCard ? cardState:starOnly ? starred : allPhotos}
        set {if browsingCard {cardState=newValue} else if starOnly {starred=newValue} else {allPhotos=newValue}}
    }
    var photoLibrary:PhotoLibrary {
        if let index=photoIndex {return index}
        let index=PhotoLibrary(library)
        photoIndex=index
        return index
    }
    var galleryResults:GalleryResults {
        let key=GalleryResults.Key(state:gallery,stars:starOnly)
        if browsingCard {
            if let result=cardResults,result.key==key {return result}
            let list=cardContent.visible(cardState,stars:false)
            let result=GalleryResults(key:key,list:cardState.onlyNew ? list.filter{!cardImported.contains($0.url)}:list)
            cardResults=result
            return result
        }
        if let previous=lastResults,previous.key==key {return previous}
        let result=GalleryResults(key:key,list:photoLibrary.visible(gallery,stars:starOnly))
        lastResults=result
        return result
    }
    var photos:[Photo] {galleryResults.list}
    func showEdits() {
        chooseCard(nil)
        allPhotos.editedOnly=true
        visit(.area(.gallery))
    }
    var selectedPhotos:[Photo] {
        guard !gallery.selected.isEmpty else {return []}
        let result=galleryResults
        return gallery.selected.compactMap {url in result.index[url].map{result.list[$0]}}
    }
    func visit(_ next:Destination) {
        batch=nil
        if next==destination {
            if section == .camera {cameraSource=nil}
            if section == .looks {looks.closeDetail()}
            if section == .home {homePreview=nil;modelSession.catalog=nil}
            if section == .gallery {gallery.preview=false}
            return
        }
        if case let .project(id)=next,!library.projects.contains(where:{$0.id==id}) {return}
        navigation.show(next)
        arrive()
    }
    func leaveEditor() {
        guard editing,navigation.canGoBack else {return}
        navigation.exitEditor()
        arrive()
    }
    func navigate(forward:Bool) {
        if batch != nil {batch=nil;return}
        if section == .camera && cameraSource != nil && !forward {cameraSource=nil;return}
        if section == .looks && looks.inspected != nil && !forward {looks.closeDetail();return}
        if section == .home && !forward && modelSession.hasParent && homePreview==nil {modelSession.goBack();return}
        let previous=destination
        navigation.step(forward:forward)
        if previous != destination {arrive()}
    }
    func open(_ id:UUID) {visit(.project(id))}
    func selectPhoto(_ photo:Photo, modifiers:NSEvent.ModifierFlags = []) {
        gallery.select(photo.url,in:galleryResults.urls,modifiers:modifiers)
    }
    func toggleStar(_ photo:Photo) {
        if !library.photos.contains(where:{$0.url==photo.url}) {library.photos.append(photo)}
        guard let i=library.photos.firstIndex(where:{$0.url==photo.url}) else {return}
        library.photos[i].favorite.toggle()
        if !library.photos[i].favorite {starred.prune(library.photos.filter(\.favorite).map(\.url))}
        saveSoon()
    }
}

struct AlignmentGuides {
    var x:Double?
    var y:Double?
    mutating func position(_ item:Element,on page:Sheet,translation:CGSize,scale:Double,bypass:Bool)->CGPoint {
        let angle=(item.turn ?? 0)*Double.pi/180
        let width=abs(cos(angle))*item.w+abs(sin(angle))*item.h
        let height=abs(sin(angle))*item.w+abs(cos(angle))*item.h
        func snap(_ center:Double,_ size:Double,_ length:Double)->(Double,Double?) {
            if !bypass {
                for (target,offset) in [(length/2,0.0),(0.0,-size/2),(length,size/2)] {
                    if abs(center+offset-target)*scale<=4 {return (target-offset,target)}
                }
            }
            return (center,nil)
        }
        let (midX,v)=snap(item.frame.midX+translation.width/scale,width,page.w)
        let (midY,h)=snap(item.frame.midY+translation.height/scale,height,page.h)
        x=v;y=h
        return CGPoint(x:midX-item.w/2,y:midY-item.h/2)
    }
}
