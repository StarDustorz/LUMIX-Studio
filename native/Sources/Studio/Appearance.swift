import SwiftUI

// 系统字体对中文使用苹方，英文与数值由 SF 负责。只在会变化的读数固定数字宽度。
enum TypeRamp {
    static let title=Font.system(size:17,weight:.semibold)
    static let section=Font.system(size:14,weight:.semibold)
    static let row=Font.system(size:14)
    static let control=Font.system(size:13,weight:.medium)
    static let detail=Font.system(size:12)
    static let reading=Font.system(size:12,weight:.medium).monospacedDigit()
    static let caption=Font.system(size:12,weight:.medium)
}

// 同点数的 SF Symbols 在相同的方框里有明显的视重差异，按轮廓修正。
struct StudioGlyph:View {
    var name:String
    var size:CGFloat
    var weight:Font.Weight
    init(_ name:String,_ size:CGFloat=16,weight:Font.Weight = .regular) {
        self.name=name;self.size=size;self.weight=weight
    }
    private var adjustment:CGFloat {
        switch name {
        case "chevron.left","chevron.right","chevron.down","chevron.up":return -2
        case "square.and.arrow.up","arrow.up.left.and.arrow.down.right","arrow.down.right.and.arrow.up.left":return -1
        case "photo.on.rectangle.angled","camera","rectangle.stack","sidebar.left","sidebar.right":return -0.5
        case "camera.filters","square.stack.3d.up","viewfinder","plus":return 1
        default:return 0
        }
    }
    var body:some View {
        Image(systemName:name).symbolRenderingMode(.monochrome)
            .font(.system(size:size+adjustment,weight:weight)).frame(width:size+5,height:size+5)
            .offset(y:name=="square.and.arrow.up" ? -0.75:0)
            .accessibilityHidden(true)
    }
}

struct StudioPanel:ViewModifier {
    @Environment(\.colorScheme) var scheme
    var corner:CGFloat=10
    func body(content:Content)->some View {
        let shape=RoundedRectangle(cornerRadius:corner,style:.continuous)
        content.background {
            shape.fill(Color(white:scheme == .dark ? 0.181:1))
        }.overlay(shape.strokeBorder(Color.primary.opacity(0.075),lineWidth:0.7).allowsHitTesting(false))
    }
}

struct SegmentFace:ViewModifier {
    @Environment(\.colorScheme) private var scheme
    let active:Bool
    func body(content:Content)->some View {
        content.foregroundColor(active ? .primary:.secondary)
            .background {
                if active {
                    let shape=RoundedRectangle(cornerRadius:7,style:.continuous)
                    shape.fill(Color(white:scheme == .dark ? 0.315:1))
                        .overlay(shape.strokeBorder(Color.primary.opacity(0.075),lineWidth:0.6))

                }
            }.contentShape(Rectangle()).accessibilityAddTraits(active ? .isSelected:[])
    }
}
extension View {
    func segmentRail()->some View {
        padding(3).background(Color.primary.opacity(0.054),in:RoundedRectangle(cornerRadius:10,style:.continuous))
    }
}

struct PhotoSurfaceColor:View {
    @Environment(\.colorScheme) private var scheme
    var body:some View {Color(white:scheme == .dark ? 0.165:1)}
}

struct StudioDesk:View {
    @Environment(\.colorScheme) private var scheme
    var body:some View {Color(white:scheme == .dark ? 0.117:0.956)}
}

// 交给 AppKit 管理光标区域，拖动中收起视图时也不会遗留 push 的光标。
struct CursorArea:NSViewRepresentable {
    let cursor:NSCursor
    init(_ cursor:NSCursor){self.cursor=cursor}
    final class Area:NSView {
        var cursor:NSCursor = .arrow
        override func resetCursorRects(){addCursorRect(visibleRect,cursor:cursor)}
        override func hitTest(_ point:NSPoint)->NSView? {nil}
    }
    func makeNSView(context:Context)->Area {Area()}
    func updateNSView(_ view:Area,context:Context) {
        if view.cursor !== cursor {view.cursor=cursor;view.window?.invalidateCursorRects(for:view)}
    }
}

// 使用原窗口的三个系统按钮，保留缩放菜单、辅助功能及全屏行为。
struct WindowChrome:NSViewRepresentable {
    final class Anchor:NSView {
        override func hitTest(_ point:NSPoint)->NSView? {nil}
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            let center=NotificationCenter.default
            center.removeObserver(self)
            guard let window=window else{return}
            for name in [NSWindow.didResizeNotification,NSWindow.didExitFullScreenNotification,
                         NSWindow.didBecomeKeyNotification,NSWindow.didEndLiveResizeNotification] {
                center.addObserver(self,selector:#selector(schedule),name:name,object:window)
            }
            schedule()
        }
        private var queued=false
        @objc private func schedule() {
            guard !queued else{return}
            queued=true
            DispatchQueue.main.async {[weak self] in self?.queued=false;self?.align()}
        }
        private func align() {
            guard let win=window,!win.styleMask.contains(.fullScreen),win.styleMask.contains(.fullSizeContentView),
                  let close=win.standardWindowButton(.closeButton),let mini=win.standardWindowButton(.miniaturizeButton),
                  let zoom=win.standardWindowButton(.zoomButton),let bar=close.superview?.superview,
                  bar.window===win,bar !== win.contentView,bar.frame.height<=66,bar.frame.width>=win.frame.width-8 else {return}
            var frame=bar.frame
            frame.size.height=45
            frame.origin.y=win.frame.height-frame.height
            if frame != bar.frame {bar.frame=frame;bar.layoutSubtreeIfNeeded()}
            let spacing=max(18,mini.frame.minX-close.frame.minX)
            for (i,control) in [close,mini,zoom].enumerated() {
                var point=control.frame.origin
                point.x=17+CGFloat(i)*spacing
                control.setFrameOrigin(point)
            }
        }
        deinit {NotificationCenter.default.removeObserver(self)}
    }
    func makeNSView(context:Context)->Anchor {Anchor()}
    func updateNSView(_ view:Anchor,context:Context) {}
}

// 相同的悬停和按压时序，鼠标移出或窗口失焦立刻取消。
struct Tactile:ViewModifier {
    let pressed:Bool
    var selected=false
    var primary=false
    var image=false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.controlActiveState) private var activity
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isFocused) private var isFocused
    @State private var hovered=false
    func body(content:Content)->some View {
        let over=enabled && hovered && activity != .inactive
        let down=enabled && pressed && activity != .inactive
        let fill:Double=down ? 0.135:selected ? (scheme == .dark ? 0.14:0.075):over ? 0.055:0
        let shape=RoundedRectangle(cornerRadius:image ? 5:6,style:.continuous)
        let tint:Color=down ? .black.opacity(0.15):over ? .white.opacity(0.09):.clear
        content.contentShape(Rectangle())
            .background(Color.primary.opacity(primary || image ? 0:fill),in:shape)
            .overlay(shape.fill(primary || image ? tint:.clear).allowsHitTesting(false))
            .overlay(shape.strokeBorder(Color.accentColor.opacity(enabled && isFocused ? 0.9:0),lineWidth:2).allowsHitTesting(false))
            .opacity(enabled ? 1:0.36)
            .animation(reduced || down ? nil:.easeOut(duration:0.10),value:fill)
            .onHover{hovered=$0 && enabled}
            .onChange(of:enabled){if !$0 {hovered=false}}
            .onChange(of:activity){if $0 == .inactive && hovered {hovered=false}}
            .onDisappear{hovered=false}
    }
}
