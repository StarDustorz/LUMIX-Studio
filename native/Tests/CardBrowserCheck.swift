import SwiftUI

// 在临时 HOME 下生成两组相片及机内快照。工作区不发起 USB 读取或写入。
@main struct CardBrowserCheck {
    @MainActor static func main() throws {
        setbuf(stdout,nil)
        _=NSApplication.shared;NSApp.setActivationPolicy(.accessory)
        let store=Store(),fm=FileManager.default,dir=store.files.root
        guard NSHomeDirectory().contains("/card-browser."),dir.path.hasPrefix(NSHomeDirectory()),store.library==Library() else {throw failure("需要隔离目录")}
        let root=dir.appendingPathComponent("TEST",isDirectory:true)
        let dcim=root.appendingPathComponent("DCIM/100_PANA",isDirectory:true)
        let album=dir.appendingPathComponent("Album",isDirectory:true)
        try fm.createDirectory(at:dcim,withIntermediateDirectories:true)
        try fm.createDirectory(at:album,withIntermediateDirectories:true)
        func file(_ n:Int)->URL {dcim.appendingPathComponent(String(format:"P100%04d.JPG",n))}
        func raw(_ n:Int)->URL {file(n).deletingPathExtension().appendingPathExtension("RW2")}
        for i in 1...55 {
            let img=NSImage(size:CGSize(width:500,height:333))
            img.lockFocus()
            let hue=CGFloat((i*31)%100)/100
            NSGradient(starting:NSColor(calibratedHue:hue,saturation:0.3,brightness:0.89,alpha:1),ending:NSColor(calibratedHue:hue+0.075,saturation:0.81,brightness:0.38,alpha:1))!.draw(in:NSRect(x:0,y:0,width:500,height:333),angle:55)
            img.unlockFocus()
            let bytes=NSBitmapImageRep(data:img.tiffRepresentation!)!.representation(using:.jpeg,properties:[:])!
            try bytes.write(to:file(i))
            if i%2==0 {try Data("RAW-\(i)".utf8).write(to:raw(i))}
        }
        try fm.createSymbolicLink(at:dcim.appendingPathComponent("Alias.JPG"),withDestinationURL:file(1))
        let moved=album.appendingPathComponent("new-name.jpg")
        try fm.copyItem(at:file(1),to:moved)
        try fm.copyItem(at:file(2),to:album.appendingPathComponent("two.jpg"))
        var different=try Data(contentsOf:file(3))
        different[different.count-4] ^= 1
        try different.write(to:album.appendingPathComponent(file(3).lastPathComponent))
        let existing=Photo.scan([album]).0
        precondition(existing.count==3)
        store.library.photos=existing
        let target=try CardTarget(root,fixture:"exfat")
        let lab=CameraConnection.identify(vendor:0x04da,product:0x2387,name:"DC-S9")
        let tether=CameraConnection.identify(vendor:0x04da,product:0x2382,name:"DC-S9")
        precondition(lab?.mode == .lab && lab?.permitsCatalog("2.1")==true && lab?.permitsCatalog("1.2")==false)
        precondition(tether?.mode == .tether && tether?.permitsCatalog("2.1")==true && tether?.permitsCatalog("2.0")==false)
        precondition(CameraConnection.identify(vendor:0x04da,product:0x2372,name:"DC-S9")==nil)
        precondition(CameraConnection.identify(vendor:0x1234,product:0x2387,name:"DC-S9")==nil)
        precondition(CameraConnection.identify(vendor:0x04da,product:0x2387,name:"DC-S5")?.permitsCatalog("2.1")==false)
        precondition(CameraConnection.identify(vendor:0x04da,product:0x9999,name:"DC-S9")?.mode == .unknown)
        let disk=try CardTarget(album,fixture:"apfs")
        precondition(MountedMedia.inspect(disk,removable:false,sd:false,readOnly:false)==nil)
        let blank=dir.appendingPathComponent("SD",isDirectory:true)
        try fm.createDirectory(at:blank,withIntermediateDirectories:true)
        let other=try CardTarget(blank,fixture:"exfat")
        precondition(MountedMedia.inspect(other,removable:false,sd:false,readOnly:false)==nil)
        precondition(MountedMedia.inspect(other,removable:true,sd:false,readOnly:false)?.photos==false)
        let secondDCIM=blank.appendingPathComponent("DCIM",isDirectory:true)
        try fm.createSymbolicLink(at:secondDCIM,withDestinationURL:dcim)
        precondition(MountedMedia.inspect(other,removable:false,sd:true,readOnly:true)?.photos==false)
        try fm.removeItem(at:secondDCIM)
        try fm.createDirectory(at:secondDCIM,withIntermediateDirectories:true)
        let locked=MountedMedia.inspect(other,removable:true,sd:false,readOnly:true)!
        let primary=MountedMedia.inspect(target,removable:false,sd:false,readOnly:false)!
        precondition(locked.photos && !locked.writable && primary.photos && primary.writable)
        precondition(!locked.canExport && primary.canExport)
        precondition(MountedMedia.active(in:[primary],selected:nil,hasDirect:true)==nil)
        precondition(MountedMedia.active(in:[primary],selected:primary.id,hasDirect:true)==primary)
        precondition(MountedMedia.active(in:[],selected:primary.id,hasDirect:true)==nil)
        precondition(MountedMedia.active(in:[primary],selected:nil,hasDirect:false)==primary)
        store.updateMedia([primary,primary])
        precondition(store.media.count==1 && store.photoCard==target)
        store.updateMedia([locked,primary])
        precondition(store.photoCard==target)
        store.updateMedia([locked])
        precondition(store.photoCard==other)
        store.chooseCard(nil)
        store.updateMedia([locked,primary])
        precondition(store.photoCard==nil)
        store.updateMedia([])
        print("USB 模式、机型、固件、空卡、只读、非相机卷、链接、重复通知、双卡切换和本地选择保持通过")
        var first=0
        let listing=try CardPhotos.scan(target){first=$0.photos.count}
        let saved=try listing.imported(against:existing,evidence:PhotoEvidence())
        precondition(first==48 && listing.photos.count==55 && saved==[file(1)])
        print("55 组，首批 48 组，改名同内容命中，同名同大小异片、缺 RAW、链接均未误标")
        store.visit(.area(.gallery))
        store.showSidebar=true
        store.allPhotos.query="new-name"
        let window=NSWindow(contentRect:NSRect(x:-5000,y:-5000,width:1280,height:780),styleMask:[.borderless],backing:.buffered,defer:false)
        let host=NSHostingView(rootView:Workspace(detectMedia:{[MountedMedia(target:target,photos:true,writable:true)]},showDirect:false).environmentObject(store).frame(width:1280,height:780))
        window.contentView=host;window.orderFrontRegardless()
        func wait(_ s:Double){RunLoop.current.run(until:Date().addingTimeInterval(s))}
        func tap(_ x:CGFloat,_ y:CGFloat) {
            for kind:NSEvent.EventType in [.leftMouseDown,.leftMouseUp] {
                let e=NSEvent.mouseEvent(with:kind,location:NSPoint(x:x,y:780-y),modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
                window.sendEvent(e);wait(0.045)
            }
            wait(0.3)
        }
        func capture(_ name:String)throws {
            guard let root=ProcessInfo.processInfo.environment["QA"] else {return}
            host.layoutSubtreeIfNeeded()
            let rep=host.bitmapImageRepForCachingDisplay(in:host.bounds)!
            host.cacheDisplay(in:host.bounds,to:rep)
            try rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:root).appendingPathComponent(name+".png"))
        }
        wait(1.1)
        try capture("card")
        print("来源",store.browsingCard,store.photos.count,store.cardImported.count,store.cardError ?? "")
        precondition(store.browsingCard && store.photos.count==55 && store.cardImported==saved && store.library.photos==existing)
        tap(354,32)
        precondition(!store.browsingCard && store.photos.count==1)
        tap(412,32)
        precondition(store.browsingCard && store.photos.count==55 && !store.cardReading)
        tap(500,74)
        print("实际点击来源和筛选",store.cardState.onlyNew)
        precondition(store.cardState.onlyNew)
        wait(0.3)
        precondition(store.photos.count==54)
        store.cardState.onlyNew=false
        wait(0.3)
        tap(611,186)
        precondition(store.cardState.selected==[file(2)])
        tap(982,290)
        print("实点追加选择",store.cardState.selected.count)
        precondition(store.cardState.selected.count==2)
        try capture("selection")
        store.selectPhoto(store.photos[1])
        _=store.handleKey(49,flags:[])
        wait(0.55);try capture("viewer")
        precondition(store.cardState.preview && store.library.photos==existing)
        _=store.handleKey(53,flags:[])
        let chosen=listing.photos.filter{[file(1),file(2),file(3),file(4)].contains($0.url)}
        store.cardState.selectAll(chosen.map(\.url))
        let inputs=store.selectedPhotos.filter{!store.cardImported.contains($0.url)}.flatMap(PhotoEvidence.sources)
        var requests=0
        store.choosePhotoDestination={requests+=1;return requests==1 ? nil:album}
        wait(0.25);tap(1230,32)
        precondition(requests==1 && store.library.photos==existing && store.progress==nil)
        tap(1230,32)
        precondition(requests==2)
        print("实际点击导入、取消保留选择、再次选择保存位置通过")
        let end=Date().addingTimeInterval(10)
        while store.progress != nil && Date()<end {wait(0.1)}
        print("选择导入",store.info ?? "",store.error ?? "",store.cardImported.count,store.library.photos.count)
        precondition(store.library.photos.count==5 && store.cardImported.count==4 && store.library.photos.compactMap(\.raw).count==2)
        precondition(!store.library.photos.contains{$0.url.path.hasPrefix(root.path)})
        let still=try listing.imported(against:store.library.photos,evidence:PhotoEvidence())
        precondition(still==store.cardImported)
        var retry=try PhotoIngest(existing:store.library.photos,destination:album,card:root)
        let repeated=retry.run(inputs)
        precondition(repeated.skipped==3 && repeated.added.isEmpty && repeated.updates.isEmpty)
        print("选择复制、RAW 补齐、同名避让、二次导入跳过通过")
        store.info=nil;wait(0.35);try capture("imported")
        store.chooseCard(nil);wait(0.25)
        precondition(store.photos.count==1 && store.gallery.query=="new-name")
        store.browseCard(target);wait(0.65)
        precondition(store.cardImported.count==4)
        let unselected=file(55)
        try Data("changed".utf8).write(to:unselected)
        do {try listing.validate([unselected]);preconditionFailure("未识别换片")} catch {}
        try fm.moveItem(at:root,to:dir.appendingPathComponent("Removed"))
        try fm.createDirectory(at:dcim,withIntermediateDirectories:true)
        do {try listing.validate(inputs);preconditionFailure("卡片变更未拦截")} catch {}
        store.updateMedia([])
        precondition(!store.browsingCard && store.photos.count==1)
        print("本地筛选保留、换卡拒绝、拔卡回本地通过")
        let entries=[Entry(position:2,name:"Summer",kind:3,style:0),Entry(position:3,name:"Evening",kind:3,style:0)]
        let backup=try S9Backup(entries,parent:dir)
        let hashes=try entries.map { e in try backup.save(Data("TITLE \"\(e.name)\"\nLUT_3D_SIZE 2\n0 0 0\n1 0 0\n0 1 0\n1 1 0\n0 0 1\n1 0 1\n0 1 1\n1 1 1\n".utf8),entry:e)}
        try backup.finalize(hashes,current:entries)
        store.visit(.area(.camera))
        store.cameraSource=CameraSource(url:backup.directory,initial:2,reference:existing[0],order:[2,3])
        wait(0.8);try capture("detail")
        precondition(window.attachedSheet==nil && window.childWindows?.isEmpty != false)
        tap(590,731)
        try capture("compare")
        tap(1244,32)
        print("页内后一个",store.cameraSource?.initial ?? -1)
        precondition(store.cameraSource?.initial==3)
        wait(0.25)
        precondition(store.cameraSource?.initial==3)
        _=store.handleKey(123,flags:[])
        precondition(store.cameraSource?.initial==2)
        tap(290,31)
        precondition(store.cameraSource==nil)
        store.cameraSource=CameraSource(url:backup.directory,initial:3,order:[2,3])
        _=store.handleKey(53,flags:[])
        precondition(store.cameraSource==nil)
        print("工作区内相机 LUT 详情、无附属窗口、方向键与 Esc 通过")
        let next=try CardTarget(root,fixture:"exfat")
        precondition(next.id != target.id)
        let fresh=MountedMedia.inspect(next,removable:true,sd:false,readOnly:false)!
        store.library.presets=try CameraComparison.additions(CameraComparison.inspect(backup.directory,against:[]),existing:[],files:store.files)
        precondition(!store.library.presets.isEmpty)
        store.updateMedia([locked,fresh]);wait(0.4);try capture("two")
        tap(347,100);try capture("switched")
        tap(282,100);try capture("locked")
        store.updateMedia([fresh]);wait(0.4);try capture("one")
        store.updateMedia([])
        store.looks.query="test";store.looks.favorites=true
        store.beginCameraSelection(Array(entries.prefix(1)))
        precondition(!store.looks.favorites && store.looks.query.isEmpty)
        wait(0.5);try capture("send")
        precondition(store.section == .looks && store.cameraSelection != nil)
        tap(340,32)
        precondition(store.section == .camera && store.looks.query=="test" && store.looks.favorites)
        store.looks.query="";store.looks.favorites=false
        store.visit(.area(.looks));wait(0.55);try capture("local")
        precondition(store.cameraSelection==nil)
        print("同路径新卡、双卡到单卡、传输选择与普通 LUT 网格分离通过")
    }
}
