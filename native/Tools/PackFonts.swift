import Foundation
import CoreText

// 只处理临时应用包中的副本。校验完整字形数据与 PostScript 名称后再移除未压缩副本。
for path in CommandLine.arguments.dropFirst() {
    let file=URL(fileURLWithPath:path)
    let archive=file.appendingPathExtension("lzfse")
    let original=try NSData(contentsOf:file,options:.mappedIfSafe)
    let encoded=try original.compressed(using:.lzfse)
    try encoded.write(to:archive,options:.atomic)
    let restored=try NSData(contentsOf:archive,options:.mappedIfSafe).decompressed(using:.lzfse)
    guard original==restored,let source=CGDataProvider(data:restored as CFData),
          let face=CGFont(source),let name=face.postScriptName,
          name as String==file.deletingPathExtension().lastPathComponent,
          CTFontManagerRegisterGraphicsFont(face,nil) else {fatalError("无法验证字体 "+file.lastPathComponent)}
    print(name,original.length,"→",encoded.length)
    try FileManager.default.removeItem(at:file)
}
