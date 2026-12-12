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
    mutating func include(_ address:[NodeStep],branch:Bool){
        matches.insert(address)
        for count in 0...address.count {ancestors.insert(Array(address.prefix(count)))}
        if branch {wholeBranches.insert(address)}
    }
    func allows(_ node:JSONNode)->Bool {
        let a=node.address
        if node.groupStart != nil {
            if wholeBranches.contains(where:{addressContains($0,a)}){return true}
            return matches.contains {address in
                guard addressContains(a,address),address.count>a.count,case let .member(n,_)=address[a.count] else{return false}
                return n>=node.groupOrdinal && n<node.groupOrdinal+node.groupCount
            }
        }
        return ancestors.contains(a) || wholeBranches.contains(where:{addressContains($0,a)})
    }
}

final class WorkCancellation {
    private let lock=NSLock()
    private var cancelled=false
    func cancel(){lock.lock();cancelled=true;lock.unlock()}
    var isCancelled:Bool {lock.lock();defer{lock.unlock()};return cancelled}
}
