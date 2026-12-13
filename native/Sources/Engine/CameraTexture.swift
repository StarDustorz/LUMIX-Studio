import Foundation

// 可丢弃的显示缓存。每个机身每个位置只留一份 Core Image 纹理，不包含原 CUBE 或参考相片。
struct CameraTexture:Codable {
    let entry:Entry
    let digest:String
    let style:String?
    let size:Int
    let pixels:Data
    let minimum:SIMD3<Float>
    let maximum:SIMD3<Float>

    var cube:ColorCube {ColorCube(size:size,data:pixels,minimum:minimum,maximum:maximum)}
    static func load(_ url:URL)throws->CameraTexture {
        guard !url.isLink,let n=try url.resourceValues(forKeys:[.fileSizeKey]).fileSize,n<6000000 else {throw Fault.malformed}
        let bytes=try Data(contentsOf:url)
        guard bytes.count>64,contentHash(Data(bytes.dropLast(64)))==String(decoding:bytes.suffix(64),as:UTF8.self) else {throw Fault.malformed}
        let result=try PropertyListDecoder().decode(Self.self,from:Data(bytes.dropLast(64)))
        guard (2...65).contains(result.size),result.pixels.count==result.size*result.size*result.size*16 else {throw Fault.malformed}
        return result
    }
    struct Cache {
        let folder:URL
        init?(device:String?,version:String,root:URL?=nil) {
            guard let id=device,!id.isEmpty,
                  let parent=root ?? FileManager.default.urls(for:.cachesDirectory,in:.userDomainMask).first else {return nil}
            let key=contentHash(Data(("DC-S9|"+version+"|"+id).utf8))
            folder=parent.appendingPathComponent("local.lumix.studio.preview/Textures/"+key,isDirectory:true)
            do {try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])}
            catch {return nil}
        }
        func file(_ slot:Int)->URL {folder.appendingPathComponent("\(slot).lumixtexture")}
        func remove(_ slot:Int) {try? FileManager.default.removeItem(at:file(slot))}
        func read(_ entry:Entry)->CameraLook? {
            let url=file(entry.position)
            guard let texture=try? CameraTexture.load(url),texture.entry==entry else {return nil}
            rememberCube(texture.cube,at:url)
            return CameraLook(entry:entry,file:url,digest:texture.digest,grid:texture.size,style:texture.style,status:.new,local:nil,effectID:texture.cube.effectID)
        }
        func store(_ item:CameraLook) {
            guard let cube=try? colorCube(item.file) else {return}
            let texture=CameraTexture(entry:item.entry,digest:item.digest,style:item.style,size:cube.size,
                                      pixels:cube.data,minimum:cube.minimum,maximum:cube.maximum)
            let encoder=PropertyListEncoder()
            encoder.outputFormat = .binary
            guard var output=try? encoder.encode(texture) else {return}
            output.append(Data(contentHash(output).utf8))
            try? output.write(to:file(item.id),options:.atomic)
        }
    }
}
