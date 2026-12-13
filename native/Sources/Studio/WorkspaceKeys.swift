import SwiftUI

// 只接收工作窗口内的按键，给系统文本编辑、滑杆、对话框保留事件。
struct WorkspaceKeys:NSViewRepresentable {
    let store:Store
    func makeNSView(context:Context)->NSView {
        let view=NSView()
        context.coordinator.monitor=NSEvent.addLocalMonitorForEvents(matching:[.keyDown,.keyUp]) { [weak view,weak store] event in
            if event.type == .keyUp {
                if event.keyCode==49,store?.session.held==true {store?.session.held=false;return nil}
                if event.keyCode==49,store?.spaceHeld==true {store?.spaceHeld=false;return nil}
                return event
            }
            guard let window=view?.window,window === event.window,window.isKeyWindow,window.attachedSheet==nil,
                  NSApp.modalWindow==nil, let store=store, !store.showExport, store.error==nil,
                  !(window.firstResponder is NSTextView),!(window.firstResponder is NSControl) else {return event}
            if event.isARepeat && [1,36,49,53,76].contains(event.keyCode) {return nil}
            return store.handleKey(event.keyCode,flags:event.modifierFlags) ? nil:event
        }
        return view
    }
    func updateNSView(_ view:NSView,context:Context) {}
    func makeCoordinator()->Coordinator { Coordinator() }
    final class Coordinator {
        var monitor:Any?
        deinit { if let monitor=monitor {NSEvent.removeMonitor(monitor)} }
    }
}

extension Store {
    func handleKey(_ code:UInt16,flags:NSEvent.ModifierFlags)->Bool {
        let mods=flags.intersection([.command,.shift,.control,.option])
        if editing && (mods.isEmpty || mods == .shift) {
            if framing==nil {
                if code==49 {
                    if mods == .shift {spaceHeld=true} else {session.held=true}
                    return true
                }
                if code==1 {session.compare.toggle();return true}
                if let draft=batch,activeLayer==nil && !session.focusMode {
                    switch code {
                    case 53:
                        if session.compare {session.compare=false} else {batch=nil}
                    case 123,126:selectShot(draft.index-1)
                    case 124,125:selectShot(draft.index+1)
                    default:return false
                    }
                    return true
                }
            }
        }
        if !editing && section == .gallery, mods == .command,code==0 {
            gallery.selectAll(galleryResults.urls)
            return true
        }
        guard mods.isEmpty || mods == .shift else {return false}
        if !editing && section == .camera,let source=cameraSource {
            switch code {
            case 53:cameraSource=nil
            case 123,124:guard source.initial != nil else {return false};stepCameraLUT(code==123 ? -1:1)
            default:return false
            }
            return true
        }
        if !editing && section == .home,let url=homePreview {
            switch code {
            case 49,53:homePreview=nil
            case 123,126:moveHomePreview(-1)
            case 124,125:moveHomePreview(1)
            case 36,76:
                if let photo=homePhotos.first(where:{$0.url==url}) {editPhotos([photo],original:reviewOriginal)}
            default:return false
            }
            return true
        }
        if !editing && section == .home {
            if modelSession.catalog != nil {return modelSession.catalogKey(code)}
            switch code {
            case 49:modelSession.toggle()
            case 36,76:modelSession.toggleCloseUp()
            case 3:if modelSession.pose.unit != .lens {modelSession.flip()}
            case 53:modelSession.goBack()
            case 123,124,125,126:
                modelSession.takeControl()
                var next=modelSession.pose
                let amount:CGFloat = mods == .shift ? 30:10
                if code==123 || code==124 {next.azimuth+=code==123 ? -amount:amount}
                else {next.elevation=min(90,max(-90,next.elevation+(code==125 ? amount:-amount)))}
                modelSession.change(next,animated:false)
            default:return false
            }
            return true
        }
        if !editing && section == .gallery {
            guard !galleryLibrary.sources.isEmpty else {return false}
            switch code {
            case 53:
                if gallery.preview {gallery.preview=false} else {gallery.clear()}
            case 49:
                if gallery.cursor==nil,let photo=photos.first {selectPhoto(photo)}
                if gallery.cursor != nil {gallery.preview.toggle()}
            case 36,76:
                guard !gallery.selected.isEmpty else {return false}
                if browsingCard {importCardSelection(selectedPhotos)}
                else {editPhotos(selectedPhotos,original:reviewOriginal,page:reviewPage)}
            case 123...126:
                let step=gallery.preview ? 1:gallery.columns
                let order=gallery.preview && gallery.selected.count>1 ? gallery.selected:galleryResults.urls
                var delta=[123:-1,124:1,125:step,126:-step][code]!
                if !gallery.preview,code>=125,let url=gallery.cursor,let i=galleryResults.index[url] {
                    delta=galleryResults.timeline.vertical(from:i,columns:step,down:code==125)-i
                }
                gallery.move(delta,in:order,extend:mods == .shift && !gallery.preview)
            case 3:
                guard !browsingCard else {return false}
                let input=gallery.preview ? photos.filter{$0.url==gallery.cursor}:selectedPhotos
                guard !input.isEmpty else {return false}
                setStars(input,!input.allSatisfy(\.favorite))
            default: return false
            }
            return true
        }
        if section == .looks,cameraSelection != nil {
            if code==53 && !DirectCamera.shared.writing {endCameraSelection();return true}
            return false
        }
        if section == .looks,let item=looks.inspected {
            switch code {
            case 53:
                if looks.compare {looks.compare=false} else {looks.closeDetail()}
            case 123:looks.step(-1)
            case 124:looks.step(1)
            case 49:
                if item.preset != nil && looks.reference != nil {looks.compare.toggle();return true}
                guard item.entry?.original != nil else {return false}
                looks.comparing.toggle()
            default:return false
            }
            return true
        }
        if section == .looks && looks.tab=="本地预设" {
            switch code {
            case 36,76:
                guard visiblePresets.contains(where:{$0.id==looks.selection}) else {return false}
                inspectSelectedPreset()
            case 123,124,125,126:changePreset(code==125 || code==124 ? 1:-1)
            case 49:
                guard looks.selection != nil else {return false}
                inspectSelectedPreset()
                if looks.reference != nil && looks.inspected != nil {looks.compare=true}
            case 53:
                if looks.compare {looks.compare=false}
                else if looks.reference != nil {clearReference()}
                else {looks.selection=nil}
            default:return false
            }
            return true
        }
        guard editing else {return false}
        if framing != nil {
            if code==53 || code==36 || code==76 {framing=nil;return true}
            return false
        }
        if code==53 {
            if session.focusMode {toggleFocus()}
            else if activeLayer != nil {activeLayer=nil}
            else if session.compare {session.compare=false}
            else {return false}
            return true
        }
        if (code==123 || code==124),activeLayer==nil,let project=current,project.pages.count>1 {
            stepPage(code==123 ? -1:1)
            return true
        }
        guard !session.focusMode else {return false}
        if code==51 && canShift(0) {removeLayer();return true}
        guard (123...126).contains(code),let i=activeLayer,let p=current,
              p.page.items.indices.contains(i), p.page.items[i].hidden != true else {return false}
        let amount=mods == .shift ? 10.0:1.0
        edit(group:"nudge-\(i)") { project in
            project.page.items[i].x += code==123 ? -amount : code==124 ? amount:0
            project.page.items[i].y += code==126 ? -amount : code==125 ? amount:0
        }
        return true
    }
}
