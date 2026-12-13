import SwiftUI
import ImageIO

// 列表、详情、原片对比共享同一份解码结果。离开视图后不再向旧格子交付图片。
actor CommunityImages {
    static let shared=CommunityImages()
    private let cache=NSCache<NSURL,CGImage>()
    private var jobs=[URL:Task<CGImage,Error>]()
    init(){cache.totalCostLimit=88*1024*1024}
    func cached(_ url:URL)->Bool {cache.object(forKey:url as NSURL) != nil}
    func load(_ url:URL) async throws ->CGImage {
        if let cached=cache.object(forKey:url as NSURL) {return cached}
        if let job=jobs[url] {return try await job.value}
        let job=Task.detached(priority:.userInitiated) { () throws ->CGImage in
            var request=URLRequest(url:url,cachePolicy:.returnCacheDataElseLoad,timeoutInterval:16)
            for attempt in 0...1 {
                do {
                    let data=try await Community.fetch(request)
                    let options:[CFString:Any]=[kCGImageSourceCreateThumbnailFromImageAlways:true,
                        kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceThumbnailMaxPixelSize:1920,
                        kCGImageSourceShouldCacheImmediately:true]
                    guard let src=CGImageSourceCreateWithData(data as CFData,nil),
                          let image=CGImageSourceCreateThumbnailAtIndex(src,0,options as CFDictionary) else {
                        throw failure("无法显示样片")
                    }
                    return image
                } catch {
                    if attempt==1 {throw error}
                    request.cachePolicy = .reloadIgnoringLocalCacheData
                    try await Task.sleep(nanoseconds:300_000_000)
                }
            }
            throw failure("无法加载样片")
        }
        jobs[url]=job
        defer {jobs[url]=nil}
        let bitmap=try await job.value
        cache.setObject(bitmap,forKey:url as NSURL,cost:bitmap.bytesPerRow*bitmap.height)
        return bitmap
    }
}

struct CommunityImage<Content:View>:View {
    let url:URL?
    @ViewBuilder let content:(AsyncImagePhase)->Content
    @State private var phase:AsyncImagePhase = .empty
    @State private var displayed:URL?
    var body:some View {
        ZStack {content(displayed==url ? phase:.empty)}.task(id:url) {
            if displayed==url,phase.image != nil {return}
            phase = .empty
            displayed=url
            guard let url=url else {return}
            do {
                let image=try await CommunityImages.shared.load(url)
                guard !Task.isCancelled else {return}
                phase = .success(Image(decorative:image,scale:1))
            } catch {if !Task.isCancelled {phase = .failure(error)}}
        }
    }
}
