import AppKit
import CoreText

enum PrintTypography {
    // 始终使用画布坐标做断行和字距计算，缩略图与导出共用相同基线。
    static func draw(_ value:String,face:PrintFace,item:Element,ink:CGColor,in c:CGContext) {
        guard !value.isEmpty,item.w>0,item.h>0 else {return}
        if item.finish == .vertical {
            if !value.unicodeScalars.contains(where:{$0.value>=0x2E80}) {
                var rotated=item
                rotated.finish=nil
                rotated.w=item.h;rotated.h=item.w
                rotated.x=0;rotated.y=0
                rotated.align="left"
                rotated.size=min(item.size ?? 76,rotated.w/max(1,Double(value.count)*0.51))
                c.saveGState();defer{c.restoreGState()}
                c.translateBy(x:item.frame.maxX,y:item.y)
                c.rotate(by:.pi/2)
                draw(value,face:face,item:rotated,ink:ink,in:c)
                return
            }
            let chars=Array(value.filter{!$0.isWhitespace})
            let step=min((item.size ?? 24)*1.36,item.h/Double(max(chars.count,1)))
            var glyph=item
            glyph.finish=nil;glyph.h=step;glyph.size=min(item.w*0.91,step/1.29)
            for (i,ch) in chars.enumerated() {
                glyph.y=item.y+Double(i)*step
                draw(String(ch),face:face,item:glyph,ink:ink,in:c)
            }
            return
        }
        let size=min(item.size ?? 24,item.h*0.9)
        let editorial=[PrintFace.book,.italic,.editorial,.light,.song].contains(face)
        let roman:PrintFace
        switch face {
        case .wenKai:roman = .cursive
        case .xiaoWei:roman = .garamond
        case .song,.light,.kai:roman = .book
        default:roman=face
        }
        let han:PrintFace
        switch face {
        case .wenKai,.cursive:han = .wenKai
        case .xiaoWei,.garamond:han = .xiaoWei
        case .kai:han = .kai
        default:han=editorial ? (face == .light ? .light:.song):.ping
        }
        let mixed=value.unicodeScalars.contains{$0.value>=0x2E80 && $0.value<=0xFFFF}
        let font=roman.face(size*(mixed ? 0.96:1))
        let text=NSMutableAttributedString(string:value,attributes:[.font:font,.kern:item.tracking ?? 0,
            .foregroundColor:NSColor(cgColor:ink) ?? NSColor.black])
        if mixed {
            let cf=han.face(size)
            let chars=value as NSString
            for i in 0..<chars.length {
                let code=chars.character(at:i)
                if code>=0x2E80 && !(0xD800...0xDFFF).contains(code) {
                    text.addAttributes([.font:cf,.kern:0.04*size],range:NSRange(location:i,length:1))
                }
            }
        }
        let maxLines=max(1,min(item.lines ?? 1,Int(item.h/(1.15*size))))
        let typesetter=CTTypesetterCreateWithAttributedString(text)
        var lines=[CTLine](),start=0
        while start<text.length && lines.count<maxLines {
            let remaining=text.length-start
            let last=lines.count==maxLines-1
            let count=last ? remaining:max(1,CTTypesetterSuggestLineBreak(typesetter,start,item.w))
            let line=CTTypesetterCreateLine(typesetter,CFRange(location:start,length:min(remaining,count)))
            if last && CTLineGetTypographicBounds(line,nil,nil,nil)>item.w {
                let dot=CTLineCreateWithAttributedString(NSAttributedString(string:"…",attributes:text.attributes(at:start,effectiveRange:nil)))
                lines.append(CTLineCreateTruncatedLine(line,item.w,.end,dot) ?? dot)
            } else {lines.append(line)}
            start+=count
        }
        let leading=size*1.26
        let center=item.y+item.h/2-Double(lines.count-1)*leading/2
        let anchor:Double=item.align=="right" ? 1:item.align=="center" ? 0.5:0
        c.saveGState();defer{c.restoreGState()}
        c.clip(to:item.frame)
        c.textMatrix = .identity
        c.translateBy(x:item.x,y:0)
        c.scaleBy(x:1,y:-1)
        for (i,line) in lines.enumerated() {
            let width=CTLineGetTypographicBounds(line,nil,nil,nil)-CTLineGetTrailingWhitespaceWidth(line)
            let baseline=center+Double(i)*leading+(font.ascender+font.descender)/2
            c.textPosition=CGPoint(x:(item.w-width)*anchor,y:-baseline)
            CTLineDraw(line,c)
        }
    }
}

enum PrintSpectrum {
    // 在已应用 LUT 的小样上做确定性的颜色聚类。按亮度排序，按覆盖率分配宽度。
    static func draw(_ image:CGImage,in rect:CGRect,context:CGContext,bands:Int) {
        let size=48
        guard let buffer=CGContext(data:nil,width:size,height:size,bitsPerComponent:8,bytesPerRow:size*4,
             space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue),
              let data=buffer.data?.assumingMemoryBound(to:UInt8.self) else {return}
        buffer.interpolationQuality = .medium
        buffer.draw(image,in:CGRect(x:0,y:0,width:size,height:size))
        typealias RGB=SIMD3<Double>
        func light(_ v:RGB)->Double {v.x*0.2126+v.y*0.7152+v.z*0.0722}
        var pixels=[RGB]()
        for i in stride(from:0,to:size*size*4,by:4) {
            pixels.append(RGB(Double(data[i]),Double(data[i+1]),Double(data[i+2]))/255)
        }
        pixels.sort{light($0)<light($1)}
        var centers=[RGB]()
        for index in 0..<bands {
            let offset=pixels.count*(index*2+1)/(2*bands)
            centers.append(pixels[offset])
        }
        var counts=[Int]()
        for _ in 0..<6 {
            var sums=Array(repeating:RGB.zero,count:bands)
            counts=Array(repeating:0,count:bands)
            for pixel in pixels {
                var best=0,dist=Double.infinity
                for i in centers.indices {
                    let v=centers[i]-pixel,d=v.x*v.x+v.y*v.y+v.z*v.z
                    if d<dist {dist=d;best=i}
                }
                sums[best]+=pixel;counts[best]+=1
            }
            for i in centers.indices where counts[i]>0 {centers[i]=sums[i]/Double(counts[i])}
        }
        var x=rect.minX
        context.setShouldAntialias(false)
        for i in centers.indices.sorted(by:{light(centers[$0])<light(centers[$1])}) {
            let color=centers[i],length=rect.width*Double(counts[i])/Double(pixels.count)
            context.setFillColor(red:color.x,green:color.y,blue:color.z,alpha:1)
            context.fill(CGRect(x:x,y:rect.minY,width:length,height:rect.height))
            x+=length
        }
    }
}
