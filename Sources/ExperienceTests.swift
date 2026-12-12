import Foundation

func runExperienceTests()throws->Int {
    var checks=0
    func check(_ condition:Bool,_ message:String)throws{if !condition{throw JSONFailure.invalid("体验测试失败："+message,0)};checks += 1}
    func document(_ text:String)throws->JSONDocument{try JSONDocument(data:Data(text.utf8),name:"experience fixture")}
    let source="{\"correct\":{\"data\":[{\"debugInfos\":[{\"key\":\"ruleFlag\",\"value\":[false]},{\"key\":\"llmSameFlag\",\"value\":[1]},{\"key\":\"doubaoInput\",\"value\":[null]}]}]},\"longId\":900719925474099312345}"
    let d=try document(source),r=JSONNode(d,0),plan=PreparedTree(r)
    var visible:[JSONNode]=[]
    func walk(_ n:JSONNode){visible.append(n);if plan.expansions.contains(n.identity){for c in n.children(){walk(c)}}}
    walk(r)
    try check(visible.contains{$0.label=="key" && $0.decodedValue()=="ruleFlag"},"debug objects are open by default")
    try check(visible.contains{$0.token.kind==J_BOOL && $0.rawValue()=="false"},"nested singleton false is visible")
    try check(visible.contains{$0.token.kind==J_NULL},"null is visible without clicking each item")
    let debug=visible.first{$0.label=="debugInfos"}!,first=debug.children()[0]
    try check(first.inlineSummary(expanded:false).contains("ruleFlag") && first.inlineSummary(expanded:false).contains("false"),"collapsed key-value object has useful summary")
    try check(first.inlineSummary(expanded:true).isEmpty,"expanded container does not repeat content")
    for n in visible{try check(n.address==n.document.address(n.index),"cached address agrees with source token address")}
    let grouped=JSONNode(try document("["+(0..<1300).map(String.init).joined(separator:",")+"]"),0)
    let group=grouped.children()[2],item=group.children()[250]
    try check(item.address==[.member(1250,nil)],"grouped array identity uses original index")
    try check(group.identity != grouped.identity,"virtual groups have separate identities")
    var projection=SearchProjection();projection.include(item.address,branch:false)
    try check(projection.allows(grouped) && projection.allows(group) && projection.allows(item),"filtered tree keeps ancestor and correct array group")
    try check(!projection.allows(grouped.children()[0]),"filtered tree omits unrelated array groups")
    let inner="{\"a\":1,\"b\":\"original\",\"id\":9007199254740993123}",middle="{\"body\":"+String(decoding:try quotedJSON(inner),as:UTF8.self)+"}"
    let nested=try document("{\"payload\":"+String(decoding:try quotedJSON(middle),as:UTF8.self)+",\"keep\":1.2300e50}")
    let payload=JSONNode(nested,0).children()[0],body=payload.children()[0],a=body.children()[0],b=body.children()[1]
    try check(a.address==a.document.address(a.index),"address retains both string parsing boundaries")
    let scoped=SearchProjection.find("ORIGINAL",in:nested,branch:body.address,cancellation:WorkCancellation())
    try check(scoped.matches==[b.address],"branch search preserves nested string boundaries")
    let leafOnly=SearchProjection.find("original",in:nested,branch:a.address,cancellation:WorkCancellation())
    try check(leafOnly.matches.isEmpty,"branch search excludes sibling text")
    let late=SearchProjection.find("1250",in:grouped.document,branch:[],cancellation:WorkCancellation())
    try check(late.matches==[item.address] && late.allows(group),"search uses source ordinals beyond virtual groups")
    let repeated=try document(#"[{"id":1,"id":2},{"id":3}]"#)
    let ids=SearchProjection.find("id",in:repeated,branch:nil,cancellation:WorkCancellation())
    try check(ids.matches.count==3 && ids.matches.contains([.member(0,nil),.member(1,"id")]),"duplicate field ordinals are distinct")
    let cancelled=WorkCancellation()
    cancelled.cancel()
    try check(SearchProjection.find("id",in:repeated,branch:nil,cancellation:cancelled).matches.isEmpty,"cancelled scan stops immediately")
    var da=NodeDraft(node:a,text:a.rawValue());da.text="42"
    var db=NodeDraft(node:b,text:b.rawValue());db.text=String(decoding:try quotedJSON("你好\n\"new\""),as:UTF8.self)
    let batch=try applyDraftBatch([da,db],to:nested)
    let aa=batch.document.locate(a.address)!,bb=batch.document.locate(b.address)!
    try check(aa.0.raw(aa.1)=="42" && bb.0.string(bb.1)=="你好\n\"new\"","multiple disjoint drafts write through nested string layers")
    try check(JSONNode(batch.document,0).children()[0].isString,"outer JSON stays a string")
    try check(String(decoding:batch.document.data,as:UTF8.self).contains("1.2300e50"),"untouched numeric spelling retained")
    let record=EditRecord(patches:batch.patches,beforeRevision:UUID(),afterRevision:UUID(),address:a.address)
    let restored=try record.applying(to:batch.document.data,reverse:true)
    try check(restored==nested.data,"multi-draft undo reverses patches in reverse order, exact bytes")
    try check(try record.applying(to:restored,reverse:false)==batch.document.data,"multi-draft redo applies original order")
    var invalid=db;invalid.text="{\"bad\":}"
    do{_=try applyDraftBatch([da,invalid],to:nested);throw JSONFailure.invalid("accepted invalid batch",0)}catch let e as DraftFailure{try check(e.identity==db.identity,"invalid draft identifies exact node")}
    try check(nested.locate(a.address)!.0.raw(nested.locate(a.address)!.1)=="1","failed batch does not partially mutate original")
    var outer=NodeDraft(node:payload,text:payload.rawValue());outer.text="{}"
    do{_=try applyDraftBatch([outer,da],to:nested);throw JSONFailure.invalid("accepted overlap",0)}catch is DraftFailure{checks += 1}
    do{_=try applyDraftBatch([da],to:batch.document);throw JSONFailure.invalid("accepted stale draft",0)}catch is DraftFailure{checks += 1}
    let unchanged=NodeDraft(node:JSONNode(d,0),text:prettyJSON(source))
    try check(try applyDraftBatch([unchanged],to:d).patches.isEmpty,"opening an editor does not reformat unchanged source on save")
    var parsed=NodeDraft(node:body,text:prettyJSON(inner),mode:.parsed);parsed.text="{\"a\":99,\"id\":9007199254740993123}"
    let parsedBatch=try applyDraftBatch([parsed],to:nested)
    let editedBody=JSONNode(parsedBatch.document,0).children()[0].children()[0]
    try check(editedBody.isString && editedBody.children()[0].rawValue()=="99","parsed edit explicitly preserves String type")
    var text=NodeDraft(node:b,text:b.decodedValue(),mode:.text);text.text="null"
    let textBatch=try applyDraftBatch([text],to:nested),textNode=textBatch.document.locate(b.address)!
    try check(textNode.0.token(textNode.1).kind==J_STRING && textNode.0.string(textNode.1)=="null","text mode stays string")
    let freshGrouped=JSONNode(try document("["+(0..<1300).map(String.init).joined(separator:",")+"]"),0)
    let initial=PreparedTree.initial(freshGrouped)
    try check(initial.visited<=256 && !initial.complete,"opening a large tree prepares only the first screen")
    let dense="["+Array(repeating:"123",count:20_000).joined(separator:",")+"]"
    let bounded=prettyJSON(dense,outputLimit:1501)
    try check(bounded.utf8.count>=1501 && bounded.utf8.count<1510 && prettyJSON(dense).hasPrefix(bounded),"preview formatting stops at its output budget")
    let small=PreparedTree(freshGrouped,budget:12)
    try check(!freshGrouped.children()[1].childrenPrepared,"progressive preparation does not materialize every array group")
    try check(small.visited==12,"initial overview respects work budget for progressive expansion")
    for name in CommandLine.arguments.filter({$0.hasSuffix(".json") && !$0.hasPrefix("--")}) {
        let data=try Data(contentsOf:URL(fileURLWithPath:name)),doc=try JSONDocument(data:data,name:"real sample")
        let tree=PreparedTree(JSONNode(doc,0),budget:12_000)
        try check(tree.visited>100,"real sample overview prepares nested values")
    }
    return checks
}
