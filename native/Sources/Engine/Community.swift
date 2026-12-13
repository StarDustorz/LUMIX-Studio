import Foundation

struct CommunityEntry:Codable,Identifiable,Equatable {
    var id:String
    var name:String
    var author:String
    var image:URL?
    var zip:URL?
    var page:URL?
    var downloads:Int?
    var original:URL?
    var avatar:URL?
    var overview:String?
    var style:String?
    var grids:[Int]?
    var topic:String?
    var files:[URL]?

    var source:String { zip==nil ? "LUMIX Lab":"松影俱乐部" }
    // 俱乐部的下载链接每次都含新的签名，只有资源路径稳定。
    var key:String {
        guard zip != nil,let range=id.range(of:"/uploadfiles/") else {return id}
        return String(id[range.lowerBound...])
    }
    var subtitle:String? {
        if let count=downloads {return count.formatted()+" 次下载"}
        return topic
    }
}
enum Community {
    static let base = "https://lumix-base.jpn.panasonic.com"
    static let categories = ["25 周年专属","人像","户外","室内"]
    static func request(_ endpoint:String,_ params:[String:Any]) throws -> URLRequest {
        var r = URLRequest(url:URL(string:base+"/lutapi/v2/community/"+endpoint)!,timeoutInterval:25)
        r.httpMethod="POST"
        r.httpBody = try JSONSerialization.data(withJSONObject:params)
        r.setValue("111",forHTTPHeaderField:"lutapp-api-key")
        r.setValue("application/json",forHTTPHeaderField:"Content-Type")
        r.setValue(endpoint.hasSuffix("download") ? "application/zip":"application/json",forHTTPHeaderField:"Accept")
        r.setValue("LUMIXLab/3.1.0",forHTTPHeaderField:"User-Agent")
        return r
    }
    static func fetch(_ request:URLRequest) async throws -> Data {
        let (data,response)=try await URLSession.shared.data(for:request)
        guard let http=response as? HTTPURLResponse,(200...299).contains(http.statusCode),!data.isEmpty else {
            throw failure("社区暂时无法访问，请稍后重试。")
        }
        return data
    }
    static func lab(top:Bool,offset:Int) async throws -> [CommunityEntry] {
        let params:[String:Any] = top ? ["language":"zh-CN","limit":24] :
            ["language":"zh-CN","limit":"30","offset":String(offset),"order":["key":"created","order":"desc"]]
        let data = try await fetch(request(top ? "luts/top":"luts/filter",params))
        return try parseLab(data,top:top)
    }
    static func parseLab(_ data:Data,top:Bool) throws -> [CommunityEntry] {
        guard let json=try JSONSerialization.jsonObject(with:data) as? [String:Any],
              let rows=json[top ? "top":"filter"] as? [[String:Any]] else { throw failure("无法识别 LUMIX Lab 返回的列表") }
        return rows.compactMap(labEntry)
    }
    private static func labEntry(_ row:[String:Any])->CommunityEntry? {
        guard let code=row["code"] as? String,let title=row["title"] as? String else {return nil}
        let creator=row["creator"] as? [String:Any]
        let preview=row["thumbnail"] as? [String:Any]
        func image(_ raw:Any?)->URL? {
            guard let path=raw as? String,!path.isEmpty,
                  let url=URL(string:path,relativeTo:URL(string:base))?.absoluteURL,url.scheme=="https" else {return nil}
            return url
        }
        func text(_ key:String)->String? {
            guard let value=(row[key] as? String)?.trimmingCharacters(in:.whitespacesAndNewlines),!value.isEmpty else {return nil}
            return value
        }
        let files=row["file"] as? [String:Any]
        let grids=[17,33].filter {!(files?["grid\($0)"] as? String ?? "").isEmpty}
        return CommunityEntry(id:code,name:title,author:creator?["name"] as? String ?? "",
            image:image(preview?["path"]),downloads:row["download_number"] as? Int ?? text("download_number").flatMap(Int.init),
            original:image(preview?["path_original"]),avatar:image((creator?["icon"] as? [String:Any])?["path"]),
            overview:text("overview"),style:text("photo_style"),grids:grids.isEmpty ? nil:grids)
    }
    static func parseDetail(_ data:Data,for entry:CommunityEntry)throws->CommunityEntry {
        guard let row=try JSONSerialization.jsonObject(with:data) as? [String:Any],
              var result=labEntry(row),result.id==entry.id else {throw failure("未能读取这款 LUT 的详情")}
        result.files=entry.files
        result.image=result.image ?? entry.image
        result.original=result.original ?? entry.original
        result.avatar=result.avatar ?? entry.avatar
        result.downloads=result.downloads ?? entry.downloads
        if result.author.isEmpty {result.author=entry.author}
        return result
    }
    static func detail(_ entry:CommunityEntry) async throws -> CommunityEntry {
        if entry.zip != nil {
            if entry.topic != nil {return entry}
            return try await refreshedSong(entry)
        }
        let data=try await fetch(request("lut",["language":"zh-CN","code":entry.id]))
        return try parseDetail(data,for:entry)
    }
    private static let categoryIDs=["113","32","33","34"]
    private static func category(_ url:URL)->Int? {
        guard let id=URLComponents(url:url,resolvingAgainstBaseURL:false)?.queryItems?.first(where:{$0.name=="lcid"})?.value else {return nil}
        return categoryIDs.firstIndex(of:id)
    }
    private static func refreshedSong(_ entry:CommunityEntry) async throws ->CommunityEntry {
        guard let page=entry.page,let i=category(page) else {return entry}
        guard var current=try await song(i).first(where:{$0.key==entry.key}) else {throw failure("这款 LUT 已不在原专题中")}
        current.files=entry.files
        return current
    }
    static func song(_ index:Int) async throws -> [CommunityEntry] {
        let address = URL(string:"https://www.panasonicshuma.cn/RealtimeLUTLibrary/list.aspx?lcid="+categoryIDs[index])!
        let html=String(decoding:try await fetch(URLRequest(url:address,timeoutInterval:25)),as:UTF8.self)
        return try parseSong(html,address:address)
    }
    private static func resolve(_ text: String, from address:URL) -> URL? {
        let raw=text.replacingOccurrences(of:"&amp;",with:"&")
        let encoded=raw.addingPercentEncoding(withAllowedCharacters:CharacterSet.urlQueryAllowed.union(CharacterSet(charactersIn:"%"))) ?? raw
        guard let result=URL(string:encoded,relativeTo:address)?.absoluteURL,result.scheme=="https" else {return nil}
        return result
    }
    static func parseSong(_ html:String,address:URL) throws -> [CommunityEntry] {
        let blocks = try NSRegularExpression(pattern:#"<li[^>]*data-small="([^"]+)"[^>]*>(.*?)</li>"#,options:[.caseInsensitive,.dotMatchesLineSeparators])
        func match(_ pattern:String,_ text:String)->String? {
            guard let regex=try? NSRegularExpression(pattern:pattern,options:[.caseInsensitive,.dotMatchesLineSeparators]),
                  let m=regex.firstMatch(in:text,range:NSRange(text.startIndex...,in:text)),let range=Range(m.range(at:1),in:text) else {return nil}
            return String(text[range])
        }
        let rows:[CommunityEntry] = blocks.matches(in:html,range:NSRange(html.startIndex...,in:html)).compactMap { m in
            guard let r=Range(m.range(at:2),in:html),let sr=Range(m.range(at:1),in:html) else {return nil}
            let block=String(html[r])
            guard let raw=match(#"href="(https://oss\.panasonicshuma\.cn/[^"]+\.zip)""#,block),
                  let link=resolve(raw,from:address),link.host=="oss.panasonicshuma.cn" else{return nil}
            func clean(_ text:String)->String {
                text.replacingOccurrences(of:"<[^>]+>",with:"",options:.regularExpression)
                    .replacingOccurrences(of:"&nbsp;",with:" ").replacingOccurrences(of:"&amp;",with:"&")
                    .replacingOccurrences(of:"&quot;",with:"\"").trimmingCharacters(in:.whitespacesAndNewlines)
            }
            let heading=clean(match(#"<h2[^>]*>(.*?)</h2>"#,block) ?? "")
                .replacingOccurrences(of:#"(?i)^by\s*"#,with:"",options:.regularExpression)
            let separated=heading.range(of:#"^[A-Za-z]+(?: [A-Za-z]+)+\s+(?=\p{Han})"#,options:.regularExpression)
            let cut=separated.map {heading.index(before:$0.upperBound)..<$0.upperBound} ??
                heading.rangeOfCharacter(from:.whitespaces) ?? heading.range(of:"-")
            let author=cut.map{clean(String(heading[..<$0.lowerBound]))} ?? heading
            let name=cut.map{clean(String(heading[$0.upperBound...]))} ?? link.stem
            let summary=clean(match(#"<p[^>]*>(.*?)</p>"#,block) ?? "")
            let thumb=match(#"background-image:\s*url\('([^']+)'\)"#,block) ?? String(html[sr])
            var entry=CommunityEntry(id:link.path,name:name.isEmpty ? link.stem:name,author:author,image:resolve(thumb,from:address),zip:link,page:address,
                                  overview:summary.isEmpty ? nil:summary,topic:category(address).map{categories[$0]})
            entry.id=entry.key
            return entry
        }
        if rows.isEmpty { throw failure("松影俱乐部没有返回可用的预设。") }
        var seen=Set<String>()
        return rows.filter {seen.insert($0.key).inserted}
    }
    struct Download {
        var presets=[Preset]()
        var warnings=[String]()
        var communityStyle:String?
        var missingStyle=[Preset]()
    }
    static func download(_ entry:CommunityEntry,files:LibraryFiles) async throws -> Download {
        var request:URLRequest
        if entry.zip != nil {
            let current=try await refreshedSong(entry)
            guard let zip=current.zip,zip.host=="oss.panasonicshuma.cn",zip.scheme=="https" else {throw failure("下载地址无效")}
            request=URLRequest(url:zip)
            request.setValue(entry.page?.absoluteString,forHTTPHeaderField:"Referer")
        } else { request=try self.request("luts/download",["code":entry.id,"key":entry.grids==[17] ? "grid17":"grid33"]) }
        var result=try install(try await fetch(request),entry:entry,files:files)
        // 列表常常没有 photo_style。只在缺少文件声明时补详情，网络失败仍保留已下载的文件。
        if entry.zip==nil,entry.style==nil,!result.missingStyle.isEmpty {
            var lookup=try self.request("lut",["language":"zh-CN","code":entry.id])
            lookup.timeoutInterval=4
            if let data=try? await fetch(lookup),let extra=try? parseDetail(data,for:entry),
               let tag=extra.style,let code=CameraTitle.code(tag),code>0 {
                result.communityStyle=tag
                for preset in result.missingStyle {
                    do {_=try files.preparedS5L(preset,community:tag)}
                    catch is CancellationError {throw CancellationError()}
                    catch {result.warnings.append(preset.name+" · "+error.localizedDescription)}
                }
            }
            try Task.checkCancellation()
        }
        return result
    }
    static func install(_ archive:Data,entry:CommunityEntry,files:LibraryFiles)throws->Download {
        guard archive.count<=128*1024*1024 else {throw failure("下载包超过 128 MB")}
        let fm=FileManager.default, temp=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at:temp,withIntermediateDirectories:true)
        defer {try? fm.removeItem(at:temp)}
        let url=temp.appendingPathComponent("display.zip")
        try archive.write(to:url)
        // 只从标准输出读取预设字节，压缩包目录和条目名不参与目标文件路径。
        func unzip(_ args:[String],cap:Int) throws -> Data {
            let process=Process(),pipe=Pipe()
            process.executableURL=URL(fileURLWithPath:"/usr/bin/unzip")
            process.arguments=args
            process.standardOutput=pipe
            process.standardError=FileHandle.nullDevice
            process.standardInput=FileHandle.nullDevice
            try process.run()
            defer {
                try? pipe.fileHandleForReading.close()
                if process.isRunning {process.terminate();process.waitUntilExit()}
            }
            var result=Data()
            while let chunk=try pipe.fileHandleForReading.read(upToCount:65536), !chunk.isEmpty {
                try Task.checkCancellation()
                if result.count + chunk.count > cap {throw failure("压缩包超出大小限制") }
                result.append(chunk)
            }
            process.waitUntilExit()
            guard process.terminationStatus==0 else {throw failure("无法读取社区压缩包")}
            return result
        }
        let listing=String(decoding:try unzip(["-Z1",url.path],cap:524288),as:UTF8.self)
        let names=listing.split(whereSeparator:\.isNewline).map(String.init).filter {
            $0.lowercased().hasSuffix(".cube") && !$0.contains("__MACOSX") && !$0.contains("._")
            && $0.rangeOfCharacter(from:CharacterSet(charactersIn:"*?[]"))==nil && !$0.hasPrefix("-")
        }
        guard !names.isEmpty else {throw failure("压缩包内没有可用的 .cube 文件")}
        guard names.count<=32,Set(names).count==names.count else {throw failure("压缩包条目重复或超过 32 项")}
        var loaded=Download(communityStyle:entry.style)
        var remaining=256*1024*1024
        for name in names {
            try Task.checkCancellation()
            let local=temp.appendingPathComponent(UUID().uuidString+".cube")
            let bytes=try unzip(["-p",url.path,name],cap:min(remaining,96*1024*1024))
            remaining-=bytes.count
            try bytes.write(to:local)
            let stored=try files.storeLUT(local)
            guard !loaded.presets.contains(where:{$0.url==stored}) else {continue}
            let preset=Preset(name:names.count==1 ? entry.name : URL(fileURLWithPath:name).stem,url:stored)
            loaded.presets.append(preset)
            do {
                _=try files.preparedS5L(preset,community:entry.style)
                if entry.zip==nil,entry.style==nil,try SlotBaker.styleCode(bytes)==0 {loaded.missingStyle.append(preset)}
            }
            catch is CancellationError {throw CancellationError()}
            catch {loaded.warnings.append(preset.name+" · "+error.localizedDescription)}
        }
        return loaded
    }
}
