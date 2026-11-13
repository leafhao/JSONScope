import Foundation
import ImageIO
import UniformTypeIdentifiers

enum Base64Image {
    static func candidate(_ text:String)->Bool {
        let p=text.replacingOccurrences(of:"\\/",with:"/").trimmingCharacters(in:.whitespacesAndNewlines)
        return p.lowercased().hasPrefix("data:image/") || ["iVBORw0KGgo","/9j/","R0lGOD","UklGR","SUkq","TU0A","Qk"].contains(where:p.hasPrefix)
    }
    static func dataURL(_ text:String)->String? {
        let trimmed=text.trimmingCharacters(in:.whitespacesAndNewlines)
        guard trimmed.utf8.count<=140_000_000 else{return nil}
        var encoded=trimmed
        if trimmed.lowercased().hasPrefix("data:") {
            guard trimmed.lowercased().hasPrefix("data:image/"),let comma=trimmed.firstIndex(of:","),trimmed[..<comma].lowercased().hasSuffix(";base64") else{return nil}
            encoded=String(trimmed[trimmed.index(after:comma)...])
        }
        encoded.removeAll(where:{$0.isWhitespace})
        guard let data=Data(base64Encoded:encoded),!data.isEmpty,data.count<=100_000_000,let source=CGImageSourceCreateWithData(data as CFData,nil),CGImageSourceGetCount(source)>0,let type=CGImageSourceGetType(source),let mime=UTType(type as String)?.preferredMIMEType,mime.hasPrefix("image/") else{return nil}
        return "data:"+mime+";base64,"+data.base64EncodedString()
    }
}
