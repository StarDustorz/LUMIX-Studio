import SwiftUI

// 离屏窗口只展示测试图。可选真实目录只核对索引和封面引用，绝不接入 USB。
@main struct TimelineCheck {
    @MainActor static func main() throws {
        setbuf(stdout,nil)
        _=NSApplication.shared;NSApp.setActivationPolicy(.accessory)
        let store=Store(),env=ProcessInfo.processInfo.environment
        guard NSHomeDirectory().contains("/timeline."),store.library==Library(),store.files.root.path.hasPrefix(NSHomeDirectory()) else {throw failure("需要独立测试目录")}
        let dir=store.files.root
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        if let path=env["READ_LIBRARY"],let folder=env["READ_TEXTURES"] {
            let catalog=try JSONDecoder().decode(Library.self,from:Data(contentsOf:URL(fileURLWithPath:path)))
            let read=Store()
            read.library=catalog
            let t=read.galleryResults.timeline
            print("只读索引",read.galleryResults.list.count,"年月",t.years.filter{$0.id>0}.count,t.months.filter{$0.id>0}.count,"日期未知",t.months.first{$0.id==0}?.range.count ?? 0)
            var total=0,pairs=0
            for case let url as URL in FileManager.default.enumerator(at:URL(fileURLWithPath:folder),includingPropertiesForKeys:nil)! where url.pathExtension=="lumixtexture" {
                let tex=try CameraTexture.load(url)
                let item=CameraLook(entry:tex.entry,file:url,digest:tex.digest,grid:tex.size,style:tex.style,status:.new,local:nil,effectID:tex.cube.effectID)
                total+=1
                if let p=catalog.localSource(item) {
                    let a=read.artwork(local:p,source:read.localSources[p.url],fallback:nil)
                    let b=read.cameraArtwork(item,fallback:nil)
                    precondition(a.photo==b.photo && a.sample==b.sample && a.source?.image==b.source?.image && a.grade==b.grade)
                    pairs+=1
                }
            }
            print("只读缓存",total,"已关联且预览一致",pairs)
        }
        var photos=[Photo]()
        for i in 0..<120 {
            let k=i<35 ? 0:i<60 ? 1:i<94 ? 2:3
            let url=dir.appendingPathComponent(String(format:"Frame%03d.png",i))
            let img=NSImage(size:NSSize(width:360,height:240))
            img.lockFocus()
            let hue=CGFloat([0.58,0.35,0.04,0.78][k])+CGFloat(i%7)/110
            NSGradient(starting:NSColor(calibratedHue:hue,saturation:0.42,brightness:0.86,alpha:1),
                       ending:NSColor(calibratedHue:hue+0.05,saturation:0.7,brightness:0.41,alpha:1))!.draw(in:NSRect(x:0,y:0,width:360,height:240),angle:65)
            img.unlockFocus()
            try NSBitmapImageRep(data:img.tiffRepresentation!)!.representation(using:.png,properties:[:])!.write(to:url)
            var p=try Photo.read(url)
            p.date=["2025.04.17","2025-03-01","2024:10:10",""][k]
            p.model=i%2==0 ? "DC-S9":"DC-S5"
            if i%4==0 {p.raw=url.deletingPathExtension().appendingPathExtension("RW2")}
            photos.append(p)
        }
        var catalog=Library()
        catalog.photos=photos
        catalog.projects=[Project(photos:[photos[8]])]
        let sorted=PhotoLibrary(catalog)
        precondition(sorted.homeTiles==Array(sorted.home.prefix(3)))
        let repeated=GalleryResults(key:GalleryResults.Key(state:GalleryState(),stars:false),list:[photos[0],photos[0]])
        precondition(repeated.index[photos[0].url]==0)
        store.library.photos=photos
        let p=Preset(name:"Glass",url:dir.appendingPathComponent("Glass.cube"),sample:photos[0].url)
        try Data("LUT_3D_SIZE 2\n0 0 0\n1 0 0\n0 1 0\n1 1 0\n0 0 1\n1 0 1\n0 1 1\n1 1 1\n".utf8).write(to:p.url)
        store.library.presets=[p]
        let cam=CameraLook(entry:Entry(position:2,name:"Glass",kind:3,style:0),file:p.url,digest:"x",grid:2,style:"STD",status:.new,local:nil)
        let wrong=CameraLook(entry:cam.entry,file:p.url,digest:"z",grid:2,style:"NAT",status:.different,local:p)
        store.library.linkCover(cam,local:p.url)
        store.setLUTPhoto(photos[1],for:.camera(cam))
        precondition(LUTPhotoTarget.local(p).current(store.library)==photos[1])
        store.setLUTPhoto(photos[2],for:.local(p))
        precondition(store.cameraArtwork(cam,fallback:nil).photo==photos[2])
        precondition(store.cameraArtwork(wrong,fallback:nil).photo==nil)
        store.setLUTPhoto(nil,for:.camera(cam))
        let art=store.cameraArtwork(cam,fallback:nil)
        precondition(art.photo==nil && art.sample==photos[0].url)
        print("两端独立换图、同名异色隔离、恢复成品图通过")
        var missing=photos[0]
        missing.url=dir.appendingPathComponent("Lost.jpg")
        store.looks.reference=missing
        let recovered=store.cameraArtwork(wrong,fallback:photos[2])
        precondition(recovered.photo==nil && recovered.fallback==photos[2])
        store.looks.reference=photos[3]
        precondition(store.cameraArtwork(cam,fallback:photos[3]).photo==photos[3])
        store.looks.reference=nil
        print("失联参考回退与有效参考优先通过")
        store.visit(.area(.gallery))
        let t=store.galleryResults.timeline
        precondition(t.months.map(\.id)==[202504,202503,202410,0])
        precondition(t.vertical(from:34,columns:4,down:true)==37 && t.vertical(from:38,columns:4,down:false)==34)
        let window=NSWindow(contentRect:NSRect(x:-5000,y:-5000,width:1100,height:750),styleMask:[.borderless],backing:.buffered,defer:false)
        let host=NSHostingView(rootView:LibraryView().environmentObject(store).frame(width:1100,height:750).background(Color.white).preferredColorScheme(.light))
        window.contentView=host;window.orderFrontRegardless()
        func wait(_ s:Double){RunLoop.current.run(until:Date().addingTimeInterval(s))}
        func tap(_ x:CGFloat,_ y:CGFloat) {
            for kind:NSEvent.EventType in [.leftMouseDown,.leftMouseUp] {
                let e=NSEvent.mouseEvent(with:kind,location:NSPoint(x:x,y:750-y),modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
                window.sendEvent(e);wait(0.045)
            }
            wait(0.4)
        }
        func capture(_ view:NSView,_ name:String)throws {
            guard let root=env["QA"] else {return}
            view.layoutSubtreeIfNeeded()
            let rep=view.bitmapImageRepForCachingDisplay(in:view.bounds)!
            view.cacheDisplay(in:view.bounds,to:rep)
            try rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:root).appendingPathComponent(name+".png"))
        }
        func scrolls(_ v:NSView)->[NSScrollView] {([v as? NSScrollView].compactMap{$0})+v.subviews.flatMap{scrolls($0)}}
        func offset()->CGFloat {scrolls(host).filter{$0.bounds.width>500}.first?.contentView.bounds.origin.y ?? -1}
        wait(0.75)
        for s in scrolls(host){print("网格",s.frame,s.convert(s.bounds,to:nil))}
        try capture(host,"grid")
        tap(1058,116)
        let march=offset()
        try capture(host,"march")
        tap(1058,146)
        let october=offset()
        try capture(host,"oct")
        tap(1058,125)
        let unknown=offset()
        try capture(host,"unknown")
        tap(1058,66)
        print("三月、跨年、未知、返回首月",march,october,unknown,offset())
        precondition(march>1000 && october>march && unknown>october && offset()<30)
        tap(76,53)
        precondition(store.gallery.selected==Array(store.galleryResults.urls.prefix(35)))
        print("点击月份标题，选中当月 35 张")
        tap(120,140)
        precondition(store.gallery.selected==[photos[0].url])
        tap(1058,146)
        precondition(offset()>march && store.gallery.selected==[photos[0].url])
        if let grid=scrolls(host).first(where:{$0.bounds.width>500}) {
            grid.contentView.scroll(to:CGPoint(x:0,y:march+600))
            grid.reflectScrolledClipView(grid.contentView)
            wait(0.35)
            try capture(host,"scroll")
        }
        store.gallery.clear()
        store.gallery.cameraModel="DC-S9";store.gallery.filterRaw=true
        wait(0.3)
        precondition(store.galleryResults.list.count==30)
        store.gallery.query="Frame00"
        wait(0.25)
        precondition(store.galleryResults.list.count==3)
        store.gallery.query="";store.gallery.newest=false
        wait(0.3)
        precondition(store.galleryResults.timeline.months.isEmpty)
        store.gallery.newest=true
        let small=NSHostingView(rootView:LibraryView().environmentObject(store).frame(width:800,height:600).background(Color(white:0.13)).preferredColorScheme(.dark))
        window.setContentSize(NSSize(width:800,height:600));window.contentView=small
        small.appearance=NSAppearance(named:.darkAqua)
        wait(0.65);try capture(small,"dark")
        print("跨月键盘、机型、RAW、搜索、文件名与深色窄窗通过")
        store.setLUTPhoto(photos[38],for:.local(p))
        let pair=HStack(spacing:0) {
            LUTGridImage(art:store.artwork(local:store.library.presets[0],source:nil,fallback:photos[0]))
            LUTGridImage(art:store.cameraArtwork(cam,fallback:photos[0]))
        }.frame(width:720,height:240)
        let rendered=NSHostingView(rootView:pair)
        window.setContentSize(NSSize(width:720,height:240));window.contentView=rendered
        wait(0.55)
        let rep=rendered.bitmapImageRepForCachingDisplay(in:rendered.bounds)!
        rendered.cacheDisplay(in:rendered.bounds,to:rep)
        let a=rep.colorAt(x:rep.pixelsWide/4,y:rep.pixelsHigh/2)!.usingColorSpace(.sRGB)!
        let b=rep.colorAt(x:rep.pixelsWide*3/4,y:rep.pixelsHigh/2)!.usingColorSpace(.sRGB)!
        precondition(a.greenComponent>a.redComponent+0.1 && a==b)
        print("两端自选原片套色并渲染，中心像素相同")
    }
}
