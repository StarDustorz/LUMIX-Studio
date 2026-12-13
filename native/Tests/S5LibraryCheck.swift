import SwiftUI
import ImageIO

// 仅使用隔离 HOME。可选输入为已取得的 Autumn Dawn 原文件，重放下载后的流程。
@main struct S5LibraryCheck {
    @MainActor static func main() throws {
        setbuf(stdout,nil)
        let root=URL(fileURLWithPath:NSHomeDirectory(),isDirectory:true),fm=FileManager.default
        guard root.lastPathComponent.hasPrefix("s5-check."),!root.path.hasPrefix("/Volumes/") else {throw failure("需要隔离目录")}
        let repo=LibraryFiles(root:root.appendingPathComponent("LibraryTest"))
        let src=root.appendingPathComponent("Test.cube")
        let cube="LUT_3D_SIZE 2\n#LUMIXPHOTOSTYLE STD\n0 0 0\n1 0 0\n0 1 0\n1 1 0\n0 0 1\n1 0 1\n0 1 1\n1 1 1\n"
        let real=CommandLine.arguments.count>1
        if real {try fm.copyItem(at:URL(fileURLWithPath:CommandLine.arguments[1]),to:src)}
        else {try Data(cube.utf8).write(to:src)}
        let name=real ? "Autumn Dawn":"自然 · 旅行"
        let entry=CommunityEntry(id:"test",name:name,author:"Studio",style:"VLOG")
        let zip=Process()
        zip.executableURL=URL(fileURLWithPath:"/usr/bin/zip")
        let archive=root.appendingPathComponent("lut.zip")
        zip.arguments=["-jq",archive.path,src.path]
        try zip.run();zip.waitUntilExit()
        let encoded=try Data(contentsOf:archive)
        let loaded=try Community.install(encoded,entry:entry,files:repo)
        precondition(loaded.presets.count==1 && loaded.warnings.isEmpty)
        let p=loaded.presets[0],original=try Data(contentsOf:src)
        let stored=try Data(contentsOf:p.url)
        let cache=repo.root.appendingPathComponent("S5L")
        let made=try fm.contentsOfDirectory(at:cache,includingPropertiesForKeys:nil)
        precondition(made.count==1 && stored==original)
        let child=made[0].appendingPathComponent("001.S5L")
        let baked=try Slot.checkedData(child)
        precondition(baked[63]==2 && baked.count==(real ? 146756:22660))
        func displayName(_ bytes:Data)->String {String(decoding:bytes[16..<40].prefix{$0 != 0},as:UTF8.self)}
        precondition(displayName(baked)=="STD-"+name && p.name==name && entry.style=="VLOG")
        print("下载时生成 S5L",name,"→",displayName(baked),"本地名称和原件不变")
        let second=try Community.install(encoded,entry:entry,files:repo)
        precondition(loaded.presets==second.presets)
        let repeatURL=try repo.preparedS5L(p)
        precondition(repeatURL==child)
        var broken=baked;broken[100] ^= 1
        try broken.write(to:child)
        let repaired=try Slot.checkedData(repo.preparedS5L(p))
        precondition(repaired==baked)
        print("ZIP → CUBE → 自动 S5L、原始字节、格调、重复下载、损坏缓存重建通过",name,contentHash(baked))
        let output=ProcessInfo.processInfo.environment["QA"].map{URL(fileURLWithPath:$0)}
        if real,let output=output {
            for grid in [17,33] {
                let data=try Slot.checkedData(repo.preparedS5L(p,grid:grid))
                try data.write(to:output.appendingPathComponent("native\(grid).S5L"))
                print(grid,contentHash(data))
            }
        }
        let sample=root.appendingPathComponent("Reader")
        try fm.createDirectory(at:sample,withIntermediateDirectories:true)
        let id=UUID(),reader=try CardTarget(sample,fixture:"exfat",simulatedVolume:id)
        let suite="ReaderTest."+UUID().uuidString
        let defaults=UserDefaults(suiteName:suite)!
        defer {defaults.removePersistentDomain(forName:suite)}
        var memory=CardModelMemory(defaults:defaults)
        let noHints=try CardModel.sources(reader)
        precondition(noHints.isEmpty && CardModel.initial(reader,saved:nil,sources:[],hasSlots:true)==nil)
        func shot(_ model:String,_ dir:String)throws {
            let folder=sample.appendingPathComponent("DCIM/"+dir)
            try fm.createDirectory(at:folder,withIntermediateDirectories:true)
            let out=CGImageDestinationCreateWithURL(folder.appendingPathComponent("P001.JPG") as CFURL,"public.jpeg" as CFString,1,nil)!
            let bitmap=CGContext(data:nil,width:8,height:8,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
            CGImageDestinationAddImage(out,bitmap.makeImage()!,[kCGImagePropertyTIFFDictionary:[kCGImagePropertyTIFFModel:model]] as CFDictionary)
            precondition(CGImageDestinationFinalize(out))
        }
        try shot("DC-S9","100_PANA")
        let one=try CardModel.sources(reader)
        precondition(one==["DC-S9"] && CardModel.initial(reader,saved:nil,sources:one,hasSlots:false)==nil)
        memory.choose("DC-S9",for:reader)
        let alias=root.appendingPathComponent("Renamed")
        try fm.createDirectory(at:alias,withIntermediateDirectories:true)
        let other=try CardTarget(alias,fixture:"exfat",simulatedVolume:id)
        var later=CardModelMemory(defaults:defaults)
        later.mounted([other])
        precondition(CardModel.initial(other,saved:later.saved(other),sources:one,hasSlots:false)=="DC-S9")
        later.mounted([reader,other])
        precondition(later.saved(reader)==nil && later.saved(other)==nil)
        later.mounted([other])
        later.choose(nil,for:other)
        memory.mounted([])
        precondition(memory.saved(reader)==nil)
        let temp=try CardTarget(sample,fixture:"exfat")
        memory.choose("S5L",for:temp)
        precondition(memory.saved(temp)=="S5L")
        memory.mounted([])
        precondition(memory.saved(temp)==nil)
        try shot("DC-S5","101_PANA")
        let mixed=try CardModel.sources(reader)
        precondition(mixed==["DC-S9","DC-S5"] && CardModel.initial(reader,saved:"DC-S9",sources:mixed,hasSlots:false)==nil)
        precondition(CardModel.initial(reader,saved:"DC-S5",sources:one,hasSlots:false)==nil)
        let direct=try CardTarget(sample,fixture:"exfat",simulatedModel:"DC-S5",simulatedVolume:id)
        precondition(CardModel.initial(direct,saved:"DC-S9",sources:one,hasSlots:false)=="DC-S5")
        try fm.moveItem(at:sample.appendingPathComponent("DCIM/101_PANA"),to:alias.appendingPathComponent("external"))
        try fm.createSymbolicLink(at:sample.appendingPathComponent("DCIM/link"),withDestinationURL:alias.appendingPathComponent("external"))
        let checked=try CardModel.sources(reader)
        precondition(checked==one)
        print("模拟读卡器，空卡、EXIF 提示、混用、改卷名、重复 UUID、无 UUID、忘记机型、直连优先、跳过链接通过")
        let blank=root.appendingPathComponent("Empty")
        try fm.createDirectory(at:blank,withIntermediateDirectories:true)
        let vlt=root.appendingPathComponent("Look.vlt")
        let text="# panasonic vlt file version 1.0\nLUT_3D_SIZE 17\n"+String(repeating:"800 1500 3100\n",count:4913)
        try Data(text.utf8).write(to:vlt)
        let log=Preset(name:"Look",url:vlt)
        let converted=try Slot.checkedData(repo.preparedS5L(log))
        precondition(converted.count==22660 && converted[63]==0)
        for model in ["DC-S9","DC-S5M2","DC-S5M2X","DC-BGH1","DC-BS1H","DC-UNKNOWN"] {
            let target=try CardTarget(blank,fixture:"exfat",simulatedModel:model)
            precondition(!target.supportsSlots && (try? SlotEdit(target))==nil)
            if model=="DC-BGH1" || model=="DC-BS1H" {
                let plan=try CardTransfer(target:target,model:model,presets:[p],labels:[p.id:"Look"])
                precondition(plan.pending.isEmpty && plan.items.first?.problem=="仅支持 VLT")
                let valid=try CardTransfer(target:target,model:model,presets:[log])
                precondition(valid.pending.count==1)
                try valid.commit()
                let copy=blank.appendingPathComponent("Look.vlt")
                let check=try Data(contentsOf:copy)
                precondition(check==Data(text.utf8))
                try fm.removeItem(at:copy)
                print(model,"CUBE / S5L 拒绝、VLT 原样导出与回读通过")
            }
        }
        let first=try CardTarget(blank,fixture:"exfat")
        let external=try CardTarget(blank,fixture:"apfs")
        precondition(first.supportsSlots && !external.supportsSlots)
        for model in ["DC-S5","DC-S5D"] {
            let card=root.appendingPathComponent(model)
            try fm.createDirectory(at:card,withIntermediateDirectories:true)
            let originalFile=card.appendingPathComponent("DCIM/keep.jpg")
            try fm.createDirectory(at:originalFile.deletingLastPathComponent(),withIntermediateDirectories:true)
            try Data([9,8,7]).write(to:originalFile)
            let target=try CardTarget(card,fixture:model=="DC-S5" ? "msdos":"exfat",simulatedModel:model)
            var edit=try SlotEdit(target)
            try edit.add(p,grid:0,files:repo,source:entry)
            try edit.add(p,grid:0,files:repo,source:entry)
            precondition(edit.order==["001.S5L"] && edit.additions["001.S5L"]==baked)
            precondition(edit.mapping["001.S5L"]?.components(separatedBy:"\t")[1]==displayName(baked))
            let variant=root.appendingPathComponent("variant.cube")
            try Data(cube.replacingOccurrences(of:"1 1 1\n",with:"0.8 1 1\n").utf8).write(to:variant)
            var collision=edit
            try collision.add(Preset(name:"std-"+name,url:variant),grid:0,files:repo)
            let distinct=collision.additions["002.S5L"]!
            precondition(displayName(distinct)=="STD-"+name+"-2" && collision.additions["001.S5L"]==baked)
            let fallback=try SlotBaker.bake(Data(cube.replacingOccurrences(of:"#LUMIXPHOTOSTYLE STD\n",with:"").utf8),format:"cube",name:"Test",grid:17,community:"VLOG")
            precondition(displayName(fallback)=="VLOG-Test" && fallback[63]==0)
            let backup=root.appendingPathComponent("Snapshots")
            do {
                try edit.commit(backupFolder:backup,after:{if $0==SlotEdit.map {throw failure("中断")}})
                preconditionFailure("未中断")
            } catch {}
            let empty=try SlotEdit(target)
            precondition(empty.originals.isEmpty)
            try edit.commit(backupFolder:backup)
            let dir=edit.directory
            let manifest=dir.appendingPathComponent(SlotEdit.index)
            try Data("# original\n001.S5L\n".utf8).write(to:manifest)
            var read=try SlotEdit(target)
            precondition(read.issues.isEmpty && read.mapping["001.S5L"]?.contains("\tSTD\t")==true)
            let next=root.appendingPathComponent("two.cube")
            try Data(cube.replacingOccurrences(of:"STD",with:"NATURAL").utf8).write(to:next)
            try read.add(Preset(name:"山水之间的漫长旅行",url:next),grid:17,files:repo)
            read.order.reverse()
            try read.commit(backupFolder:backup)
            var again=try SlotEdit(target)
            try again.add(p,grid:0,files:repo)
            let preserved=try Data(contentsOf:originalFile)
            let title=try Slot.read(dir.appendingPathComponent("002.S5L")).name
            precondition(preserved==Data([9,8,7]) && title=="NAT-山水之间的漫" && again.order==["002.S5L","001.S5L"] && again.additions.isEmpty)
            precondition(again.originals["001.S5L"]==baked && again.originals["002.S5L"]?[63]==3)
            again.order=(1...256).map{String(format:"%03d.S5L",$0)}
            do {try again.add(Preset(name:"Other",url:next),grid:33);preconditionFailure("目录超限")} catch {}
            print(model,target.system,"模拟卡空槽、写后回读、排序、索引注释、中文标题、满目录、中断回滚与 DCIM 隔离通过")
        }
        if let output=output {
            _=NSApplication.shared;NSApp.setActivationPolicy(.accessory)
            let store=Store()
            store.library.presets=[p]
            let panel=CardExportSheet(target:first,done:{},defaultModel:CardModel.slots,preferSlots:true).environmentObject(store).background(Color(nsColor:.windowBackgroundColor))
            let host=NSHostingView(rootView:panel)
            let window=NSWindow(contentRect:NSRect(x:-5000,y:-5000,width:734,height:516),styleMask:.borderless,backing:.buffered,defer:false)
            window.contentView=host;window.orderFrontRegardless()
            func wait(_ t:Double){RunLoop.current.run(until:Date().addingTimeInterval(t))}
            func tap(_ x:CGFloat,_ y:CGFloat){
                func event(_ type:NSEvent.EventType)->NSEvent {
                    NSEvent.mouseEvent(with:type,location:NSPoint(x:x,y:516-y),modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
                }
                // NSTableView 会在 mouseDown 内同步等待 mouseUp。只投递给本测试进程的离屏窗口。
                NSApp.postEvent(event(.leftMouseUp),atStart:true)
                window.sendEvent(event(.leftMouseDown))
                if let up=NSApp.nextEvent(matching:.leftMouseUp,until:Date(),inMode:.default,dequeue:true) {window.sendEvent(up)}
                wait(0.4)
            }
            wait(0.7);tap(118,106);tap(303,452);wait(0.4)
            let bitmap=host.bitmapImageRepForCachingDisplay(in:host.bounds)!
            host.cacheDisplay(in:host.bounds,to:bitmap)
            try bitmap.representation(using:.png,properties:[:])!.write(to:output.appendingPathComponent("slots.png"))
            let untouched=try fm.contentsOfDirectory(atPath:blank.path)
            precondition(untouched.isEmpty)
            print("原生槽位工作区，预览未改卡")
            store.cardModels=CardModelMemory(defaults:defaults)
            let chooser=NSHostingView(rootView:CardExportSheet(target:reader,done:{}).environmentObject(store).background(Color(nsColor:.windowBackgroundColor)))
            window.contentView=chooser
            wait(0.65)
            func capture(_ name:String)throws {
                let img=chooser.bitmapImageRepForCachingDisplay(in:chooser.bounds)!
                chooser.cacheDisplay(in:chooser.bounds,to:img)
                try img.representation(using:.png,properties:[:])!.write(to:output.appendingPathComponent(name+".png"))
            }
            try capture("chooser")
            tap(90,110)
            try capture("selected")
            precondition(store.cardModels.saved(reader)=="DC-S9")
            tap(681,36)
            try capture("change")
            tap(80,482)
            precondition(store.cardModels.saved(reader)==nil)
            tap(80,398)
            precondition(store.cardModels.saved(reader)==CardModel.slots)
            let names=try fm.contentsOfDirectory(atPath:sample.path)
            precondition(names==["DCIM"])
            print("读卡器界面，S9 → 更换机型 → 忘记 → S5L，未写卡")
        }
    }
}
