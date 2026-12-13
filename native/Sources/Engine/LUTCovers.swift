import Foundation

// 预览相片与成品样片分开，后者不能再次调色。机身位置和临时文件路径都不参与关联。
struct CameraCover:Codable,Equatable {
    var local:URL?
    var photo:Photo?
}

extension ColorCube {
    var effectID:String {
        var bytes=data
        for v in [minimum,maximum] {
            for axis in 0..<3 {bytes.put(Int(v[axis].bitPattern))}
        }
        return contentHash(bytes)
    }
}

extension CameraLook {
    func coverKey(named label:String)->String {
        contentHash(Data([(effectID ?? digest),style ?? "",label].joined(separator:"\u{0}").utf8))
    }
    var coverKey:String {coverKey(named:name)}
    static func lookupName(_ name:String)->String {
        let value=name.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
        return value.hasSuffix(".cube") || value.hasSuffix(".vlt") ? (value as NSString).deletingPathExtension:value
    }
    // 格调前缀只拓宽候选范围。最终仍要匹配格调和整张色表。
    var possibleNames:Set<String> {
        let key=Self.lookupName(name)
        guard let dash=key.firstIndex(of:"-"),let tag=CameraTitle.code(String(key[..<dash])),tag>0,
              style==nil || style.flatMap(CameraTitle.code)==tag else {return [key]}
        return [key,String(key[key.index(after:dash)...])]
    }
    // 旧写入没有记录来源。只在名称唯一且格调、网格、输入域和所有颜色值核对成功时继承样片。
    func verifiedSource(in local:[Preset])->URL? {
        if let exact=local.first(where:{$0.url.stem==digest}) {return exact.url}
        let keys=possibleNames
        let candidates=local.filter{keys.contains(Self.lookupName($0.name))}
        guard candidates.count==1,let preset=candidates.first else {return nil}
        do {
            let input=try S9Upload(preset.url,name:name)
            try input.verify(colorCube(file),declared:style)
            return preset.url
        } catch {return nil}
    }
}

extension Library {
    mutating func linkCover(_ item:CameraLook,local:URL) {
        let key=item.coverKey
        var cover=cameraCovers?[key] ?? CameraCover()
        cover.local=local
        if cameraCovers==nil {cameraCovers=[:]}
        cameraCovers?[key]=cover
    }
    mutating func relabelCover(_ item:CameraLook,to label:String) {
        if let old=cameraCovers?.removeValue(forKey:item.coverKey) {
            cameraCovers?[item.coverKey(named:label)]=old
        }
    }
    mutating func setCover(_ photo:Photo?,for item:CameraLook) {
        let key=item.coverKey
        var cover=cameraCovers?[key] ?? CameraCover()
        cover.photo=photo
        if cameraCovers==nil {cameraCovers=[:]}
        cameraCovers?[key]=cover.local==nil && photo==nil ? nil:cover
    }
    func localSource(_ item:CameraLook)->Preset? {
        guard let url=cameraCovers?[item.coverKey]?.local else {return item.status == .same ? item.local:nil}
        return presets.first{$0.url==url}
    }
    func sharedPreview(_ preset:Preset)->Photo? {
        if let photo=preset.previewPhoto {return photo}
        // 已有机内自选图只有在来源唯一时才可继承，不按槽号或同名猜测。
        let photos=cameraCovers?.values.compactMap{$0.local==preset.url ? $0.photo:nil} ?? []
        return photos.count==1 ? photos.first:nil
    }
    func previewPhoto(for item:CameraLook)->Photo? {
        if let p=localSource(item) {return sharedPreview(p)}
        return cameraCovers?[item.coverKey]?.photo
    }

    mutating func setSharedPreview(_ photo:Photo?,for url:URL) {
        guard let i=presets.firstIndex(where:{$0.url==url}) else {return}
        presets[i].previewPhoto=photo
        for (key,value) in cameraCovers ?? [:] where value.local==url && value.photo != nil {
            cameraCovers?[key]?.photo=nil
        }
    }

    // 只写回筛选范围中的位置，隐藏项和引用不变。本地页按保存顺序倒序展示。
    mutating func reorderPresets(_ from:URL,to:URL,visible:[URL])->Bool {
        let scope=Set(visible)
        let indices=presets.indices.reversed().filter{scope.contains(presets[$0].url)}
        var list=indices.map{presets[$0]}
        guard list.map({$0.url})==visible,from != to,
              let a=visible.firstIndex(of:from),let b=visible.firstIndex(of:to) else {return false}
        list.insert(list.remove(at:a),at:b)
        for (index,item) in zip(indices,list) {presets[index]=item}
        return true
    }
}
