import Foundation

func runEditTests()throws->Int {
    var count=0
    func check(_ condition:Bool,_ name:String)throws{guard condition else{throw JSONFailure.invalid("测试失败："+name,0)};count += 1}
    func doc(_ text:String)throws->JSONDocument{try JSONDocument(data:Data(text.utf8),name:"edit test")}
    let raw=" \n{\"id\":9007199254740993123456789, \"id\":2, \"n\":1.2300e+50,\"a/b~c\":{\"\": [true,\"原文\"]}}\n"
    let d=try doc(raw),children=JSONNode(d,0).children()
    let patch=try editedDocument(root:d,target:d,index:children[1].index,replacement:Data("42".utf8))
    try check(String(decoding:patch.document.data,as:UTF8.self)==raw.replacingOccurrences(of:"\"id\":2",with:"\"id\":42"),"byte replacement retains duplicate keys, number precision and whitespace")
    try check(try patch.patch.applying(to:patch.document.data,reverse:true)==d.data,"undo restores exact source bytes")
    try check(try patch.patch.applying(to:d.data)==patch.document.data,"redo restores edited bytes")
    do{_=try editedDocument(root:d,target:d,index:0,replacement:Data("{\"a\":}".utf8));throw JSONFailure.invalid("invalid edit accepted",0)}catch JSONFailure.invalid(let message,_) {try check(message != "invalid edit accepted","invalid JSON rejected")}
    let leaf=children[3].children()[0].children()[1],paths=NodePaths(leaf)
    try check(paths.pointer=="/a~1b~0c//1","RFC6901 escaping and empty keys")
    try check(paths.jsonPath=="$[\"a/b~c\"][\"\"][1]","JSONPath special keys")
    try check(paths.javascript=="data[\"a/b~c\"][\"\"][1]" && paths.python==paths.javascript,"language expressions")
    try check(d.locate(d.address(leaf.index))?.1==leaf.index,"ordinal address locates exact node")
    let stringEdit=try editedDocument(root:d,target:d,index:leaf.index,replacement:quotedJSON("null\n\"你好😀\""))
    let (editedDoc,editedIndex)=stringEdit.document.locate(d.address(leaf.index))!
    try check(editedDoc.token(editedIndex).kind==J_STRING && editedDoc.string(editedIndex)=="null\n\"你好😀\"","text edit stays a string and escapes correctly")
    let inner=" \n{\"nested\":\"{\\\"v\\\":42,\\\"id\\\":9007199254740993123}\"}\t"
    let outer=try doc("{\"payload\":"+String(decoding:quotedJSON(inner),as:UTF8.self)+",\"keep\":1.2300e50}")
    let a=JSONNode(outer,0).children()[0],b=a.children()[0],v=b.children()[0]
    let deep=try editedDocument(root:outer,target:v.document,index:v.index,replacement:Data("100".utf8))
    let a2=JSONNode(deep.document,0).children()[0],b2=a2.children()[0]
    try check(a2.isString && b2.isString && b2.children()[0].rawValue()=="100","two nested JSON strings edit and preserve string types")
    try check(a2.decodedValue().hasPrefix(" \n{") && a2.decodedValue().hasSuffix("\t"),"embedded leading and trailing whitespace retained")
    try check(b2.children()[1].rawValue()=="9007199254740993123","nested large integer retained")
    try check(try deep.patch.applying(to:deep.document.data,reverse:true)==outer.data,"nested edit undo restores all escaping exactly")
    let p=NodePaths(v)
    try check(p.javascript=="JSON.parse(JSON.parse(data.payload).nested).v","JS crosses nested strings")
    try check(p.python=="json.loads(json.loads(data[\"payload\"])[\"nested\"])[\"v\"]","Python crosses nested strings")
    try check(p.jsonPath=="$.v" && p.pointer=="/v" && p.logical.contains("→"),"physical paths don't claim to traverse string values")
    try check(deep.document.locate(v.document.address(v.index)).map{$0.0.raw($0.1)=="100"} ?? false,"nested address resolves")
    let twice=try doc(String(decoding:quotedJSON(" \n"+String(decoding:quotedJSON("\t{\"x\":1}\n"),as:UTF8.self)+"\t"),as:UTF8.self))
    let twiceLeaf=JSONNode(twice,0).children()[0]
    let changed=try editedDocument(root:twice,target:twiceLeaf.document,index:twiceLeaf.index,replacement:Data("2".utf8))
    try check(JSONNode(changed.document,0).children()[0].rawValue()=="2","multiply quoted root edit")
    try check(NodePaths(twiceLeaf).javascript=="JSON.parse(JSON.parse(data)).x","multiply quoted expression")
    try check(try changed.patch.applying(to:changed.document.data,reverse:true)==twice.data,"multiply quoted undo")
    let array=try doc("["+(0..<1300).map(String.init).joined(separator:",")+"]")
    let grouped=JSONNode(array,0).children()[2].children()[250]
    try check(NodePaths(grouped).pointer=="/1250" && NodePaths(grouped).javascript=="data[1250]","grouped array paths use original ordinal")
    let object=try editedDocument(root:d,target:d,index:0,replacement:Data("{\"new\":[1,true,null]}".utf8))
    try check(JSONNode(object.document,0).children()[0].children().count==3,"whole container can add and remove fields")
    let temp=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".json")
    defer{try? FileManager.default.removeItem(at:temp)}
    let originalDigest=try DocumentFileStore.write(d.data,to:temp,expectedDigest:nil)
    let savedDigest=try DocumentFileStore.write(patch.document.data,to:temp,expectedDigest:originalDigest)
    try check(savedDigest==DocumentFileStore.digest(try Data(contentsOf:temp)),"atomic save writes exact edited bytes")
    let external=Data("{\"external\":true}".utf8);try external.write(to:temp)
    do{_=try DocumentFileStore.write(d.data,to:temp,expectedDigest:savedDigest);throw JSONFailure.invalid("conflict ignored",0)}catch JSONFailure.invalid(let message,_) {try check(message != "conflict ignored","external edits prevent overwrite")}
    try check(try Data(contentsOf:temp)==external,"conflict keeps external bytes intact")
    // Runnable path fixtures contain only synthetic data, never user content.
    let odd=try doc("{\"q\\\"\\\\\\n😀\":{\"x\":1}}")
    let oddLeaf=JSONNode(odd,0).children()[0].children()[0]
    let fixtures:[[String:Any]]=[
        ["json":String(decoding:outer.data,as:UTF8.self),"js":p.javascript,"python":p.python,"value":42],
        ["json":String(decoding:twice.data,as:UTF8.self),"js":NodePaths(twiceLeaf).javascript,"python":NodePaths(twiceLeaf).python,"value":1],
        ["json":String(decoding:odd.data,as:UTF8.self),"js":NodePaths(oddLeaf).javascript,"python":NodePaths(oddLeaf).python,"value":1]
    ]
    if let output=CommandLine.arguments.first(where:{$0.hasPrefix("--path-fixtures=")}) {
        try JSONSerialization.data(withJSONObject:fixtures).write(to:URL(fileURLWithPath:String(output.dropFirst("--path-fixtures=".count))))
    }
    for name in CommandLine.arguments.filter({$0.hasSuffix(".json") && !$0.hasPrefix("--")}) {
        let s=try JSONDocument(data:Data(contentsOf:URL(fileURLWithPath:name)),name:"sample")
        func choose(_ n:JSONNode,_ depth:Int)->JSONNode? {
            if depth>=2 && !n.expandable && n.token.kind==J_STRING{return n}
            for c in n.children(){if let found=choose(c,depth+1){return found}};return nil
        }
        if let n=choose(JSONNode(s,0),0) {
            let result=try editedDocument(root:s,target:n.document,index:n.index,replacement:quotedJSON("编辑验证"))
            let resolved=result.document.locate(n.document.address(n.index))!
            try check(resolved.0.string(resolved.1)=="编辑验证","real sample in-memory edit")
            try check(try result.patch.applying(to:result.document.data,reverse:true)==s.data,"real sample exact undo")
        }
    }
    return count
}
