import SwiftUI

@main struct StudioApp:App {
    @StateObject private var store = Store()
    @AppStorage("darkEditor") private var darkEditor=false
    var body:some Scene {
        Window("LUMIX Studio",id:"studio") {
            Workspace().environmentObject(store)
                .frame(minWidth:1040,minHeight:650)
                .background(WindowChrome())
                .onAppear {
                    guard store.section == .home else {return}
                    let args=CommandLine.arguments
                    if args.contains("--show-lumix-lab") || args.contains("--show-local-presets") {
                        store.looks.tab=args.contains("--show-local-presets") ? "本地预设":"LUMIX Lab"
                        store.visit(.area(.looks))
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for:NSApplication.willTerminateNotification)){_ in DirectCamera.shared.discardGrid();store.flush()}
                .onReceive(NotificationCenter.default.publisher(for:NSWindow.willCloseNotification)){_ in store.flush()}
        }.windowStyle(.hiddenTitleBar).defaultSize(width:1330,height:845)
        .commands {
            CommandGroup(replacing:.newItem) {
                if (store.section == .home || store.section == .gallery) && !store.editing {
                    Button("新建作品…"){store.importPictures(make:true)}.keyboardShortcut("n")
                    Button("导入…"){store.importFromHome()}
                }
                if store.section == .gallery && !store.editing && store.batch==nil && !store.browsingCard && store.gallery.selected.count>1 {
                    Button("将所选相片合为多页文稿"){store.start(store.selectedPhotos)}
                }
                Button(store.browsingCard ? "导入所选相片…":"导入相片…"){if store.browsingCard {store.importCardSelection(store.selectedPhotos)} else {store.importPictures()}}.keyboardShortcut("i").disabled(store.batch != nil)
                if store.section == .gallery && !store.editing && store.batch==nil {
                    Button("定位原片…"){store.locatePhotos()}.disabled(store.readOnly || store.progress != nil)
                    Button("撤销上次定位"){store.undoLocate()}.disabled(store.readOnly || store.progress != nil)
                }
                Button("导入 LUT…"){store.importPresets(apply:store.editing)}.keyboardShortcut("i",modifiers:[.command,.shift])
                if store.section == .looks && store.looks.local && !store.library.presets.isEmpty {
                    Button(store.looks.reference==nil ? "用相片预览 LUT…":"更换预览相片…") {
                        store.chooseReference(focus:store.looks.inspected != nil)
                    }
                }
                Button("打开机内 LUT 备份…"){store.openCameraArchive()}.disabled(store.editing || store.batch != nil)
                Button("打开设计文件…"){store.openDesign()}.keyboardShortcut("o").disabled(store.batch != nil)
                Button("导出…"){
                    if let draft=store.batch {store.exportPhotos(draft.results)}
                    else if store.editing {store.showExport=true}
                    else {store.exportSelection(store.selectedPhotos)}
                }.keyboardShortcut("e").disabled(store.outputCount>0 || (store.batch==nil && !store.editing && (store.section != .gallery || store.browsingCard || store.gallery.selected.isEmpty)))
            }
            CommandGroup(replacing:.undoRedo) {
                Button("撤销"){store.history(redo:false)}.keyboardShortcut("z").disabled(!store.editing || store.past.isEmpty)
                Button("重做"){store.history(redo:true)}.keyboardShortcut("z",modifiers:[.command,.shift]).disabled(!store.editing || store.future.isEmpty)
            }
            CommandGroup(after:.toolbar) {
                if store.section == .looks && store.looks.inspected==nil && store.cameraSelection==nil {
                    Toggle(store.looks.local ? "只看本地收藏":"社区收藏",isOn:Binding(
                        get:{store.looks.showingFavorites},
                        set:{if $0 != store.looks.showingFavorites {store.looks.filterFavorites()}}))
                    if store.looks.local && !store.library.presets.isEmpty {
                        Button("整理 LUT…"){store.organizeLUTs=true}
                    }
                }
                if !store.editing && store.section == .home && store.homePreview==nil {
                    CameraViewCommands(session:store.modelSession)
                }
            }
            CommandMenu("画布") {
                Group {
                    Button("添加文字"){store.addLayer("text")}
                    Button("添加相片"){store.addLayer("image")}
                    Button("添加机背"){store.addLayer("camera")}
                    Button("添加色卡"){store.addLayer("palette")}
                    Divider()
                }.disabled(!store.editing)
                Button("复制图层"){store.duplicateLayer()}.keyboardShortcut("d").disabled(!store.editing || store.activeLayer==nil)
                Button("上移一层"){store.shiftLayer(1)}.keyboardShortcut("]",modifiers:[.command,.option]).disabled(!store.canShift(1))
                Button("下移一层"){store.shiftLayer(-1)}.keyboardShortcut("[",modifiers:[.command,.option]).disabled(!store.canShift(-1))
                Button("移除图层"){store.removeLayer()}.disabled(!store.editing || store.activeLayer==nil)
            }
            CommandMenu("工作区") {
                Button("返回"){store.navigate(forward:false)}.keyboardShortcut("[").disabled(store.batch != nil || !store.navigation.canGoBack && store.looks.inspected==nil)
                Button("前进"){store.navigate(forward:true)}.keyboardShortcut("]").disabled(store.batch != nil || !store.navigation.canGoForward)
                Divider()
                ForEach(Array(SectionID.allCases.enumerated()),id:\.offset){ i,section in
                    if section == .home {
                        Button(section.rawValue){store.visit(.area(section))}.keyboardShortcut("h",modifiers:[.command,.shift])
                    } else {
                        Button(section.rawValue){store.visit(.area(section))}
                            .keyboardShortcut(KeyEquivalent(Character(String(i>1 ? i+1:i))))
                    }
                }.disabled(store.batch != nil)
                Button("只看作品"){store.showEdits()}.keyboardShortcut("2").disabled(store.batch != nil)
                Button(store.editing ? "切换图层栏":"切换侧栏"){store.toggleSidebar()}.keyboardShortcut("\\")
                Button("专注画布"){store.toggleFocus()}.keyboardShortcut("f",modifiers:[.command,.shift]).disabled(!store.editing)
                Toggle("编辑时使用深色外观",isOn:$darkEditor)
                Button("切换检查器"){store.toggleInspector()}.keyboardShortcut("i",modifiers:[.option,.command]).disabled(!store.editing)
                Group {
                    Divider()
                    Button("放大"){store.session.zoom=min(4,store.session.zoom+0.25)}.keyboardShortcut("=").disabled(!store.editing || store.framing != nil || store.session.zoom>=4)
                    Button("缩小"){store.session.zoom=max(1,store.session.zoom-0.25)}.keyboardShortcut("-").disabled(!store.editing || store.framing != nil || store.session.zoom<=1)
                    Button("适合窗口"){store.fitCanvas()}.keyboardShortcut("0").disabled(!store.editing || store.framing != nil)
                }
            }
        }
    }
}

private struct CameraViewCommands:View {
    @ObservedObject var session:ModelSession
    var body:some View {
        if session.catalog==nil && !session.choosingScreen {
            Divider()
            Button(session.expanded ? "组合相机":"分解相机"){session.toggle()}
                .keyboardShortcut(.space,modifiers:[])
            Button(session.enlarged ? "退出特写":"查看特写"){session.toggleCloseUp()}
                .keyboardShortcut(.return,modifiers:[])
            Button("恢复视图"){session.reset()}
        }
    }
}
