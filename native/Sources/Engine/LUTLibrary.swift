import Foundation

extension Library {
    mutating func remember(_ items:[CommunityEntry]) {
        var records=discoveryIndex ?? []
        var keys=Dictionary(records.enumerated().map{($0.element.key,$0.offset)},uniquingKeysWith:{first,_ in first})
        for var item in items {
            if let i=keys[item.key] {
                let prior=records[i]
                if item.author.isEmpty {item.author=prior.author}
                if item.name.isEmpty {item.name=prior.name}
                item.downloads=item.downloads ?? prior.downloads
                item.avatar=item.avatar ?? prior.avatar
                item.page=item.page ?? prior.page
                item.files=item.files ?? prior.files
                item.overview=item.overview ?? prior.overview
                item.style=item.style ?? prior.style
                item.grids=item.grids ?? prior.grids
                item.original=item.original ?? prior.original
                item.image=item.image ?? prior.image
                item.topic=item.topic ?? prior.topic
                records[i]=item
            } else {keys[item.key]=records.count;records.append(item)}
        }
        discoveryIndex=records
    }
}

extension ColorCube {
    func sample(_ value:SIMD3<Float>)->SIMD3<Float> {
        let c=(value-minimum)/(maximum-minimum)
        let t=SIMD3<Float>(min(1,max(0,c.x)),min(1,max(0,c.y)),min(1,max(0,c.z)))*Float(size-1)
        let x=min(size-2,Int(t.x)),y=min(size-2,Int(t.y)),z=min(size-2,Int(t.z))
        return data.withUnsafeBytes {bytes -> SIMD3<Float> in
            let v=bytes.bindMemory(to:Float.self)
            func node(_ index:Int)->SIMD3<Float> {SIMD3(v[4*index],v[4*index+1],v[4*index+2])}
            func line(_ y:Int,_ z:Int)->SIMD3<Float> {
                let i=(z*size+y)*size+x
                return node(i)+(node(i+1)-node(i))*(t.x-Float(x))
            }
            func plane(_ z:Int)->SIMD3<Float> {
                let a=line(y,z)
                return a+(line(y+1,z)-a)*(t.y-Float(y))
            }
            let a=plane(z)
            return a+(plane(z+1)-a)*(t.z-Float(z))
        }
    }
    var signature:[SIMD3<Float>] {
        var v=[SIMD3<Float>]()
        for r in 0...6 {for g in 0...6 {for b in 0...6 {
            v.append(sample(SIMD3(Float(r),Float(g),Float(b))/6))
        }}}
        return v
    }
}
enum LUTMatch {
    static func distance(_ a:[SIMD3<Float>],_ b:[SIMD3<Float>],limit:Float=0.15)->Float? {
        guard a.count==b.count,!a.isEmpty else {return nil}
        var sum:Float=0
        for i in a.indices {
            let d=a[i]-b[i]
            sum+=d.x*d.x+d.y*d.y+d.z*d.z
            if !sum.isFinite || sum>limit {return nil}
        }
        return sum
    }
    static func similar(_ list:[Preset])->[URL:String] {
        var seen=[(Preset,[SIMD3<Float>])]()
        var pairs=[URL:String]()
        for p in list {
            if Task.isCancelled {break}
            guard let signature=try? colorCube(p.url).signature else {continue}
            for (other,ref) in seen {
                if distance(signature,ref) != nil {
                    pairs[p.url]=other.name
                    if pairs[other.url]==nil {pairs[other.url]=p.name}
                    break
                }
            }
            seen.append((p,signature))
        }
        return pairs
    }
}
