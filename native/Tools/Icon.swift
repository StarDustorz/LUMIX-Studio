// 原生矢量图标。每一档独立栅格化，缩小时提高轮廓对比，略去纸纹。
import Foundation
import CoreGraphics
import ImageIO

let space=CGColorSpace(name:CGColorSpace.sRGB)!
func rgb(_ hex:Int,_ alpha:Double=1)->CGColor {
    CGColor(colorSpace:space,components:[CGFloat((hex>>16)&255)/255,CGFloat((hex>>8)&255)/255,CGFloat(hex&255)/255,alpha])!
}
func render(_ pixels:Int)->CGImage {
    let ctx=CGContext(data:nil,width:pixels,height:pixels,bitsPerComponent:8,bytesPerRow:0,space:space,
                      bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
    let scale=Double(pixels)/1024
    ctx.translateBy(x:Double(pixels)/2,y:Double(pixels)/2)
    ctx.scaleBy(x:scale,y:-scale)
    let fine=pixels>=128
    let extend:CGGradientDrawingOptions=[.drawsBeforeStartLocation,.drawsAfterEndLocation]
    func gradient(_ stops:[Int])->CGGradient {CGGradient(colorsSpace:space,colors:stops.map{rgb($0)} as CFArray,locations:nil)!}
    let base=CGMutablePath()
    let d=411.0
    for i in 0...3 {
        let t=CGAffineTransform(rotationAngle:Double(i)*Double.pi/2)
        if i==0 {base.move(to:CGPoint(x:0,y:-d))}
        base.addLine(to:CGPoint(x:154,y:-d),transform:t)
        base.addCurve(to:CGPoint(x:352,y:-352),control1:CGPoint(x:259,y:-d),control2:CGPoint(x:312,y:-392),transform:t)
        base.addCurve(to:CGPoint(x:d,y:-154),control1:CGPoint(x:392,y:-312),control2:CGPoint(x:d,y:-259),transform:t)
        base.addLine(to:CGPoint(x:d,y:0),transform:t)
    }
    base.closeSubpath()
    ctx.saveGState()
    ctx.setShadow(offset:CGSize(width:0,height:-9*scale),blur:15*scale,color:rgb(0x423b2d,0.18))
    ctx.addPath(base);ctx.setFillColor(rgb(0xfffdf4));ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState();ctx.addPath(base);ctx.clip()
    ctx.drawLinearGradient(gradient([0xfffef9,0xfbf9ee]),start:CGPoint(x:-64,y:-d),end:CGPoint(x:135,y:d),options:extend)
    ctx.setStrokeColor(rgb(0xffffff,0.94));ctx.setLineWidth(15);ctx.addPath(base);ctx.strokePath()
    ctx.restoreGState()

    // 在同一色层内叠加短铅笔笔触。种子固定，保证不同机器打包一致。
    var seed:UInt64=139
    func random()->Double {
        seed = seed &* 6364136223846793005 &+ 1442695040888963407
        return Double(seed>>32)/4294967296
    }
    func pigment(_ path:CGPath,_ colors:[Int],_ ink:[Int]) {
        ctx.saveGState()
        ctx.addPath(path);ctx.clip(using:.evenOdd)
        let b=path.boundingBoxOfPath
        ctx.drawLinearGradient(gradient(colors),start:CGPoint(x:b.midX-b.width*0.22,y:b.minY),end:CGPoint(x:b.midX+b.width*0.22,y:b.maxY),options:extend)
        if fine {
            ctx.setLineCap(.round)
            for _ in 0..<Int(b.width*b.height/9) {
                let x=b.minX+b.width*random()-45,y=b.minY+b.height*random()+20
                let len=random()*61+5
                ctx.setLineWidth(0.65+random()*3.4)
                ctx.setStrokeColor(rgb(ink[Int(random()*Double(ink.count))],0.02+random()*0.117))
                ctx.move(to:CGPoint(x:x,y:y))
                ctx.addLine(to:CGPoint(x:x+len,y:y-len*(0.48+random()*0.4)))
                ctx.strokePath()
            }
        }
        ctx.restoreGState()
    }
    if pixels<=32 {ctx.scaleBy(x:1.09,y:1.09)}
    let body=CGMutablePath()
    body.move(to:CGPoint(x:-244,y:-62))
    body.addCurve(to:CGPoint(x:-161,y:-139),control1:CGPoint(x:-243,y:-118),control2:CGPoint(x:-222,y:-139))
    body.addCurve(to:CGPoint(x:-70,y:-198),control1:CGPoint(x:-103,y:-139),control2:CGPoint(x:-123,y:-198))
    body.addCurve(to:CGPoint(x:44,y:-200),control1:CGPoint(x:-34,y:-200),control2:CGPoint(x:12,y:-201))
    body.addCurve(to:CGPoint(x:143,y:-144),control1:CGPoint(x:101,y:-199),control2:CGPoint(x:79,y:-146))
    body.addCurve(to:CGPoint(x:244,y:-51),control1:CGPoint(x:222,y:-143),control2:CGPoint(x:244,y:-127))
    body.addCurve(to:CGPoint(x:241,y:103),control1:CGPoint(x:245,y:11),control2:CGPoint(x:244,y:59))
    body.addCurve(to:CGPoint(x:149,y:187),control1:CGPoint(x:238,y:165),control2:CGPoint(x:219,y:185))
    body.addCurve(to:CGPoint(x:-158,y:187),control1:CGPoint(x:47,y:190),control2:CGPoint(x:-55,y:190))
    body.addCurve(to:CGPoint(x:-244,y:96),control1:CGPoint(x:-221,y:185),control2:CGPoint(x:-242,y:162))
    body.addCurve(to:CGPoint(x:-244,y:-62),control1:CGPoint(x:-246,y:41),control2:CGPoint(x:-245,y:-10))
    body.closeSubpath()
    func lens(_ radius:Double)->CGRect {CGRect(x:-radius,y:19-radius,width:radius*2,height:radius*2)}
    body.addEllipse(in:lens(125))
    if pixels>=48 {body.addEllipse(in:CGRect(x:149,y:-90,width:39,height:39))}
    pigment(body,fine ? [0x79e1bd,0x26c9aa,0x02a8a9]:[0x32d5bd,0x009599],[0x039998,0xeaffca,0x008199,0x81ffe4])
    let sun=CGPath(ellipseIn:lens(pixels<=32 ? 72:81),transform:nil)
    pigment(sun,[0xffdf31,0xffb009,0xff7511],[0xfffa71,0xff9300,0xffe442,0xff5500])
    return ctx.makeImage()!
}
let folder=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
for points in [16,32,128,256,512] {
    for scale in [1,2] {
        let name="icon_\(points)x\(points)"+(scale==2 ? "@2x":"")+".png"
        let url=folder.appendingPathComponent(name)
        let output=CGImageDestinationCreateWithURL(url as CFURL,"public.png" as CFString,1,nil)!
        CGImageDestinationAddImage(output,render(points*scale),nil)
        precondition(CGImageDestinationFinalize(output))
    }
}
