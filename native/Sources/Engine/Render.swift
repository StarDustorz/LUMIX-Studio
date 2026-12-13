import AppKit
import CoreImage
import CoreText
import UniformTypeIdentifiers

private let rgb = CGColorSpace(name:CGColorSpace.sRGB)!
private let context = CIContext(options:[.workingColorSpace:rgb,.outputColorSpace:rgb])
private let shells:NSCache<NSString,CGImage> = {
    let cache=NSCache<NSString,CGImage>()
    cache.totalCostLimit=48*1024*1024
    return cache
}()
private let images: NSCache<NSString, CGImage> = {
    let c = NSCache<NSString,CGImage>()
    c.totalCostLimit = 140 * 1024 * 1024
    return c
}()
private func color(_ hex: String) -> CGColor {
    let n = Int(hex, radix:16) ?? 0
    return CGColor(colorSpace:rgb,components:[CGFloat((n >> 16)&255)/255,CGFloat((n >> 8)&255)/255,CGFloat(n&255)/255,1])!
}

enum Renderer {
    static func shell(_ body:CameraBack) throws -> CGImage {
        let key=try fileKey(body.url) as NSString
        if let cached=shells.object(forKey:key) {return cached}
        let image=try body.image()
        shells.setObject(image,forKey:key,cost:image.bytesPerRow*image.height)
        return image
    }

    // 固定的六个 sRGB 输入只用于比较各 LUT 的色彩响应，不接触照片。
    static func palette(for url:URL) throws -> CGImage {
        let patches:[UInt8]=[24,33,49,255, 54,88,115,255, 95,134,120,255,
                             187,150,107,255, 229,186,159,255, 240,235,217,255]
        let strip=CIImage(bitmapData:Data(patches),bytesPerRow:24,size:CGSize(width:6,height:1),format:.RGBA8,colorSpace:rgb)
        let result=try colorCube(url).apply(to:strip)
        guard let colors=context.createCGImage(result,from:strip.extent,format:.RGBA8,colorSpace:rgb) else {throw failure("无法读取预设色样")}
        return colors
    }

    static func photograph(_ p: Photo, grade: Grade, limit: Int) throws -> CGImage {
        let sourceKey=try fileKey(p.readableURL)
        let key = try (sourceKey + ":\(limit):\(grade):" + (grade.lut.map { try fileKey($0) } ?? "")) as NSString
        if let cached = images.object(forKey:key) { return cached }
        // 同一张相片的多款 LUT 共用未经调色的解码结果，避免并行解码多次原片。
        let rawKey=(sourceKey+":source:\(limit)") as NSString
        let decoded:CGImage
        if let cached=images.object(forKey:rawKey) {decoded=cached}
        else {
            guard let src=CGImageSourceCreateWithURL(p.readableURL as CFURL,nil) else {throw failure("找不到原图「\(p.name)」，请检查存储位置")}
            let options:[CFString:Any]=[kCGImageSourceCreateThumbnailFromImageAlways:true,
                kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceThumbnailMaxPixelSize:min(max(p.width,p.height),limit)]
            guard let image=CGImageSourceCreateThumbnailAtIndex(src,0,options as CFDictionary) else {throw failure("无法解码「\(p.name)」")}
            decoded=image
            if limit<=1200 && (grade.lut != nil || limit==640) {
                images.setObject(image,forKey:rawKey,cost:image.bytesPerRow*image.height)
            }
        }
        var base = CIImage(cgImage:decoded)
        if grade.exposure != 0 { base = base.applyingFilter("CIExposureAdjust",parameters:[kCIInputEVKey:grade.exposure]) }
        if grade.saturation != 1 { base = base.applyingFilter("CIColorControls",parameters:[kCIInputSaturationKey:grade.saturation]) }
        var target = base
        if let file = grade.lut {
            target = try colorCube(file).apply(to:base)
        } else if let filter = ["银盐":"CIPhotoEffectNoir","暖调":"CIPhotoEffectInstant","褪色":"CIPhotoEffectFade",
                                "冷调":"CIPhotoEffectProcess","反差":"CIPhotoEffectChrome"][grade.look] {
            target = base.applyingFilter(filter)
        }
        if grade.intensity < 1 {
            target = base.applyingFilter("CIDissolveTransition",parameters:[kCIInputTargetImageKey:target,kCIInputTimeKey:grade.intensity])
        }
        guard let cg = context.createCGImage(target,from:base.extent,format:.RGBA8,colorSpace:rgb) else { throw failure("图像渲染失败") }
        if limit <= 3000 { images.setObject(cg,forKey:key,cost:cg.bytesPerRow*cg.height) }
        return cg
    }

    static func render(_ project: Project, limit: Int, original: Bool = false) throws -> CGImage {
        guard (1...262144).contains(limit),project.pages.indices.contains(project.index),
              !project.photos.isEmpty,project.photos.count==project.grades.count,
              project.photos.count==project.cameraIDs.count else {throw failure("画面尺寸或素材不完整")}
        let sheet = project.page
        guard (1...65536).contains(sheet.w),(1...65536).contains(sheet.h) else {throw failure("画面尺寸无效")}
        let scale = Double(limit)/max(sheet.w,sheet.h)
        let w = max(1,Int((sheet.w*scale).rounded())), h = max(1,Int((sheet.h*scale).rounded()))
        guard limit > 0, w*h <= 80_000_000,
              let ctx = CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:0,space:rgb,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)
              else { throw failure("画面过大，请降低导出倍率") }
        ctx.interpolationQuality = .high
        ctx.translateBy(x:0,y:CGFloat(h))
        ctx.scaleBy(x:CGFloat(w)/sheet.w,y:-CGFloat(h)/sheet.h)
        ctx.setFillColor(color(sheet.paper))
        ctx.fill(CGRect(x:0,y:0,width:sheet.w,height:sheet.h))

        var loaded = [Int:CGImage]()
        var remaining = Dictionary(grouping:sheet.items.filter { $0.hidden != true && ["image","camera","palette","spectrum","device"].contains($0.role) },by: { $0.source ?? 0 }).mapValues(\.count)
        for item in sheet.items where item.hidden != true && item.w>0 && item.h>0 {
            try Task.checkCancellation()
            let source = item.source ?? 0
            guard project.photos.indices.contains(source) else {throw failure("图层引用的相片不存在")}
            let photo = project.photos[source]
            let back = CameraBack.catalog.first { $0.id == project.cameraIDs[source] }
            let rect = item.frame
            ctx.saveGState()
            defer { ctx.restoreGState() }
            ctx.setAlpha(item.opacity ?? 1)
            ctx.translateBy(x:rect.midX,y:rect.midY)
            ctx.rotate(by:(item.turn ?? 0)*Double.pi/180)
            ctx.translateBy(x:-rect.midX,y:-rect.midY)
            if let fill = item.fill { ctx.setFillColor(color(fill)); ctx.fill(rect) }
            if let border = item.border { ctx.setStrokeColor(color(border)); ctx.stroke(rect,width:1) }
            if item.role == "box" { continue }
            if ["text","heading"].contains(item.role) {
                var value = item.value ?? ""
                switch item.binding {
                case "机型":
                    let hasBody = sheet.items.contains { $0.role == "camera" && ($0.source ?? 0) == source }
                    value = hasBody ? back?.model ?? photo.model : photo.model
                case "时间": value = photo.date
                case "年月": value = String(photo.date.prefix(7)).replacingOccurrences(of:".",with:" / ")
                case "日": value = String(photo.date.dropFirst(8).prefix(2))
                case "镜头": value = photo.lens
                case "参数": value = project.template=="侧影" ? photo.exposure.replacingOccurrences(of:"  ·  ",with:"\n") : photo.exposure
                default: break
                }
                if !value.isEmpty {
                    drawText(value,item,ctx)
                    if item.finish == .crossTitle,let print=sheet.items.last(where:{$0.role=="image" && $0.hidden != true}) {
                        let rot = -(item.turn ?? 0)*Double.pi/180
                        let absolute=CGAffineTransform(translationX:item.frame.midX,y:item.frame.midY)
                            .rotated(by:rot).translatedBy(x:-item.frame.midX,y:-item.frame.midY)
                        let mask=CGMutablePath()
                        mask.addRect(print.frame,transform:absolute)
                        ctx.addPath(mask);ctx.clip()
                        var overlay=item;overlay.ink="FFFEF8"
                        drawText(value,overlay,ctx)
                    }
                }
                continue
            }
            if loaded[source] == nil {
                loaded[source] = try photograph(photo,grade:original ? Grade() : project.grades[source],limit:limit)
            }
            guard let image = loaded[source] else { continue }
            remaining[source,default:1] -= 1
            if remaining[source]==0 { loaded[source]=nil }
            switch item.role {
            case "image":
                printImage(image,item,ctx,scale:scale)
            case "device":
                let body=try PrintDevice.render(item,photo:image,width:Int(min(3600,rect.width*scale)),back:item.finish == .back || project.template=="取景之外")
                ctx.saveGState()
                ctx.setShadow(offset:.zero,blur:rect.height*scale*0.032,color:CGColor(gray:0,alpha:0.28))
                ctx.setFillColor(CGColor(gray:0,alpha:0.15))
                ctx.fillEllipse(in:CGRect(x:rect.minX+rect.width*0.12,y:rect.minY+rect.height*0.88,width:rect.width*0.76,height:rect.height*0.033))
                ctx.restoreGState()
                ctx.setShadow(offset:CGSize(width:0,height:-rect.height*scale*0.025),blur:rect.height*scale*0.034,color:CGColor(gray:0,alpha:0.17))
                draw(body,rect,ctx)
            case "camera":
                guard let back = back else { throw failure("请在「机背」中选择与照片匹配的真实机型") }
                let shell = try Renderer.shell(back)
                let factor = min(rect.width/Double(shell.width),rect.height/Double(shell.height))
                let width = Double(shell.width)*factor, height = Double(shell.height)*factor
                let frame = CGRect(x:rect.midX-width/2,y:rect.midY-height/2,width:width,height:height)
                draw(shell,frame,ctx)
                let screen = back.screen.applying(.init(scaleX:factor,y:factor)).offsetBy(dx:frame.minX,dy:frame.minY)
                ctx.translateBy(x:screen.midX,y:screen.midY)
                let rotation = (item.turn ?? 0)
                let upright = abs(rotation)==90
                if upright { ctx.rotate(by:-rotation*Double.pi/180) }
                let sw = upright ? screen.height:screen.width, sh = upright ? screen.width:screen.height
                draw(image,CGRect(x:-sw/2,y:-sh/2,width:sw,height:sh),ctx,zoom:item.crop ?? 1,panX:item.panX ?? 0,panY:item.panY ?? 0)
            case "spectrum":
                PrintSpectrum.draw(image,in:rect,context:ctx,bands:project.template=="一日手记" ? 3:5)
            case "palette":
                let sample = CIImage(cgImage:image)
                for i in 0..<5 {
                    let area = CGRect(x:sample.extent.width*Double(i)/5,y:0,width:sample.extent.width/5,height:sample.extent.height)
                    let average = sample.applyingFilter("CIAreaAverage",parameters:[kCIInputExtentKey:CIVector(cgRect:area)])
                    if let swatch = context.createCGImage(average,from:CGRect(x:0,y:0,width:1,height:1)) {
                        let length = (rect.width+rect.height*0.28)/5
                        draw(swatch,CGRect(x:rect.minX+Double(i)*length,y:rect.minY,width:length-rect.height*0.28,height:rect.height),ctx)
                    }
                }
            default: break
            }
        }
        if !project.signature.isEmpty {
            let label = Element(role:"text",x:sheet.w*0.04,y:sheet.h*0.927,w:sheet.w*0.92,h:sheet.h*0.06,
                                ink:"ffffff",align:"right",size:min(sheet.w,sheet.h)*0.027,weight:600,tracking:1.3)
            ctx.setShadow(offset:.init(width:0,height:-1),blur:4,color:CGColor(gray:0,alpha:0.8))
            drawText(project.signature,label,ctx)
        }
        guard let result = ctx.makeImage() else { throw failure("无法生成作品") }
        return result
    }

    private static func printImage(_ image:CGImage,_ item:Element,_ c:CGContext,scale:Double) {
        let r=item.frame
        func place(_ source:CGImage) {
            draw(source,r,c,zoom:item.crop ?? 1,panX:item.panX ?? 0,panY:item.panY ?? 0)
        }
        func paint(_ hex:String,_ opacity:Double,_ rect:CGRect) {
            c.setFillColor(color(hex).copy(alpha:opacity)!)
            c.fill(rect)
        }
        func wash(_ stops:[CGFloat],_ alpha:[CGFloat],_ a:CGPoint,_ b:CGPoint) {
            let shades=alpha.map{CGColor(colorSpace:rgb,components:[0.035,0.043,0.045,$0])!}
            guard let gradient=CGGradient(colorsSpace:rgb,colors:shades as CFArray,locations:stops) else {return}
            c.drawLinearGradient(gradient,start:a,end:b,options:[])
        }
        func soften(_ amount:Double,desaturate:Bool=false) {
            var base=CIImage(cgImage:image)
            if desaturate {base=base.applyingFilter("CIColorControls",parameters:[kCIInputSaturationKey:0])}
            if amount>0 {
                let ratio=min(1,560/max(base.extent.width,base.extent.height))
                base=base.transformed(by:CGAffineTransform(scaleX:ratio,y:ratio))
                let frame=base.extent
                base=base.clampedToExtent().applyingFilter("CIGaussianBlur",parameters:[kCIInputRadiusKey:amount*min(frame.height,frame.width)]).cropped(to:frame)
            }
            place(context.createCGImage(base,from:base.extent,format:.RGBA8,colorSpace:rgb) ?? image)
        }
        switch item.finish {
        case .floatPrint:
            c.setShadow(offset:CGSize(width:0,height:-r.width*scale*0.018),blur:r.width*scale*0.044,color:CGColor(gray:0,alpha:0.34))
            c.setFillColor(color("FBFAF3"));c.fill(r.insetBy(dx:-2,dy:-2))
            c.setShadow(offset:.zero,blur:0,color:nil)
            place(image)
        case .moon:
            c.addEllipse(in:r);c.clip();place(image)
        case .halo:
            soften(0.104)
            paint("191B22",0.21,r)
            wash([0,0.48,1],[0.39,0,0.37],CGPoint(x:r.midX,y:r.minY),CGPoint(x:r.midX,y:r.maxY))
        case .ghost:
            soften(0,desaturate:true)
            paint("F5F2EA",0.79,r)
        case .dusk:
            place(image)
            wash([0,0.22,0.62,1],[0.64,0.14,0.33,0.85],CGPoint(x:r.midX,y:r.minY),CGPoint(x:r.midX,y:r.maxY))
        case .cinema:
            place(image);paint("101114",0.14,r)
        case .spine:
            place(image)
            let leaf=CGRect(x:r.minX+r.width*0.83,y:r.minY,width:r.width*0.126,height:r.height)
            c.saveGState()
            c.clip(to:leaf)
            soften(0.035)
            paint("FAF7EC",0.74,leaf)
            c.restoreGState()
            let x=r.minX+r.width*0.36
            wash([0,0.4,0.505,0.54,1],[0,0.12,0.4,0.21,0],CGPoint(x:x-r.width*0.047,y:r.minY),CGPoint(x:x+r.width*0.047,y:r.minY))
            paint("FFFFFC",0.23,CGRect(x:x+2,y:r.minY,width:1.6,height:r.height))
        default:place(image)
        }
    }

    private static func draw(_ image:CGImage,_ rect:CGRect,_ c:CGContext,zoom:Double=1,panX:Double=0,panY:Double=0) {
        c.saveGState(); defer { c.restoreGState() }
        c.clip(to:rect)
        let target=PhotoFraming(source:CGSize(width:image.width,height:image.height),viewport:rect,zoom:zoom).frame(x:panX,y:panY)
        c.translateBy(x:target.midX,y:target.midY)
        let dx=target.width,dy=target.height
        c.scaleBy(x:1,y:-1)
        c.draw(image,in:CGRect(x:-dx/2,y:-dy/2,width:dx,height:dy))
    }

    private static func drawText(_ value:String, _ item:Element,_ c:CGContext) {
        if let face=PrintFace(rawValue:item.font ?? ""),item.lines != nil {
            PrintTypography.draw(value,face:face,item:item,ink:color(item.ink ?? "222222"),in:c)
            return
        }
        let weight = (item.weight ?? 400) >= 600
        let size = item.size ?? 16
        let font: NSFont
        switch item.font {
        case "serif": font = NSFont(name:weight ? "TimesNewRomanPS-BoldMT":"TimesNewRomanPSMT",size:size) ?? .systemFont(ofSize:size)
        case "mono": font = .monospacedSystemFont(ofSize:size,weight:weight ? .bold:.regular)
        default: font = PrintFace(rawValue:item.font ?? "")?.face(size) ?? .systemFont(ofSize:size,weight:weight ? .bold:.regular)
        }
        let style = NSMutableParagraphStyle()
        style.alignment = item.align=="right" ? .right : item.align=="center" ? .center : .left
        let attr = NSAttributedString(string:value,attributes:[.font:font,.kern:item.tracking ?? 0,
            .foregroundColor:NSColor(cgColor:color(item.ink ?? "222222"))!, .paragraphStyle:style])
        let path = CGPath(rect:CGRect(x:0,y:0,width:item.w,height:item.h),transform:nil)
        let setter = CTFramesetterCreateWithAttributedString(attr)
        let frame = CTFramesetterCreateFrame(setter,CFRange(),path,nil)
        c.saveGState()
        c.textMatrix = .identity
        c.translateBy(x:item.x,y:item.y+item.h)
        c.scaleBy(x:1,y:-1)
        CTFrameDraw(frame,c)
        c.restoreGState()
    }
}

enum Output: String, CaseIterable {
    case jpg, png, tiff, pdf, json
    var type: UTType {
        switch self { case .jpg: return .jpeg; case .png: return .png; case .tiff: return .tiff; case .pdf: return .pdf; case .json: return .json }
    }
    func export(_ project: Project, at url:URL, scale:Int) throws {
        try project.validate()
        guard (1...4).contains(scale) else { throw failure("导出倍率不受支持") }
        guard !project.photos.contains(where: { $0.url.resolvingSymlinksInPath()==url.resolvingSymlinksInPath() || $0.raw==url })
            else { throw failure("请另选文件名，以免覆盖原片") }
        if self == .json {
            try JSONEncoder().encode(project).write(to:url,options:.atomic)
            return
        }
        let data = NSMutableData()
        func raster(_ p:Project) throws -> CGImage {
            try Renderer.render(p,limit:Int(max(p.page.w,p.page.h))*scale)
        }
        if self == .pdf {
            guard let consumer = CGDataConsumer(data:data),let ctx = CGContext(consumer:consumer,mediaBox:nil,nil) else { throw failure("无法创建 PDF") }
            for i in project.pages.indices {
                try autoreleasepool {
                    var p = project; p.index = i
                    var frame = CGRect(x:0,y:0,width:p.page.w,height:p.page.h)
                    let image = try raster(p)
                    ctx.beginPage(mediaBox:&frame)
                    ctx.draw(image,in:frame)
                    ctx.endPage()
                }
            }
            ctx.closePDF()
        } else {
            guard let writer = CGImageDestinationCreateWithData(data,type.identifier as CFString,1,nil) else { throw failure("无法创建导出文件") }
            CGImageDestinationAddImage(writer,try raster(project),[kCGImageDestinationLossyCompressionQuality:0.97] as CFDictionary)
            guard CGImageDestinationFinalize(writer) else { throw failure("图像写入失败") }
        }
        try (data as Data).write(to:url,options:.atomic)
    }
}
