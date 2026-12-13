import SwiftUI

// 局部缩放只重绘当前原片。快速切片取消旧请求，未放大时不解码完整大图。
struct PhotoLoupe:NSViewRepresentable {
    let photo:Photo
    func makeNSView(context:Context)->PhotoSurface {PhotoSurface(photo)}
    func updateNSView(_ view:PhotoSurface,context:Context) {}
    static func dismantleNSView(_ view:PhotoSurface,coordinator:()) {view.cancel()}
}

final class PhotoSurface:NSView {
    let photo:Photo
    private var bitmap:CGImage?
    private var issue:String?
    private var job:Task<Void,Never>?
    private var request=0
    private var lastLimit=0
    private(set) var zoom:CGFloat=1
    private(set) var pan=CGPoint.zero
    private var held:NSPoint?
    private var start=CGPoint.zero
    init(_ photo:Photo) {
        self.photo=photo
        super.init(frame:.zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel(photo.name)
        setAccessibilityHelp("双击放大或复原，拖动查看细节")
    }
    required init?(coder:NSCoder){fatalError()}
    override var mouseDownCanMoveWindow:Bool {false}
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window==nil {cancel()} else {load()}
    }
    func cancel(){request+=1;job?.cancel();job=nil;lastLimit=0}
    private var fitted:CGSize {
        let ratio=CGFloat(photo.width)/CGFloat(max(1,photo.height))
        let w=min(bounds.width,bounds.height*ratio)
        return CGSize(width:w,height:w/ratio)
    }
    private var pixels:CGFloat {max(fitted.width,fitted.height)*(window?.backingScaleFactor ?? 2)}
    private func load() {
        guard window != nil,pixels>1 else {return}
        let longest=max(photo.width,photo.height)
        let budget=Int(sqrt(32_000_000*Double(longest)/Double(max(1,min(photo.width,photo.height)))))
        let limit=min(max(1,longest),budget,max(1280,Int(ceil(pixels*zoom/768))*768))
        guard limit>lastLimit else {return}
        cancel()
        lastLimit=limit
        let photo=photo,token=request
        let delay=bitmap != nil
        job=Task { [weak self] in
            if delay {try? await Task.sleep(nanoseconds:100_000_000)}
            guard !Task.isCancelled else {return}
            if !delay || limit<=2560 {
                let result=await PhotoPreviews.shared.load(PreviewRequest(photo,limit:2560)){[weak self] image in
                    guard let view=self,view.request==token else {return}
                    view.bitmap=image;view.needsDisplay=true
                }
                guard !Task.isCancelled,self?.request==token else {return}
                if result.state == .offline {
                    self?.bitmap=result.frame?.image;self?.issue="原片未连接";self?.needsDisplay=true;return
                }
                if result.state == .failed {self?.bitmap=nil}
                if result.state == .ready && (limit<=2560 || self?.zoom==1) {
                    self?.lastLimit=min(limit,2560);return
                }
            }
            let work=Task.detached(priority:.userInitiated) {
                try Task.checkCancellation()
                return try Renderer.photograph(photo,grade:Grade(),limit:limit)
            }
            do {
                let image=try await withTaskCancellationHandler(operation:{try await work.value},onCancel:{work.cancel()})
                guard let self=self,self.request==token,!Task.isCancelled else {return}
                self.bitmap=image;self.issue=nil;self.needsDisplay=true
            } catch {
                guard let self=self,self.request==token,!Task.isCancelled else {return}
                self.issue=error.localizedDescription;self.needsDisplay=true
            }
        }
    }
    override func setFrameSize(_ newSize:NSSize) {
        super.setFrameSize(newSize)
        clamp();load();needsDisplay=true
    }
    override func viewDidChangeBackingProperties(){super.viewDidChangeBackingProperties();load()}
    override func draw(_ dirtyRect:NSRect) {
        guard let cg=NSGraphicsContext.current?.cgContext else {return}
        if let image=bitmap {
            let w=fitted.width*zoom,h=fitted.height*zoom
            cg.interpolationQuality = .high
            cg.draw(image,in:CGRect(x:bounds.midX+pan.x-w/2,y:bounds.midY+pan.y-h/2,width:w,height:h))
        } else if let issue=issue {
            let text=NSString(string:issue)
            text.draw(in:bounds.insetBy(dx:20,dy:20),withAttributes:[.foregroundColor:NSColor.lightGray,.font:NSFont.systemFont(ofSize:13)])
        }
    }
    private func clamp() {
        let x=max(0,(fitted.width*zoom-bounds.width)/2)
        let y=max(0,(fitted.height*zoom-bounds.height)/2)
        pan=CGPoint(x:max(-x,min(x,pan.x)),y:max(-y,min(y,pan.y)))
    }
    private func scale(to value:CGFloat,at point:CGPoint) {
        let next=min(12,max(1,value)),ratio=next/zoom
        pan.x=pan.x*ratio+(point.x-bounds.midX)*(1-ratio)
        pan.y=pan.y*ratio+(point.y-bounds.midY)*(1-ratio)
        zoom=next
        clamp();load();needsDisplay=true
        window?.invalidateCursorRects(for:self)
    }
    override func resetCursorRects() {
        if zoom>1 {addCursorRect(visibleRect,cursor:held==nil ? .openHand:.closedHand)}
    }
    override func mouseDown(with event:NSEvent) {
        let point=convert(event.locationInWindow,from:nil)
        if event.clickCount==2 {
            scale(to:zoom>1 ? 1:max(2,CGFloat(max(photo.width,photo.height))/max(1,pixels)),at:point)
            held=nil
        } else if zoom>1 {
            held=point;start=pan;window?.invalidateCursorRects(for:self)
        }
    }
    override func mouseDragged(with event:NSEvent) {
        guard let held=held else {return}
        let p=convert(event.locationInWindow,from:nil)
        pan=CGPoint(x:start.x+p.x-held.x,y:start.y+p.y-held.y)
        clamp();needsDisplay=true
    }
    override func mouseUp(with event:NSEvent) {held=nil;window?.invalidateCursorRects(for:self)}
    override func magnify(with event:NSEvent) {
        scale(to:zoom*(1+event.magnification),at:convert(event.locationInWindow,from:nil))
    }
    override func scrollWheel(with event:NSEvent) {
        if event.modifierFlags.contains(.command) || !event.hasPreciseScrollingDeltas {
            let speed:CGFloat=event.hasPreciseScrollingDeltas ? 0.008:0.10
            scale(to:zoom*exp(event.scrollingDeltaY*speed),at:convert(event.locationInWindow,from:nil))
        } else if zoom>1 {
            pan.x+=event.scrollingDeltaX;pan.y-=event.scrollingDeltaY
            clamp();needsDisplay=true
        }
    }
}
