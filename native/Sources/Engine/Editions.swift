import Foundation

// 版式是可编辑的图文对象。特殊效果随各自的对象存档，换片或套 LUT 后重新渲染。
enum PrintFinish:String,Codable {
    case halo, floatPrint, spine, ghost, crossTitle, moon, dusk, back, vertical, cinema
}

extension Layout {
    static let editions=["色晕","折页","重影","月窗","三幕","回放","底片档案","见微","扉页","暮映"].map {
        Layout(name:$0,category:"摄影排版",landscape:[],portrait:[])
    }
    func editionSheet(_ photo:Photo,_ source:Int,_ caption:String,custom:String?=nil)->Sheet {
        let ratio=Double(photo.height)/Double(max(1,photo.width))
        let w=1440.0
        let tall=ratio>1.14
        let title=custom ?? (caption.isEmpty ? photo.model:caption)
        let model=title==photo.model ? "":photo.model
        let date=String(photo.date.prefix(10))
        let meta=[model,photo.exposure].filter{!$0.isEmpty}.joined(separator:"      ")
        var sheet=Sheet(w:w,h:1800)
        func image(_ x:Double,_ y:Double,_ width:Double,_ height:Double,_ effect:PrintFinish?=nil,
                   zoom:Double=1,xPan:Double=0,yPan:Double=0) {
            sheet.items.append(Element(role:"image",x:x,y:y,w:width,h:height,source:source,
                                       crop:zoom,finish:effect,panX:xPan,panY:yPan))
        }
        func line(_ slot:String,_ text:String,_ font:PrintFace,_ size:Double,_ x:Double,_ y:Double,_ width:Double,
                  _ ink:String,_ align:String="left",tracking:Double=0,finish:PrintFinish?=nil,
                  height:Double?=nil,turn:Double=0) {
            guard !text.isEmpty || slot=="title" else {return}
            let glyphs=text.reduce(0.0){$0+($1.isASCII ? 0.56:1.08)}
            let fitted=finish == .vertical ? size:min(size,(width-tracking*Double(text.count))/max(1,glyphs))
            sheet.items.append(Element(role:"text",x:x,y:y,w:width,h:height ?? size*1.38,font:font.rawValue,ink:ink,
                align:align,size:max(12,fitted),tracking:tracking,turn:turn,lines:1,value:text,source:source,textSlot:slot,finish:finish))
        }
        func inscription(x:Double,top:Double,length:Double,ink:String) {
            line("title",title,.wenKai,76,x-51,top,102,ink,"center",finish:.vertical,height:length)
        }
        switch name {
        case "色晕":
            let width=tall ? 923.0:1096.0
            let height=width*max(0.45,min(1.85,ratio))
            let top=295.0
            sheet.h=height+top+162
            image(0,0,w,sheet.h,.halo)
            image((w-width)/2,top,width,height,.floatPrint)
            line("title",title,.xiaoWei,123,78,69,1284,"FFFDF4","center",tracking:2.4)
            line("meta",meta,.condensed,29,65,sheet.h-104,1310,"FFFCF4","center",tracking:1.65)
            line("date",date,.cursive,36,(w+width)/2+48-height/2,top+height/2-25,height,"FBF8EE","center",tracking:1.7,turn:90)
        case "折页":
            sheet.h=tall ? 1950:1200
            image(0,0,w,sheet.h,.spine)
            inscription(x:1286,top:96,length:sheet.h-390,ink:"242522")
            line("date",date,.condensed,26,1188,sheet.h-130,196,"37342F","center",tracking:1)
        case "重影":
            let width=1128.0
            let height=width*max(0.47,min(ratio,1.63))
            let top=tall ? 548.0:425.0
            sheet.h=top+height+115
            image(0,0,w,sheet.h,.ghost,zoom:1.52,xPan:0.33,yPan:0.31)
            image(w-width,top,width,height)
            line("title",title,.garamond,186,77,top-134,1280,"20211E",tracking:-0.3,finish:.crossTitle,height:268)
            line("date",date,.cursive,44,87,60,610,"373934",tracking:0.2)
            line("meta",meta,.condensed,27,320,sheet.h-77,1055,"292C28","right",tracking:1.2)
        case "月窗":
            sheet.h=1680;sheet.paper="F4F0E5"
            image(84,158,1154,1154,.moon)
            inscription(x:1308,top:135,length:1056,ink:"39342B")
            line("model",model,.garamond,49,90,1420,845,"382F26",tracking:1.2)
            line("date",date,.cursive,40,945,1426,400,"8C4538","right")
            line("facts",photo.exposure,.condensed,25,94,1513,1230,"565047",tracking:1.5)
        case "三幕":
            sheet.h=1872;sheet.paper="111211"
            let gap=15.0
            image(42,42,1356,394,.cinema,zoom:1.55,xPan:0.5,yPan:0.74)
            image(42,436+gap,1356,756)
            image(42,1207+gap,1356,394,.cinema,zoom:1.68,xPan:-0.58,yPan:-0.7)
            line("title",title,.cursive,82,55,1676,718,"EAE7DE")
            line("date",date,.condensed,31,780,1687,601,"EAE7DE","right",tracking:1.35)
            line("facts",photo.exposure,.condensed,26,736,1750,645,"BCB9B0","right",tracking:1.2)
        case "底片档案":
            // 原幅与实机回放成对陈列，图注基线独立于画幅。
            let height=1300*min(1.78,max(0.48,ratio))
            let top=height+104
            sheet.h=top+304;sheet.paper="F5F4F0"
            image(70,70,1300,height)
            line("title",title,.xiaoWei,83,68,top+20,886,"222320",tracking:1)
            line("meta",meta,.condensed,29,72,top+151,895,"3E4141",tracking:1.1)
            line("date",date,.garamond,32,72,top+203,485,"5D605C",tracking:1.45)
            sheet.items.append(Element(role:"device",x:991,y:top-3,w:389,h:253,source:source,finish:.back))
        case "见微":
            sheet.h=tall ? 1740:1230;sheet.paper="ECEAE2"
            let length=sheet.h-120
            image(60,60,896,length)
            image(982,60,398,398,zoom:2.45,xPan:-0.34,yPan:0.32)
            image(982,476,398,234,zoom:1.9,xPan:0.63,yPan:-0.52)
            sheet.items.append(Element(role:"spectrum",x:982,y:728,w:398,h:13,source:source))
            line("title",title,.wenKai,76,981,sheet.h-348,397,"333430",tracking:1)
            line("model",model,.garamond,36,984,sheet.h-207,394,"262620")
            line("date",date,.cursive,30,984,sheet.h-148,394,"784233")
            line("facts",photo.exposure,.condensed,22,984,sheet.h-86,394,"363732")
        case "扉页":
            sheet.h=tall ? 2000:1490;sheet.paper="F8F6EE"
            let offset=tall ? 344.0:264.0
            image(offset,0,w-offset,sheet.h-359)
            inscription(x:offset*0.5,top:102,length:sheet.h-584,ink:"383834")
            line("date",date,.cursive,66,offset,sheet.h-287,923,"84392E",tracking:1.5)
            line("meta",meta,.condensed,27,offset,sheet.h-146,w-offset-81,"434437",tracking:1.7)
        case "暮映":
            sheet.h=tall ? 1830:1040;sheet.paper="161717"
            image(0,0,w,sheet.h,.dusk,zoom:1.32)
            let split=tall ? 624.0:536.0
            image(split,55,w-split-55,sheet.h-110)
            line("title",title,.garamond,108,56,sheet.h*0.46-65,split-112,"FFF6E6","center")
            line("date",date,.cursive,39,58,sheet.h*0.46+94,split-116,"F4D8B4","center",tracking:1.3)
            line("model",model,.condensed,27,48,sheet.h-173,split-96,"F8F0E2","center",tracking:1.8)
            line("facts",photo.exposure,.condensed,22,48,sheet.h-115,split-96,"E1DACC","center",tracking:1)
        default:
            sheet.h=tall ? 1800:1320
            image(0,0,w,sheet.h,.dusk)
            let center=sheet.h*0.58
            sheet.items.append(Element(role:"device",x:236,y:center-320,w:968,h:640,source:source,finish:.back))
            line("title",title,.cursive,111,87,65,1266,"FFFDF3","center",tracking:0.5)
            line("meta",meta,.condensed,30,90,sheet.h-117,1260,"F9F7F0","center",tracking:1.5)
        }
        sheet.editionCaption=caption.isEmpty ? photo.model:caption
        return sheet
    }
}

extension Sheet {
    var titleIndex:Int? {
        guard editionCaption != nil else {return nil}
        return items.firstIndex{$0.textSlot=="title" && $0.hidden != true}
    }
    var customTitle:String? {
        guard let index=titleIndex,let value=items[index].value,value != editionCaption else {return nil}
        return value
    }
}
