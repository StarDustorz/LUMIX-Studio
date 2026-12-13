// 只向自己的离屏窗口投递事件。测试相机排序只用共享网格和记录回调，不连接设备。
import SwiftUI

@main struct LUTInteraction {
    @MainActor static func main() throws {
        setbuf(stdout,nil)
        _=NSApplication.shared;NSApp.setActivationPolicy(.accessory)
        let window=NSWindow(contentRect:NSRect(x:-5000,y:-5000,width:1000,height:660),styleMask:[.borderless],backing:.buffered,defer:false)
        let layout=CommunityGrid(1000)
        var moves=[[Int]](),clicks=[Int]()
        let grid=ScrollView {
            LUTReorder(ids:Array(0..<20),layout:layout,enabled:true,move:{moves.append([$0,$1])}) {id in
                LUTGridTile(title:"Item \(id)",metadata:"Test",layout:layout,selected:false,open:{clicks.append(id)},
                            cover:Color.blue,tools:EmptyView()).contextMenu{Button("Test"){}}
            }.frame(width:1000)
        }.frame(width:1000,height:660)
        window.contentView=NSHostingView(rootView:grid)
        window.orderFrontRegardless()
        func wait(_ seconds:Double){RunLoop.current.run(until:Date().addingTimeInterval(seconds))}
        wait(0.4)
        func event(_ kind:NSEvent.EventType,_ x:CGFloat,_ y:CGFloat) {
            let e=NSEvent.mouseEvent(with:kind,location:NSPoint(x:x,y:660-y),modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
            window.sendEvent(e)
            wait(0.035)
        }
        func drag(_ a:CGPoint,_ b:CGPoint) {
            event(.leftMouseDown,a.x,a.y)
            for i in 1...12 {
                let f=CGFloat(i)/12
                event(.leftMouseDragged,a.x+(b.x-a.x)*f,a.y+(b.y-a.y)*f)
            }
            event(.leftMouseUp,b.x,b.y)
            wait(0.12)
        }
        let a=CGPoint(x:130,y:80),b=CGPoint(x:627,y:300)
        drag(a,b)
        print("从首项拖至第二行第三项",moves,clicks)
        drag(b,a)
        drag(a,CGPoint(x:1040,y:93))
        event(.leftMouseDown,a.x,a.y);event(.leftMouseUp,a.x,a.y)
        print("逆向、拖出取消、单击",moves,clicks)
        precondition(moves==[[0,6],[6,0]] && clicks==[0])
        event(.leftMouseDown,130,80)
        event(.leftMouseDragged,130,108)
        event(.leftMouseDragged,130,650)
        wait(0.9)
        event(.leftMouseUp,130,650)
        wait(0.12)
        print("边缘滚动",moves)
        precondition(moves.last==[0,16] && clicks==[0])
        let store=Store()
        guard store.library==Library(),store.files.root.path.hasPrefix(NSHomeDirectory()),
              NSHomeDirectory().contains("/interaction.") else {throw failure("需要独立测试目录")}
        let dir=store.files.root
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        for i in 1...8 {
            let file=dir.appendingPathComponent("Look-\(i).cube")
            try Data("LUT_3D_SIZE 2\n0 0 0\n1 0 0\n0 1 0\n1 1 0\n0 0 1\n1 0 1\n0 1 1\n1 1 1\n".utf8).write(to:file)
            let url=dir.appendingPathComponent("Photo-\(i).png")
            let img=NSImage(size:NSSize(width:48,height:32))
            img.lockFocus()
            NSColor(calibratedHue:CGFloat(i)/8,saturation:0.7,brightness:0.8,alpha:1).setFill()
            NSRect(x:0,y:0,width:48,height:32).fill()
            img.unlockFocus()
            try NSBitmapImageRep(data:img.tiffRepresentation!)!.representation(using:.png,properties:[:])!.write(to:url)
            store.library.photos.append(try Photo.read(url))
            store.library.presets.append(Preset(name:file.stem,url:file,sample:url))
        }
        let original=store.localPresets
        store.visit(.area(.looks))
        window.contentView=NSHostingView(rootView:Looks().environmentObject(store).frame(width:1000,height:660))
        wait(0.45)
        drag(a,b)
        print("本地页拖动",store.localPresets.map(\.name))
        precondition(store.localPresets[6]==original[0] && store.looks.inspected==nil)
        let picker=LUTPhotoPicker(target:.local(original[0])).environmentObject(store)
        window.contentView=NSHostingView(rootView:picker.frame(width:1000,height:660,alignment:.topLeading))
        wait(0.35)
        event(.leftMouseDown,198,145);event(.leftMouseUp,198,145)
        wait(0.15)
        store.flush()
        let saved=try Library.read(store.files)
        precondition(saved.presets.filter{$0.previewPhoto != nil}.count==1)
        let changed=saved.presets.reversed().map{$0}[6]
        precondition(changed.previewPhoto==store.library.photos[6] && changed.sample==original[0].sample)
        print("本地网格拖动、相片选择器单击、保存回读、原样片保留通过")
        let photo=store.library.photos[0]
        func display(_ limit:Int)->Bool {
            let host=NSHostingView(rootView:BrowsePreview(photo:photo,limit:limit).environmentObject(store).frame(width:1000,height:660))
            window.contentView=host
            wait(0.45)
            host.layoutSubtreeIfNeeded()
            guard let rep=host.bitmapImageRepForCachingDisplay(in:host.bounds) else {return false}
            host.cacheDisplay(in:host.bounds,to:rep)
            guard let color=rep.colorAt(x:rep.pixelsWide/2,y:rep.pixelsHigh/2)?.usingColorSpace(.sRGB) else {return false}
            return color.redComponent-color.blueComponent>0.2
        }
        precondition(display(512))
        try FileManager.default.moveItem(at:photo.url,to:dir.appendingPathComponent("offline.png"))
        precondition(display(160))
        print("原片移走后，胶片条尺寸真实显示已缓存的大图通过")
    }
}
