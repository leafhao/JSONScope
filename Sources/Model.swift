import Foundation

enum JSONFailure: LocalizedError {
    case invalid(String, Int)
    var errorDescription: String? { if case let .invalid(message, offset) = self { return "\(message) · 字节位置 \(offset)" }; return nil }
}

/// Source bytes and flat token index are retained once. Swift tree objects exist only for visited branches.
final class JSONDocument {
    let data: Data
    let index: JSIndex
    let name: String
    let elapsed: Double
    let format:DocumentFormat
    let originalLines:Data?,originalArray:Data?
    var origin: EmbeddedOrigin?
    private let embeddedLock=NSLock()
    private var embeddedCache:[Int:JSONDocument]=[:]
    private var embeddedFailures=Set<Int>()
    var count: Int { Int(index.count) }
    init(data: Data, name: String,format:DocumentFormat = .json,originalLines:Data?=nil,originalArray:Data?=nil) throws {
        self.format=format;self.originalLines=originalLines;self.originalArray=originalArray
        self.data = data; self.name = name
        let begin = CFAbsoluteTimeGetCurrent()
        let parsed = data.withUnsafeBytes { raw in js_index(raw.bindMemory(to: UInt8.self).baseAddress, data.count) }
        if let error = parsed.error { throw JSONFailure.invalid(String(cString:error), Int(parsed.error_offset)) }
        self.index = parsed; self.elapsed = CFAbsoluteTimeGetCurrent()-begin
    }
    deinit { js_free(index) }
    func token(_ i: Int) -> JSToken { index.tokens[i] }
    func raw(_ i: Int, limit: Int? = nil) -> String {
        let t = token(i), start = Int(t.start), end = min(Int(t.end), Int(t.start)+(limit ?? Int(t.end-t.start)))
        return String(decoding:data[start..<end], as:UTF8.self)
    }
    func string(_ i: Int) -> String {
        let t = token(i)
        guard t.kind == J_STRING else { return raw(i) }
        let bytes = data[Int(t.start)..<Int(t.end)]
        let body = bytes.dropFirst().dropLast()
        if !body.contains(92) { return String(decoding: body, as: UTF8.self) }
        return (try? JSONDecoder().decode(String.self, from:Data(bytes))) ?? raw(i)
    }
    func stringPrefix(_ i: Int, limit: Int = 220) -> String {
        let t = token(i)
        if t.end-t.start <= UInt64(limit*4) { return string(i).replacingOccurrences(of:"\n",with:" ↵ ").prefixString(limit) }
        // Avoid materializing a multi-MB string to paint one tree row.
        let start=Int(t.start)+1, end=min(Int(t.end)-1,start+limit)
        return String(decoding:data[start..<end],as:UTF8.self).replacingOccurrences(of:"\\n",with:" ↵ ")+"…"
    }
    func couldBeEmbedded(_ i: Int) -> Bool {
        let t=token(i)
        guard t.kind == J_STRING else { return false }
        var p=Int(t.start)+1
        while p<Int(t.end)-1 && [UInt8(32),9,10,13].contains(data[p]) { p += 1 }
        return p<Int(t.end)-1 && (data[p]==123 || data[p]==91 || data[p]==92)
    }
    func embeddedDocument(_ i:Int)->JSONDocument? {
        embeddedLock.lock()
        if let cached=embeddedCache[i]{embeddedLock.unlock();return cached}
        if embeddedFailures.contains(i){embeddedLock.unlock();return nil}
        embeddedLock.unlock()
        guard couldBeEmbedded(i) else{return nil}
        var text=string(i),result:JSONDocument?,envelopes:[StringEnvelope]=[]
        for _ in 0..<8 {
            let trimmed=text.trimmingCharacters(in:.whitespacesAndNewlines)
            let leading=String(text.prefix{ $0.isWhitespace }),trailing=String(text.reversed().prefix{ $0.isWhitespace }.reversed())
            envelopes.append(StringEnvelope(prefix:leading,suffix:trailing))
            if trimmed.first=="{" || trimmed.first=="[" {result=try? JSONDocument(data:Data(trimmed.utf8),name:name);break}
            guard trimmed.first=="\"",let next=try? JSONDecoder().decode(String.self,from:Data(trimmed.utf8)),next != text else{break}
            text=next
        }
        embeddedLock.lock()
        if let cached=embeddedCache[i]{embeddedLock.unlock();return cached}
        if let result{result.origin=EmbeddedOrigin(parent:self,index:i,envelopes:envelopes);embeddedCache[i]=result}else{embeddedFailures.insert(i)}
        embeddedLock.unlock();return result
    }
    /// Prepares exceptionally large JSON strings on the loading worker, never while painting a row.
    func prepareLargeEmbedded(depth:Int=0){
        guard depth<16 else{return}
        for i in 0..<count {
            let t=token(i)
            if t.kind==J_STRING && t.end-t.start>512_000 && couldBeEmbedded(i){embeddedDocument(i)?.prepareLargeEmbedded(depth:depth+1)}
        }
    }
    func childEntries(_ i: Int, start:Int?=nil, ordinalStart:Int=0, limit:Int?=nil) -> [(Int,String,Int)] {
        let t=token(i);var p=start ?? i+1;var a:[(Int,String,Int)]=[]
        let length=min(limit ?? Int(t.count),Int(t.count)-ordinalStart)
        a.reserveCapacity(length)
        for ordinal in ordinalStart..<(ordinalStart+length) {
            if t.kind == J_OBJECT { let k=string(p);p += 1;a.append((p,k,ordinal));p=Int(token(p).next) }
            else {a.append((p,"[\(ordinal)]",ordinal));p=Int(token(p).next)}
        }
        return a
    }
    func path(_ i: Int) -> String {
        var parts:[String]=[];var p=i
        while token(p).parent != UInt32.max {
            let t=token(p), parent=Int(t.parent)
            if t.key != UInt32.max { parts.append(pathComponent(string(Int(t.key)))) }
            else if token(parent).kind == J_ARRAY {
                var sibling=parent+1,n=0
                while sibling<p { sibling=Int(token(sibling).next);n += 1 }
                parts.append("[\(n)]")
            }
            p=parent
        }
        return "$"+parts.reversed().joined()
    }
}

func pathComponent(_ key: String) -> String {
    func identifierStart(_ b:UInt8)->Bool { (65...90).contains(b) || (97...122).contains(b) || b==95 || b==36 }
    if let first=key.utf8.first,identifierStart(first),key.utf8.dropFirst().allSatisfy({identifierStart($0) || (48...57).contains($0)}) { return "."+key }
    let encoded=(try? quotedJSON(key)).flatMap{String(data:$0,encoding:.utf8)} ?? "\"\(key)\""
    return "["+encoded+"]"
}

final class JSONNode: NSObject {
    let document: JSONDocument
    let index: Int
    let label: String
    let path: String
    let embeddedDepth: Int
    let groupStart: Int?
    let groupOrdinal: Int
    let groupCount: Int
    let groupParentPath: String?
    private let nodeLock=NSRecursiveLock()
    private var cachedAddress:[NodeStep]?
    private var cachedChildren: [JSONNode]?
    private var cachedEmbedded: JSONDocument?
    private var embeddedChecked = false
    init(_ document: JSONDocument, _ index: Int, label: String = "$", path: String = "$", depth:Int=0,
         groupStart:Int?=nil, groupOrdinal:Int=0, groupCount:Int=0, parentPath:String?=nil, address:[NodeStep]?=nil) {
        self.cachedAddress=address;self.document=document;self.index=index;self.label=label;self.path=path;self.embeddedDepth=depth
        self.groupStart=groupStart;self.groupOrdinal=groupOrdinal;self.groupCount=groupCount;self.groupParentPath=parentPath
    }
    var childrenPrepared:Bool {nodeLock.lock();defer{nodeLock.unlock()};return cachedChildren != nil}
    var address:[NodeStep] {
        nodeLock.lock();defer{nodeLock.unlock()}
        if let cachedAddress{return cachedAddress}
        let value=document.address(index);cachedAddress=value;return value
    }
    var identity:NodeIdentity {NodeIdentity(address:address,groupOrdinal:groupStart == nil ? nil:groupOrdinal)}
    var token: JSToken { document.token(index) }
    var isString: Bool { token.kind == J_STRING && groupStart == nil }
    var embedded: JSONDocument? {
        nodeLock.lock();defer{nodeLock.unlock()}
        if embeddedChecked { return cachedEmbedded }
        embeddedChecked=true
        guard embeddedDepth<16, document.couldBeEmbedded(index) else { return nil }
        cachedEmbedded=document.embeddedDocument(index)
        return cachedEmbedded
    }
    var expandable: Bool {
        if groupStart != nil { return true }
        if token.kind == J_OBJECT || token.kind == J_ARRAY { return token.count>0 }
        return embedded != nil
    }
    var typeName: String {
        if groupStart != nil { return "分组" }
        switch Int(token.kind) {
        case J_OBJECT:return "{ }  \(token.count)"
        case J_ARRAY:return "[ ]  \(token.count)"
        case J_STRING:
            if let e=embedded { return "JSON 字符串 · \(e.token(0).count)" }
            return "String"
        case J_NUMBER:return "Number"
        case J_BOOL:return "Bool"
        default:return "Null"
        }
    }
    var summary: String {
        if groupStart != nil {return "\(groupCount) 项 · 展开查看"}
        if token.kind == J_OBJECT {return "\(token.count) 个字段"}
        if token.kind == J_ARRAY {return "\(token.count) 个元素"}
        if isString {return document.stringPrefix(index)}
        return document.raw(index,limit:200)
    }
    func children() -> [JSONNode] {
        nodeLock.lock();defer{nodeLock.unlock()}
        if let cachedChildren {return cachedChildren}
        let doc=embedded ?? document
        let root=embedded == nil ? index : 0
        let depth=embedded == nil ? embeddedDepth : embeddedDepth+1
        let parentPath=groupParentPath ?? path
        let object=doc.token(root).kind == J_OBJECT
        let baseAddress=embedded == nil ? address:address+[.decode(doc.origin?.envelopes.count ?? 1)]
        let result:[JSONNode]
        if doc.token(root).count>600 && groupStart == nil {
            var groups:[JSONNode]=[],p=root+1
            for n in stride(from:0,to:Int(doc.token(root).count),by:500) {
                let count=min(500,Int(doc.token(root).count)-n)
                groups.append(JSONNode(doc,root,label:"[\(n)…\(n+count-1)]",path:path,depth:depth,
                                       groupStart:p,groupOrdinal:n,groupCount:count,parentPath:parentPath,address:baseAddress))
                for _ in 0..<count {if object{p += 1};p=Int(doc.token(p).next)}
            }
            result=groups
        }else{
            let entries=doc.childEntries(root,start:groupStart,ordinalStart:groupOrdinal,limit:groupStart == nil ? nil:groupCount)
            result=entries.map { (i,key,ordinal) in
                JSONNode(doc,i,label:key,path:parentPath+(object ? pathComponent(key):"[\(ordinal)]"),depth:depth,address:baseAddress+[.member(ordinal,object ? key:nil)])
            }
        }
        cachedChildren=result;return result
    }
    func rawValue() -> String {document.raw(index)}
    func decodedValue() -> String {isString ? document.string(index):rawValue()}
    func parsedValue() -> String {if let embedded{return prettyJSON(embedded.raw(0))};return prettyJSON(rawValue())}
}

extension String { func prefixString(_ n:Int)->String {count>n ? String(prefix(n))+"…":self} }

/// Formats bytes without converting numbers through Double or collapsing duplicate keys.
func prettyJSON(_ text:String,outputLimit:Int?=nil) -> String {
    let bytes=Array(text.utf8);var result=[UInt8]();result.reserveCapacity(bytes.count+bytes.count/8)
    var depth=0,inString=false,escape=false,last:UInt8=0
    func newline(){result.append(10);for _ in 0..<max(0,depth){result.append(contentsOf:[32,32])}}
    for c in bytes {
        if let outputLimit,result.count>=outputLimit{break}
        if inString {result.append(c);if escape{escape=false}else if c==92{escape=true}else if c==34{inString=false};continue}
        if [UInt8(32),9,10,13].contains(c){continue}
        switch c {
        case 34:inString=true;result.append(c)
        case 123,91:result.append(c);depth += 1;newline()
        case 125,93:depth -= 1;if last != 123 && last != 91{newline()};result.append(c)
        case 44:result.append(c);newline()
        case 58:result.append(contentsOf:[58,32])
        default:result.append(c)
        }
        last=c
    }
    return String(decoding:result,as:UTF8.self)
}

enum ContentMode:String,CaseIterable {case auto="自动",image="图片",url="链接",html="HTML",markdown="Markdown",text="文本"}
func webResourceURL(_ text:String)->URL? {
    let t=text.trimmingCharacters(in:.whitespacesAndNewlines)
    guard !t.isEmpty,!t.contains(where:{$0.isWhitespace}),let u=URL(string:t),["http","https"].contains(u.scheme?.lowercased() ?? ""),let host=u.host,!host.isEmpty else{return nil}
    return u
}
func detectedMode(_ text:String,checkBase64:Bool=true)->ContentMode {
    if checkBase64,Base64Image.candidate(String(text.prefix(128))),Base64Image.dataURL(text) != nil{return .image}
    if let url=webResourceURL(text) {
        let images:Set<String>=["png","jpg","jpeg","gif","webp","avif","heic","heif","bmp","tif","tiff","ico","svg"]
        return images.contains(url.pathExtension.lowercased()) ? .image:.url
    }
    let t=String(text.prefix(12000)).trimmingCharacters(in:.whitespacesAndNewlines)
    if t.range(of:"</?[A-Za-z][A-Za-z0-9:-]*(?:\\s[^<>]*)?/?>",options:.regularExpression) != nil{return .html}
    if t.contains("$"),t.range(of:"\\$[^$\\n]+\\$",options:.regularExpression) != nil{return .markdown}
    if t.range(of:"\\\\(?:sqrt|frac|dfrac|tfrac|times|div|sum|int|textcircled|pi|alpha|beta|theta|begin)\\b",options:.regularExpression) != nil{return .markdown}
    if t.range(of:"(?m)^(#{1,6} |[-*] |[0-9]+\\. |```|> )|\\*\\*.+\\*\\*|\\[[^]]+\\]\\([^)]+\\)",options:.regularExpression) != nil{return .markdown}
    return .text
}
