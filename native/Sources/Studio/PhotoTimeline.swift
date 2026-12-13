import SwiftUI

struct PhotoTimeline {
    struct Month:Identifiable {
        let id:Int
        let range:Range<Int>
        var year:Int {id/100}
        var label:String {id==0 ? "日期未知":String(year)+"年"+String(id%100)+"月"}
    }
    struct Year:Identifiable {
        let id:Int
        var months:[Month]
    }
    let months:[Month]
    let years:[Year]
    var grouped:Bool {months.count>1}
    static func month(_ date:String)->Int {
        guard date.utf8.count>=7 else {return 0}
        let bytes=Array(date.utf8.prefix(7))
        guard [45,46,47,58].contains(bytes[4]) else {return 0}
        var value=0
        for i in 0..<7 where i != 4 {
            guard bytes[i]>=48,bytes[i]<=57 else {return 0}
            value=value*10+Int(bytes[i]-48)
        }
        guard value>=10000,(1...12).contains(value%100) else {return 0}
        return value
    }
    init(_ photos:[Photo],enabled:Bool) {
        guard enabled,!photos.isEmpty else {months=[];years=[];return}
        var parts=[Month](),start=0
        var last=photos[0].date,key=Self.month(last)
        for i in photos.indices where photos[i].date != last {
            last=photos[i].date
            let next=Self.month(last)
            if next != key {
                parts.append(Month(id:key,range:start..<i))
                key=next;start=i
            }
        }
        parts.append(Month(id:key,range:start..<photos.count))
        months=parts
        var index=[Year]()
        for part in parts {
            if index.last?.id != part.year {index.append(Year(id:part.year,months:[]))}
            index[index.count-1].months.append(part)
        }
        years=index
    }
    func vertical(from i:Int,columns:Int,down:Bool)->Int {
        let width=max(1,columns)
        guard grouped,let section=months.firstIndex(where:{$0.range.contains(i)}) else {return i+(down ? width:-width)}
        let range=months[section].range
        let column=(i-range.lowerBound)%width
        if down {
            if i-column+width<range.upperBound {return min(i+width,range.upperBound-1)}
            guard section+1<months.count else {return i}
            let next=months[section+1].range
            return min(next.lowerBound+column,next.upperBound-1)
        }
        if i-width>=range.lowerBound {return i-width}
        guard section>0 else {return i}
        let previous=months[section-1].range
        let row=(previous.count-1)/width
        return min(previous.lowerBound+row*width+column,previous.upperBound-1)
    }
}

struct GalleryMonthPositions:PreferenceKey {
    static var defaultValue=[Int:CGFloat]()
    static func reduce(value:inout [Int:CGFloat],nextValue:()->[Int:CGFloat]) {
        // 同月只保留最接近顶边、且已越过阈值的行。
        for (key,y) in nextValue() where y<=30 {value[key]=max(y,value[key] ?? y)}
    }
}

struct GalleryMarker:View {
    let month:Int
    var body:some View {
        GeometryReader {g in
            Color.clear.preference(key:GalleryMonthPositions.self,value:[month:g.frame(in:.named("photoGrid")).minY])
        }
    }
}

struct GalleryHeading:View {
    let month:PhotoTimeline.Month
    let select:()->Void
    var body:some View {
        Button(action:select) {
            HStack(alignment:.firstTextBaseline,spacing:9) {
                Text(month.label).font(.system(size:17,weight:.semibold))
                Text(String(month.range.count)).font(.system(size:12)).foregroundStyle(.secondary)
            }.padding(.horizontal,5).frame(height:26).contentShape(Rectangle())
        }.buttonStyle(Quiet()).help("选择这一组相片")
            .accessibilityLabel("选择"+month.label+"的"+String(month.range.count)+"张相片")
            .padding(.leading,-5).padding(.top,month.range.lowerBound==0 ? 0:10).frame(maxWidth:.infinity,alignment:.leading)
            .background(GalleryMarker(month:month.id))
    }
}

// 滚动定位只刷新索引。缩略图选择、编辑和搜索继续使用同一个顺序。
final class TimelinePosition:ObservableObject {
    @Published var month:Int?
    func update(_ frames:[Int:CGFloat]) {
        let current=frames.filter{$0.value<=30}.max{$0.value<$1.value}
        if let key=current?.key,month != key {month=key}
    }
}
struct TimelineRail:View {
    let timeline:PhotoTimeline
    @ObservedObject var position:TimelinePosition
    let jump:(Int)->Void
    @Environment(\.accessibilityReduceMotion) private var reduced
    var body:some View {
        let active=position.month.flatMap{key in timeline.months.first{$0.id==key}} ?? timeline.months.first
        ScrollViewReader {proxy in
            ScrollView(.vertical,showsIndicators:false) {
                VStack(alignment:.leading,spacing:3) {
                    ForEach(timeline.years) {year in
                        let selected=active?.year==year.id
                        Button {
                            if let first=year.months.first {jump(first.id)}
                        } label:{
                            HStack(spacing:9) {
                                Circle().fill(selected ? Color.accentColor:Color.secondary.opacity(0.35)).frame(width:6,height:6)
                                Text(year.id==0 ? "未知":String(year.id))
                                    .font(.system(size:12,weight:.medium).monospacedDigit())
                            }.foregroundColor(selected ? .accentColor:.secondary)
                                .frame(width:62,height:26,alignment:.leading).padding(.leading,5).contentShape(Rectangle())
                        }.buttonStyle(Quiet()).id("year-\(year.id)")
                        if selected && year.months.count>1 {
                            ForEach(year.months) {m in
                                Button {jump(m.id)} label:{
                                    Text(String(m.id%100)+"月").font(.system(size:11.5))
                                        .foregroundColor(m.id==active?.id ? .accentColor:.secondary)
                                        .frame(width:47,height:22,alignment:.leading).padding(.leading,20).contentShape(Rectangle())
                                }.buttonStyle(Quiet()).accessibilityLabel(m.label)
                            }
                        }
                    }
                }.padding(.vertical,14).animation(reduced ? nil:.easeOut(duration:0.12),value:active?.year)
            }.onChange(of:active?.year){year in if let y=year {proxy.scrollTo("year-\(y)")}}
        }.frame(width:74)
    }
}

struct CameraFilter:View {
    let models:[String:Int]
    @Binding var selection:String?
    @State private var shown=false
    private func label(_ value:String?)->String {value.map{$0.isEmpty ? "机型未知":$0} ?? "全部机型"}
    var body:some View {
        Button {shown=true} label:{
            Text(selection==nil ? "机型":label(selection)).lineLimit(1).truncationMode(.middle)
                .frame(maxWidth:selection==nil ? 40:72).frame(height:26)
                .foregroundColor(selection==nil ? .primary:.accentColor)
        }.buttonStyle(Quiet()).help(label(selection))
            .popover(isPresented:$shown,arrowEdge:.bottom) {
                let keys=models.keys.sorted {a,b in
                    if a.isEmpty || b.isEmpty {return !a.isEmpty}
                    return models[a]==models[b] ? a<b:models[a,default:0]>models[b,default:0]
                }
                ScrollView {
                    VStack(spacing:1) {
                        row(nil,models.values.reduce(0,+))
                        ForEach(keys,id:\.self) {key in row(key,models[key,default:0])}
                    }.padding(7)
                }.frame(width:230,height:min(350,CGFloat(keys.count+1)*30+14))
            }
    }
    private func row(_ model:String?,_ count:Int)->some View {
        Button {selection=model;shown=false} label:{
            HStack {
                Text(label(model)).lineLimit(1).foregroundColor(selection==model ? .accentColor:.primary)
                Spacer()
                Text(String(count)).font(TypeRamp.detail.monospacedDigit()).foregroundStyle(.secondary)
            }.padding(.horizontal,9).frame(height:29).contentShape(Rectangle())
        }.buttonStyle(Quiet(selected:selection==model))
    }
}
