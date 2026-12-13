import SwiftUI

extension Store {
    var browsingCard:Bool {section == .gallery && !starOnly && photoCard != nil}
    var galleryLibrary:PhotoLibrary {browsingCard ? cardContent:photoLibrary}

    func updateMedia(_ found:[MountedMedia]) {
        var seen=Set<String>()
        let next=found.filter{seen.insert($0.id).inserted}.sorted {
            if ($0.target.device != nil) != ($1.target.device != nil) {return $0.target.device != nil}
            return $0.root.path.localizedStandardCompare($1.root.path) == .orderedAscending
        }
        guard media != next else {return}
        cardModels.mounted(next.map(\.target))
        media=next
        updatePhotoCards(next.filter(\.photos).map(\.target))
    }
    func updatePhotoCards(_ next:[CardTarget]) {
        let firstConnection=photoCards.isEmpty
        let previous=photoCard
        photoCards=next
        if let origin=importingCard,!next.contains(origin) {importTask?.cancel()}
        if let current=photoCard ?? cardSnapshot?.target,!next.contains(current) {
            chooseCard(nil)
            clearCardIndex()
        }
        let replacement=previous.flatMap {old in next.first{$0.token==old.token}} ?? next.first
        if firstConnection || previous != nil,let target=replacement,photoCard==nil,!allPhotos.preview,!editing && allPhotos.selected.isEmpty {
            chooseCard(target)
        }
    }
    private func clearCardIndex() {
        cardScanID=UUID()
        cardReading=false;cardError=nil
        cardContent=PhotoLibrary(Library());cardImported=[]
        cardSnapshot=nil;cardResults=nil;cardLoaded=nil;checkedLocal=[]
        cardState=GalleryState()
        cardState.width=allPhotos.width
        cardState.uncropped=allPhotos.uncropped
        cardRefresh=UUID()
    }
    func chooseCard(_ target:CardTarget?) {
        guard photoCard != target else {return}
        cardScanID=UUID()
        cardState.preview=false
        cardReading=false
        if let target=target,cardSnapshot?.target != target {clearCardIndex()}
        photoCard=target
    }
    func browseCard(_ target:CardTarget) {
        if !photoCards.contains(target) {photoCards.append(target)}
        chooseCard(target)
        visit(.area(.gallery))
    }
    private func displayCard(_ snapshot:CardPhotos) {
        var transient=Library()
        transient.photos=snapshot.photos
        cardContent=PhotoLibrary(transient)
        cardSnapshot=snapshot
    }
    func readCardPhotos() async {
        guard browsingCard,let target=photoCard else {return}
        let existing=photoLibrary.sources,files=files
        if cardLoaded==cardRefresh,cardSnapshot?.target==target,checkedLocal==existing {return}
        let id=UUID()
        cardScanID=id
        cardReading=true;cardError=nil
        let job=Task.detached(priority:.userInitiated) { [weak self] in
            let listing=try CardPhotos.scan(target) { page in
                Task { @MainActor [weak self] in
                    guard let store=self,store.cardScanID==id,store.cardSnapshot==nil else {return}
                    store.displayCard(page)
                }
            }
            try Task.checkCancellation()
            return listing
        }
        defer {if cardScanID==id {cardReading=false;cardScanID=UUID()}}
        do {
            let listing=try await withTaskCancellationHandler(operation:{try await job.value},onCancel:{job.cancel()})
            guard !Task.isCancelled,cardScanID==id else {return}
            let before=cardSnapshot
            cardImported=Set(listing.photos.compactMap {p in
                guard cardImported.contains(p.url),PhotoEvidence.sources(p).allSatisfy({before?.stamps[$0]==listing.stamps[$0]}) else {return nil}
                return p.url
            })
            displayCard(listing)
            if listing.unreadable>0 {cardError="\(listing.unreadable) 个文件无法读取"}
            let comparison=Task.detached(priority:.utility) { [weak self] in
                try listing.imported(against:existing,evidence:PhotoEvidence.read(files)) { partial in
                    Task { @MainActor [weak self] in
                        guard let store=self,store.cardScanID==id else {return}
                        store.cardImported.formUnion(partial)
                    }
                }
            }
            let imported=try await withTaskCancellationHandler(operation:{try await comparison.value},onCancel:{comparison.cancel()})
            guard !Task.isCancelled,cardScanID==id else {return}
            if photoLibrary.sources==existing {
                cardImported=imported
                checkedLocal=existing
                cardLoaded=cardRefresh
            } else {cardImported.formUnion(imported)}
        } catch {
            guard !Task.isCancelled,cardScanID==id else {return}
            cardError=error.localizedDescription
        }
    }
    func importCardSelection(_ shots:[Photo]) {
        guard browsingCard,let snapshot=cardSnapshot,snapshot.target==photoCard else {return}
        let urls=shots.filter{!cardImported.contains($0.url)}.flatMap(PhotoEvidence.sources)
        guard !urls.isEmpty else {return}
        importPictures(urls:urls,fromCard:snapshot.target.root,listing:snapshot)
    }
}

struct CardSourcePicker:View {
    @EnvironmentObject private var store:Store
    var body:some View {
        HStack(spacing:2) {
            option(nil,"本地")
            ForEach(store.photoCards) {card in
                option(card,store.photoCards.count==1 ? "存储卡":card.root.lastPathComponent)
            }
        }.segmentRail().fixedSize()
    }
    private func option(_ card:CardTarget?,_ title:String)->some View {
        Button {store.chooseCard(card)} label:{
            Text(title).lineLimit(1).truncationMode(.middle).font(TypeRamp.control)
                .padding(.horizontal,10).frame(maxWidth:100).fixedSize(horizontal:true,vertical:false)
                .frame(height:25).modifier(SegmentFace(active:store.photoCard==card))
        }.buttonStyle(Quiet()).help(card?.root.lastPathComponent ?? "本地相片")
            .accessibilityAddTraits(store.photoCard==card ? .isSelected:[])
    }
}

struct CardImportButton:View {
    @EnvironmentObject private var store:Store
    let shots:[Photo]
    var body:some View {
        let count=shots.filter{!store.cardImported.contains($0.url)}.count
        Button(count==0 ? (shots.isEmpty ? "导入所选":"已导入"):"导入 \(count) 张…") {
            store.importCardSelection(shots)
        }.buttonStyle(Quiet()).disabled(count==0 || store.progress != nil || store.readOnly)
    }
}
