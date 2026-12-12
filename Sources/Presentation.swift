import Foundation

struct NodeIdentity:Hashable {
    let address:[NodeStep]
    var groupOrdinal:Int?=nil
}
func addressContains(_ ancestor:[NodeStep],_ child:[NodeStep])->Bool {
    ancestor.count<=child.count && zip(ancestor,child).allSatisfy{$0==$1}
}
struct PreparedTree {
    let root:JSONNode
    let expansions:Set<NodeIdentity>
    let visited:Int
    let complete:Bool
    // Materialize the first screen eagerly. Scrolling prepares subsequent branches.
    static func initial(_ root: JSONNode) -> PreparedTree {
        PreparedTree(root, budget: 256)
    }
    init(_ root:JSONNode,budget:Int=8_000){
        self.root=root
        var work=[root],cursor=0,ids=Set<NodeIdentity>()
        while !work.isEmpty && cursor<budget {
            let n=work.removeLast();cursor += 1
            if n.expandable {ids.insert(n.identity);work.append(contentsOf:n.children().reversed())}
        }
        expansions=ids;visited=cursor;complete=work.isEmpty
    }
}
extension JSONNode {
    var logicalPath:String {
        var result="$"
        for step in address {
            switch step {
            case let .member(ordinal,key):result += key.map(pathComponent) ?? "[\(ordinal)]"
            case let .decode(layers):result += " → 解析字符串\(layers>1 ? " ×\(layers)":"") → $"
            }
        }
        return result
    }
    var compactType:String {
        if groupStart != nil{return "\(groupCount) 项"}
        if index==0,document.format == .jsonLines{return "JSONL · \(token.count) 条记录"}
        if let embedded{return "String → JSON · \(embedded.token(0).count)"}
        switch Int(token.kind){case J_OBJECT:return "Object{\(token.count)}";case J_ARRAY:return "Array[\(token.count)]";case J_STRING:return "String";case J_NUMBER:return "Number";case J_BOOL:return "Bool";default:return "null"}
    }
    var typeSymbol:String {
        if groupStart != nil{return "square.stack"}
        switch Int(token.kind){case J_OBJECT:return "curlybraces";case J_ARRAY:return "list.number";case J_STRING:return "text.alignleft";case J_NUMBER:return "number";case J_BOOL:return "circle.lefthalf.filled";default:return "circle.slash"}
    }
    /// Bounded summaries, including useful values when a container was deliberately collapsed.
    func inlineSummary(expanded:Bool)->String {
        if groupStart != nil{return expanded ? "":"\(groupCount) 项"}
        if embedded != nil{return ""}
        if token.kind==J_OBJECT || token.kind==J_ARRAY {
            if expanded{return ""}
            return containerSummary(document,index)
        }
        if isString{return "\""+document.stringPrefix(index,limit:180)+"\""}
        return document.raw(index,limit:160)
    }
}
func containerSummary(_ doc:JSONDocument,_ index:Int)->String {
    let t=doc.token(index),object=t.kind==J_OBJECT
    guard object || t.kind==J_ARRAY else{return doc.raw(index,limit:80)}
    let entries=doc.childEntries(index,limit:min(2,Int(t.count)))
    func short(_ i:Int,_ depth:Int)->String {
        let token=doc.token(i)
        if token.kind==J_STRING{return "\""+doc.stringPrefix(i,limit:45)+"\""}
        if token.kind==J_OBJECT{return "{\(token.count) 项}"}
        if token.kind==J_ARRAY {
            if depth>0{return "[\(token.count) 项]"}
            let values=doc.childEntries(i,limit:min(2,Int(token.count))).map{short($0.0,depth+1)}
            return "["+values.joined(separator:", ")+(token.count>2 ? ", …":"")+"]"
        }
        return doc.raw(i,limit:50)
    }
    let values=entries.map{object ? $0.1+": "+short($0.0,0):short($0.0,0)}
    return (object ? "{":"[")+values.joined(separator:", ")+(t.count>2 ? ", …":"")+(object ? "}":"]")
}
struct SearchProjection {
    var matches=Set<[NodeStep]>()
    var ancestors=Set<[NodeStep]>()
    var wholeBranches=Set<[NodeStep]>()
    static func find(_ query:String,in document:JSONDocument,branch:[NodeStep]?,cancellation:WorkCancellation)->SearchProjection {
        var result=SearchProjection()
        var visited=0
        // JSONL repeats field names and short values across records. Restrict
        // cached matches to one query and keep large strings out of the cache.
        var shortMatches=[String:Bool]()
        func matches(_ text:String)->Bool {
            if text.isEmpty{return false}
            if text.utf8.count>64{return text.localizedCaseInsensitiveContains(query)}
            if let cached=shortMatches[text]{return cached}
            let found=text.localizedCaseInsensitiveContains(query)
            if shortMatches.count<2048{shortMatches[text]=found}
            return found
        }
        func scan(_ doc:JSONDocument,start:Int,prefix:[NodeStep],depth:Int){
            guard depth<16,!cancellation.isCancelled else{return}
            for i in start..<Int(doc.token(start).next) {
                if result.matches.count>=200{return}
                visited += 1
                if visited%256==0 && cancellation.isCancelled{return}
                let token=doc.token(i)
                if token.key==UInt32.max,token.parent != UInt32.max,doc.token(Int(token.parent)).kind==J_OBJECT{continue}
                let keyMatch=token.key != UInt32.max && matches(doc.string(Int(token.key)))
                let scalar=token.kind != J_OBJECT && token.kind != J_ARRAY
                let possibleJSON=token.kind==J_STRING && doc.couldBeEmbedded(i)
                let needsValue=scalar && !keyMatch
                let value=needsValue ? (token.kind==J_STRING && token.end-token.start<=8_000_000 ? doc.string(i):doc.raw(i,limit:8_000_000)):""
                let valueMatch=matches(value)
                if possibleJSON,(keyMatch || valueMatch || value.contains("\\u")),let inner=doc.embeddedDocument(i) {
                    let local=prefix+doc.localSteps(i)
                    if keyMatch{result.include(local,branch:true)}
                    scan(inner,start:0,prefix:local+[.decode(inner.origin?.envelopes.count ?? 1)],depth:depth+1)
                }else if keyMatch || valueMatch {
                    result.include(prefix+doc.localSteps(i),branch:keyMatch && !scalar)
                }
            }
        }
        // Token.next skips the entire subtree. For a decoded JSON string
        // localSteps already includes all members after the last boundary.
        let address=branch ?? []
        guard let (doc,start)=document.locate(address) else{return result}
        var prefix=[NodeStep](),depth=0
        for (index,step) in address.enumerated() {
            if case .decode=step {prefix=Array(address[...index]);depth += 1}
        }
        scan(doc,start:start,prefix:prefix,depth:depth)
        return result
    }
    mutating func include(_ address:[NodeStep],branch:Bool){
        matches.insert(address)
        for count in 0...address.count {ancestors.insert(Array(address.prefix(count)))}
        if branch {wholeBranches.insert(address)}
    }
    func includesSubtree(_ address:[NodeStep])->Bool {
        guard !wholeBranches.isEmpty else{return false}
        var prefix=address
        while !wholeBranches.contains(prefix) {
            guard !prefix.isEmpty else{return false}
            prefix.removeLast()
        }
        return true
    }
    func allows(_ node:JSONNode)->Bool {
        let a=node.address
        if node.groupStart != nil {
            if includesSubtree(a){return true}
            return matches.contains {address in
                guard addressContains(a,address),address.count>a.count,case let .member(n,_)=address[a.count] else{return false}
                return n>=node.groupOrdinal && n<node.groupOrdinal+node.groupCount
            }
        }
        return ancestors.contains(a) || includesSubtree(a)
    }
}

final class WorkCancellation {
    private let lock=NSLock()
    private var cancelled=false
    func cancel(){lock.lock();cancelled=true;lock.unlock()}
    var isCancelled:Bool {lock.lock();defer{lock.unlock()};return cancelled}
}
