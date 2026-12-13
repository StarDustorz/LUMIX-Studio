import SwiftUI

struct Adjustment:View {
    @EnvironmentObject private var store:Store
    let title:String
    @Binding var value:Double
    let range:ClosedRange<Double>
    var reset:Double
    @State private var entered=""
    @State private var dirty=false
    @FocusState private var editing:Bool
    @State private var dragging=false
    @State private var over=false
    private var ratio:Double {min(1,max(0,(value-range.lowerBound)/(range.upperBound-range.lowerBound)))}
    private var neutral:Double {(reset-range.lowerBound)/(range.upperBound-range.lowerBound)}
    @State private var overField=false
    private func change(_ newValue:Double) {
        guard newValue.isFinite else {return}
        let bounded=min(range.upperBound,max(range.lowerBound,newValue))
        value=(bounded*100).rounded()/100
    }
    var body:some View {
        VStack(spacing:4) {
            HStack {
                Text(title).font(TypeRamp.control)
                    .onTapGesture(count:2) {change(reset)}.help("双击恢复默认值")
                Spacer()
                if abs(value-reset)>0.0001 {
                    Button {store.endGesture();change(reset);store.endGesture()} label:{
                        Image(systemName:"arrow.counterclockwise").font(.system(size:11)).frame(width:21,height:21)
                    }.buttonStyle(Quiet()).foregroundStyle(.secondary).help("重置"+title)
                }
                TextField(title,text:Binding(get:{editing ? entered:String(format:"%.2f",value)},set:{entered=$0;dirty=true}))
                    .textFieldStyle(.plain).multilineTextAlignment(.trailing).font(TypeRamp.reading)
                    .focused($editing).frame(width:54,height:22).padding(.horizontal,6)
                    .background(Color.primary.opacity(editing || overField ? 0.065:0),in:RoundedRectangle(cornerRadius:5))
                    .onHover {overField=$0}
                    .overlay(RoundedRectangle(cornerRadius:5).strokeBorder(editing ? Color.accentColor:.clear))
                    .onChange(of:editing){active in
                        if active {dirty=false;entered=String(format:"%.2f",value)}
                        else if dirty,!dragging,let number=Double(entered.replacingOccurrences(of:",",with:".")),number != value {change(number)}
                    }.onSubmit{editing=false}.onExitCommand{dirty=false;editing=false}
                    .onMoveCommand {direction in
                        guard direction == .up || direction == .down else {return}
                        let step=(NSEvent.modifierFlags.contains(.shift) ? 10.0:1.0)*(range.upperBound-range.lowerBound>10 ? 1:0.01)
                        let raw=(Double(entered.replacingOccurrences(of:",",with:".")) ?? value)+(direction == .up ? step:-step)
                        change(raw)
                        entered=String(format:"%.2f",max(range.lowerBound,min(range.upperBound,raw)))
                        dirty=false
                    }
            }
            GeometryReader {geo in
                let span=max(1,geo.size.width-12)
                ZStack(alignment:.leading) {
                    Capsule().fill(Color.primary.opacity(0.21)).frame(height:3)
                    Capsule().fill(Color.primary.opacity(0.46))
                        .frame(width:span*abs(ratio-neutral),height:3)
                        .offset(x:6+span*min(neutral,ratio))
                    if neutral>0 && neutral<1 {
                        Rectangle().fill(.secondary).frame(width:1,height:10).offset(x:5.5+span*neutral)
                    }
                    Circle().fill(Color.white)
                        .overlay(Circle().strokeBorder(Color.black.opacity(dragging || over ? 0.42:0.18),lineWidth:0.75))
                        .frame(width:12,height:12).shadow(color:.black.opacity(0.29),radius:1.6,y:0.5)
                        .offset(x:span*ratio)
                }.frame(height:geo.size.height).contentShape(Rectangle())
                    .onHover{over=$0}
                    .gesture(DragGesture(minimumDistance:0).onChanged {v in
                        if !dragging {editing=false;store.endGesture();dragging=true;store.cropping=true}
                        change(range.lowerBound+(v.location.x-6)/span*(range.upperBound-range.lowerBound))
                    }.onEnded {_ in finish()})
            }.frame(height:19)
                .accessibilityElement(children:.ignore).accessibilityLabel(title)
                .accessibilityValue(String(format:"%.2f",value))
                .accessibilityAdjustableAction {direction in
                    let step=(range.upperBound-range.lowerBound)/100
                    change(value+(direction == .increment ? step:-step))
                }
        }.onDisappear {if dragging {finish()}}
    }
    private func finish() {dragging=false;store.cropping=false;store.endGesture()}
}
