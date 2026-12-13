import SwiftUI

@main struct PhotoPerformance {
    @MainActor static func main() throws {
        setbuf(stdout,nil)
        _=NSApplication.shared;NSApp.setActivationPolicy(.accessory)
        let store=Store()
        guard NSHomeDirectory().contains("/photos23."),store.library==Library() else {throw failure("仅能在独立目录运行")}
        let count=Int(CommandLine.arguments[1])!
        let dir=URL(fileURLWithPath:CommandLine.arguments[2],isDirectory:true)
        let fm=FileManager.default
        try fm.createDirectory(at:dir,withIntermediateDirectories:true)
        let image=NSImage(size:CGSize(width:800,height:600))
        image.lockFocus()
        NSGradient(starting:.systemPink,ending:.systemPurple)!.draw(in:NSRect(x:0,y:0,width:800,height:600),angle:30)
        image.unlockFocus()
        let bytes=NSBitmapImageRep(data:image.tiffRepresentation!)!.representation(using:.jpeg,properties:[:])!
        let timeline=CommandLine.arguments.contains("--timeline")
        let months=(0..<48).map{String(format:"%04d.%02d.01",2026-$0/12,12-$0%12)}
        var list=[Photo]()
        for i in 0..<count {
            let name=String(format:"IMG_%06d",(i*7919)%count)
            let file=dir.appendingPathComponent(name+".jpg")
            if count<=10000 && !fm.fileExists(atPath:file.path) {try bytes.write(to:file)}
            list.append(Photo(url:file,name:name,width:800,height:600,model:"DC-S9",lens:"",exposure:"",date:timeline ? months[i%48]:"2026-12-13"))
        }
        store.library.photos=list
        let start=Date()
        store.visit(.area(.gallery))
        func time(_ t:Date)->Int {Int(-t.timeIntervalSinceNow*1000)}
        print("规模",count)
        let sorted=store.photos
        if timeline {print("时间轴月份",store.galleryResults.timeline.months.count)}
        print("首次进入含索引排序 ms",time(start),sorted.count)
        let repeatStart=Date()
        for _ in 0..<(count>15000 ? 1:4) {precondition(store.photos.first?.name=="IMG_000000")}
        print("再次访问均值 ms",Double(time(repeatStart))/(count>15000 ? 1:4))
        if count>15000 {return}
        let window=NSWindow(contentRect:NSRect(x:-5000,y:-5000,width:1100,height:750),styleMask:[.borderless],backing:.buffered,defer:false)
        let view=LibraryView().environmentObject(store).frame(width:1100,height:750)
        let t=Date()
        var host=NSHostingView(rootView:view)
        window.contentView=host
        window.orderFrontRegardless()
        func rendered()->Bool {
            host.layoutSubtreeIfNeeded()
            let rect=NSRect(x:0,y:100,width:1100,height:20)
            guard let rep=host.bitmapImageRepForCachingDisplay(in:rect) else {return false}
            host.cacheDisplay(in:rect,to:rep)
            for x in (timeline ? [135,380,630,870]:[110,340,550,760,977]) {
                guard let c=rep.colorAt(x:x*rep.pixelsWide/1100,y:rep.pixelsHigh/2)?.usingColorSpace(.sRGB),c.redComponent-c.greenComponent>0.16 else {return false}
            }
            return true
        }
        while !rendered() && time(t)<15000 {RunLoop.current.run(until:Date().addingTimeInterval(0.008))}
        print(timeline ? "首行四张 ms":"首行五张 ms",time(t),rendered())
        RunLoop.current.run(until:Date().addingTimeInterval(0.3))
        let revisit=Date()
        window.contentView=nil
        let next=NSHostingView(rootView:view)
        window.contentView=next
        host=next
        while !rendered() && time(revisit)<5000 {RunLoop.current.run(until:Date().addingTimeInterval(0.005))}
        print("回访首行 ms",time(revisit),rendered())
        let s=Date()
        store.gallery.selectAll([sorted[0].url])
        host.layoutSubtreeIfNeeded()
        print("单选刷新 ms",time(s),rendered())
        func scroll(_ v:NSView)->NSScrollView? {v as? NSScrollView ?? v.subviews.lazy.compactMap(scroll).first}
        if let grid=scroll(host) {
            var durations=[Int]()
            for n in 1...36 {
                let a=Date()
                grid.contentView.scroll(to:CGPoint(x:0,y:n*65))
                grid.reflectScrolledClipView(grid.contentView)
                host.layoutSubtreeIfNeeded()
                RunLoop.current.run(until:Date().addingTimeInterval(0.008))
                durations.append(time(a))
            }
            print("36次滚动含8ms事件循环 估算中位/p95 ms",durations.sorted()[18],durations.sorted()[34])
        }
        var usage=rusage()
        getrusage(RUSAGE_SELF,&usage)
        print("峰值常驻内存 MiB",usage.ru_maxrss/1048576)
    }
}
