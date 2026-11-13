import Foundation
import CryptoKit

struct StringEnvelope { let prefix:String; let suffix:String }
final class EmbeddedOrigin {
    weak var parent:JSONDocument?
    let index:Int
    let envelopes:[StringEnvelope]
    init(parent:JSONDocument,index:Int,envelopes:[StringEnvelope]) {self.parent=parent;self.index=index;self.envelopes=envelopes}
    func encode(_ data:Data)throws->Data {
        var text=String(decoding:data,as:UTF8.self),result=Data()
        for e in envelopes.reversed() {result=try quotedJSON(e.prefix+text+e.suffix);text=String(decoding:result,as:UTF8.self)}
        return result
    }
}
func quotedJSON(_ text:String)throws->Data {let encoder=JSONEncoder();encoder.outputFormatting=[.withoutEscapingSlashes];return try encoder.encode(text)}

enum NodeStep:Hashable {case member(Int,String?), decode(Int)}
extension JSONDocument {
    func localSteps(_ index:Int)->[NodeStep] {
        var steps:[NodeStep]=[],i=index
        while token(i).parent != UInt32.max {
            let t=token(i),parent=Int(t.parent),object=token(parent).kind==J_OBJECT
            var p=parent+1,n=0
            while (object ? p+1:p)<i {if object{p += 1};p=Int(token(p).next);n += 1}
            steps.append(.member(n,object ? string(Int(t.key)):nil));i=parent
        }
        return steps.reversed()
    }
    func address(_ index:Int)->[NodeStep] {
        if let o=origin,let parent=o.parent {return parent.address(o.index)+[.decode(o.envelopes.count)]+localSteps(index)}
        return localSteps(index)
    }
    func pointer(_ index:Int)->String {
        localSteps(index).map{step in
            guard case let .member(n,key)=step else{return ""}
            return "/"+(key ?? String(n)).replacingOccurrences(of:"~",with:"~0").replacingOccurrences(of:"/",with:"~1")
        }.joined()
    }
    func locate(_ steps:[NodeStep])->(JSONDocument,Int)? {
        var doc=self,i=0
        for step in steps {
            switch step {
            case .decode:guard let sub=doc.embeddedDocument(i) else{return nil};doc=sub;i=0
            case let .member(n,_):
                let t=doc.token(i);guard n<Int(t.count),(t.kind==J_OBJECT || t.kind==J_ARRAY) else{return nil}
                var p=i+1
                for _ in 0..<n {if t.kind==J_OBJECT{p += 1};p=Int(doc.token(p).next)}
                i=t.kind==J_OBJECT ? p+1:p
            }
        }
        return (doc,i)
    }
}
struct NodePaths {
    let jsonPath:String,pointer:String,logical:String,javascript:String,python:String
    init(_ node:JSONNode) {
        jsonPath=node.document.path(node.index);pointer=node.document.pointer(node.index)
        var logical="$",js="data",py="data"
        for step in node.address {
            switch step {
            case let .member(n,key):
                if let key {
                    let q=String(decoding:(try? quotedJSON(key)) ?? Data(),as:UTF8.self)
                    logical += pathComponent(key);js += pathComponent(key);py += "["+q+"]"
                }else{let sub="[\(n)]";logical += sub;js += sub;py += sub}
            case let .decode(layers):
                logical += " → 解析字符串\(layers>1 ? " ×\(layers)":"") → $"
                for _ in 0..<layers {js="JSON.parse(\(js))";py="json.loads(\(py))"}
            }
        }
        self.logical=logical;javascript=js;python=py
    }
}
struct BytePatch {
    let start:Int,before:Data,after:Data
    var cost:Int{before.count+after.count}
    func applying(to data:Data,reverse:Bool=false)throws->Data {
        let expected=reverse ? after:before,replacement=reverse ? before:after
        guard start>=0,start+expected.count<=data.count,data[start..<(start+expected.count)].elementsEqual(expected) else{throw JSONFailure.invalid("编辑位置已变化，请重新选择节点",start)}
        var result=Data();result.reserveCapacity(data.count-expected.count+replacement.count)
        result.append(data[0..<start]);result.append(replacement);result.append(data[(start+expected.count)..<data.count]);return result
    }
}
struct EditRecord {
    let patches:[BytePatch];let beforeRevision:UUID,afterRevision:UUID;let address:[NodeStep]
    var cost:Int {patches.reduce(0){$0+$1.cost}}
    func applying(to data:Data,reverse:Bool)throws->Data {
        var result=data
        for patch in reverse ? Array(patches.reversed()):patches {result=try patch.applying(to:result,reverse:reverse)}
        return result
    }
}
struct EditResult {let document:JSONDocument;let patch:BytePatch}
func editedDocument(root:JSONDocument,target:JSONDocument,index:Int,replacement:Data)throws->EditResult {
    _=try JSONDocument(data:replacement,name:"修改内容") // Fail without changing the current document.
    var doc=target,i=index,value=replacement
    while let o=doc.origin,let parent=o.parent {
        let t=doc.token(i),patch=BytePatch(start:Int(t.start),before:doc.data.subdata(in:Int(t.start)..<Int(t.end)),after:value)
        value=try o.encode(patch.applying(to:doc.data));doc=parent;i=o.index
    }
    guard doc === root else{throw JSONFailure.invalid("原文档已关闭",0)}
    let t=doc.token(i),patch=BytePatch(start:Int(t.start),before:doc.data.subdata(in:Int(t.start)..<Int(t.end)),after:value)
    let result=try JSONDocument(data:patch.applying(to:root.data),name:root.name,format:root.format,originalLines:root.originalLines,originalArray:root.originalArray)
    if result.format == .jsonLines,result.token(0).kind != J_ARRAY{throw JSONFailure.invalid("JSONL 根节点需保留为记录数组，每个元素对应一行",0)}
    result.prepareLargeEmbedded();return EditResult(document:result,patch:patch)
}


enum DocumentFileStore {
    static func digest(_ data:Data)->Data {Data(SHA256.hash(data:data))}
    static func write(_ data:Data,to url:URL,expectedDigest:Data?)throws->Data {
        if let expectedDigest,FileManager.default.fileExists(atPath:url.path) {
            let actual=digest(try Data(contentsOf:url,options:.mappedIfSafe))
            guard actual==expectedDigest else{throw JSONFailure.invalid("文件已被其他程序修改。请使用「另存为」保存到新的文件名，避免覆盖外部修改",0)}
        }
        try data.write(to:url,options:.atomic);return digest(data)
    }
}
