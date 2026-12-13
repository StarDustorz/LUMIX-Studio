import SwiftUI

struct SelectionStrip:View {
    @EnvironmentObject private var store:Store
    let draft:PhotoSession
    var body:some View {
        ScrollViewReader {proxy in
            GeometryReader {geo in
                ScrollView(.horizontal,showsIndicators:false) {
                    LazyHStack(spacing:6) {
                        ForEach(draft.results.indices,id:\.self) {i in
                            Button {store.selectShot(i)} label:{
                                RenderPreview(project:store.cameraProof(for:draft.results[i]),limit:180,miniature:true)
                                    .frame(width:62,height:46).padding(3)
                                    .overlay(RoundedRectangle(cornerRadius:5).strokeBorder(i==draft.index ? Color.accentColor:.clear,lineWidth:1.7))
                                    .contentShape(Rectangle())
                            }.buttonStyle(Quiet()).id(i).help(draft.results[i].name)
                        }
                    }.padding(.horizontal,16).frame(minWidth:geo.size.width)
                }
            }.frame(height:56).onAppear{proxy.scrollTo(draft.index,anchor:.center)}
                .onChange(of:draft.index){proxy.scrollTo($0,anchor:.center)}
        }.padding(.bottom,14)
    }
}

struct LocalLUTGrid:View {
    @EnvironmentObject private var store:Store
    let p:Project
    let n:Int
    @State private var search=""
    private var grade:Grade {p.grades[n]}
    private var presets:[Preset] {
        let query=search.trimmingCharacters(in:.whitespacesAndNewlines)
        let all=store.localPresets
        guard all.count>10,!query.isEmpty else {return all}
        let sources=store.localSources
        return all.filter{$0.matchesSearch(query,source:sources[$0.url])}
    }
    private var hasEffect:Bool {
        if let draft=store.batch {return draft.results.contains{$0.grades[0] != Grade()}}
        return grade != Grade()
    }
    var body:some View {
        VStack(spacing:0) {
            HStack(spacing:10) {
                Text("本地 LUT").font(TypeRamp.section).fixedSize()
                Spacer(minLength:0)
                if store.library.presets.count>10 {
                    SearchBox(prompt:"搜索",text:$search).frame(maxWidth:144)
                }
                if hasEffect {
                    Button("移除"){store.applyLUT(nil)}.buttonStyle(Quiet()).fixedSize()
                        .accessibilityLabel("移除 LUT")
                }
            }.frame(height:50).padding(.horizontal,16)
            ScrollViewReader {proxy in
                ScrollView {
                    LazyVGrid(columns:[GridItem(.flexible(),spacing:12),GridItem(.flexible())],spacing:14) {
                        ForEach(presets) {preset in swatch(preset).id(preset.id)}
                    }.padding(.horizontal,16).padding(.bottom,12)
                    if presets.isEmpty && !search.isEmpty {
                        Text("没有匹配的 LUT").font(TypeRamp.control).foregroundStyle(.secondary).padding(.top,12)
                    }
                }.accessibilityIdentifier("editor.localLUTs")
                .onAppear {if let current=grade.lut {proxy.scrollTo(current,anchor:.center)}}
                .onChange(of:search){_ in if let first=presets.first {proxy.scrollTo(first.id,anchor:.top)}}
            }
        }
    }
    private func swatch(_ preset:Preset)->some View {
        let active=grade.lut==preset.url
        var sample=grade
        sample.look=preset.name;sample.lut=preset.url
        return Button {
            store.applyLUT(preset)
        } label:{
            VStack(spacing:6) {
                Color.clear.aspectRatio(1.5,contentMode:.fit)
                    .overlay {Thumbnail(photo:p.photos[n],grade:sample,limit:340)}
                    .clipShape(RoundedRectangle(cornerRadius:5))
                    .overlay(RoundedRectangle(cornerRadius:6).strokeBorder(active ? Color.accentColor:.clear,lineWidth:1.7))
                Text(preset.name).font(TypeRamp.detail).foregroundColor(active ? .accentColor:.primary)
                    .lineLimit(2).multilineTextAlignment(.center).fixedSize(horizontal:false,vertical:true)
                    .frame(maxWidth:.infinity)
            }.contentShape(Rectangle())
        }.buttonStyle(Quiet()).help(preset.name)
            .accessibilityIdentifier("editor.lut."+preset.name)
            .accessibilityAddTraits(active ? .isSelected:[])
            .contextMenu {
                if p.photos.count>1 {
                    Button("应用到所有相片"){store.applyLUT(preset,allPages:true)}
                }
            }
    }
}

struct Comparison:View {
    @EnvironmentObject var store:Store
    let project:Project
    let limit:Int
    var body:some View {
        GeometryReader {geo in
            let w=geo.size.width
            let x=w*store.session.split
            RenderPreview(project:project,limit:limit,original:true)
                .frame(width:w,height:geo.size.height)
                .mask(alignment:.leading){Rectangle().frame(width:store.session.held ? w:x)}
                .allowsHitTesting(false)
            if !store.session.held {
                Rectangle().fill(.white).frame(width:1.5)
                    .overlay {
                        Image(systemName:"chevron.left.chevron.right").font(.system(size:11,weight:.medium))
                            .foregroundColor(.black).frame(width:29,height:29).background(.white,in:Circle())
                    }.shadow(color:.black.opacity(0.35),radius:2).position(x:x,y:geo.size.height/2)
                Color.clear.contentShape(Rectangle()).overlay(CursorArea(.resizeLeftRight))
                    .gesture(DragGesture(minimumDistance:0).onChanged{v in
                        store.session.split=max(0,min(1,v.location.x/max(1,w)))
                    })
            }
        }.clipped()
    }
}

struct FaceChoices:View {
    let selected:String?
    let action:(PrintFace)->Void
    var body:some View {
        LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:6),count:2),spacing:3) {
            ForEach(PrintFace.allCases) {face in
                Button {action(face)} label:{
                    Text(face.name).font(Font(face.face(14))).lineLimit(1).minimumScaleFactor(0.8)
                        .padding(.horizontal,6).frame(maxWidth:.infinity,minHeight:30,alignment:.leading).contentShape(Rectangle())
                }.buttonStyle(Quiet(selected:selected==face.rawValue)).help(face.name)
            }
        }
    }
}
