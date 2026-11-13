import Foundation

func runSelfTests(){
    var passed=0
    func check(_ condition:@autoclosure()->Bool,_ message:String){if !condition(){fputs("FAIL: \(message)\n",stderr);exit(1)};passed += 1}
    func doc(_ text:String)throws->JSONDocument{try JSONDocument(data:Data(text.utf8),name:"test")}
    do{
        let exact="{\"id\":9007199254740993123456789,\"id\":2,\"n\":1.2300e+50,\"text\":\"00123\"}"
        let d=try doc(exact),root=JSONNode(d,0),children=root.children()
        check(children.count==4,"duplicate keys retained")
        check(children[0].rawValue()=="9007199254740993123456789","large integer exact")
        check(children[2].rawValue()=="1.2300e+50","number spelling exact")
        check(children[3].embedded==nil && children[3].decodedValue()=="00123","numeric strings stay strings")
        check(d.raw(0)==exact,"original bytes retained")
        _=try doc(prettyJSON(exact));passed += 1
        for text in ["{\"a\":}","[1,]","{\"a\":1,}","01","true false","[1e]","\"\\x\"","{\"x\":\"\n\"}"] {
            do{_=try doc(text);check(false,"invalid accepted: \(text)")}catch{passed += 1}
        }
        let unicode=try doc("{\"中文\":\"你好\\n\\uD83D\\uDE00\"}")
        check(JSONNode(unicode,0).children()[0].decodedValue()=="你好\n😀","Chinese, escapes and surrogate pair")
        let deep="{\"payload\":\"{\\\"nested\\\":\\\"{\\\\\\\"answer\\\\\\\":42}\\\"}\"}"
        let a=JSONNode(try doc(deep),0).children()[0]
        check(a.embedded != nil,"first embedded JSON")
        let b=a.children()[0]
        check(b.embedded != nil && b.children()[0].rawValue()=="42","recursive embedded JSON")
        check(b.children()[0].path=="$.payload.nested.answer","nested logical path")
        let quoted=String(data:try JSONEncoder().encode("{\"a\":1}"),encoding:.utf8)!
        let double=String(data:try JSONEncoder().encode(quoted),encoding:.utf8)!
        let doubleDocument=try doc(double)
        check(JSONNode(doubleDocument,0).children()[0].rawValue()=="1","multiply stringified root")
        let items=(0..<1300).map(String.init).joined(separator:",")
        let grouped=JSONNode(try doc("["+items+"]"),0).children()
        check(grouped.count==3 && grouped[1].children()[0].rawValue()=="500","large array grouping")
        check(grouped[1].children()[0].path=="$[500]","group paths preserve original indexes")
        check(detectedMode("https://example.com/a?signature=123") == .url,"extensionless URL is not assumed to be an image")
        passed += try runResourceTests()
        passed += try runFormatTests()
        check(detectedMode("<p>题干</p>") == .html,"HTML detection")
        check(detectedMode("## 说明\n**内容**") == .markdown,"Markdown detection")
        check(detectedMode("解答 $\\sqrt{3}$") == .markdown,"math detection")
        check(detectedMode("a < 2 > 1") == .text,"comparison symbols aren't HTML")
        var samples:[[String:Any]]=[]
        let names=CommandLine.arguments.filter{$0.hasSuffix(".json") && !$0.hasPrefix("--")}
        for name in names {
            let url=URL(fileURLWithPath:name),s=try JSONDocument(data:Data(contentsOf:url,options:.mappedIfSafe),name:url.lastPathComponent)
            let r=JSONNode(s,0);var embedded=0,html=0,md=0,images=0,nodes=0
            func walk(_ node:JSONNode){
                nodes += 1
                if node.embedded != nil{embedded += 1}
                else if node.isString{switch detectedMode(node.decodedValue()){case .html:html += 1;case .markdown:md += 1;case .image:images += 1;default:break}}
                if node.expandable{for child in node.children(){walk(child)}}
            }
            walk(r)
            if url.lastPathComponent.contains("#request"){
                let info=r.children().first{$0.label=="requestInfo"}!
                let body=info.children().first{$0.label=="requestBody"}!
                check(info.embedded != nil && body.embedded != nil,"requestInfo → requestBody auto unwrap")
                check(body.children().contains{$0.label=="images"},"nested request images accessible")
            }
            if url.lastPathComponent.contains("#response") {check(html>0 && md>0 && images>0,"response rich content detected")}
            let ocr=OCRExtractor.make(r,references:OCRExtractor.references(r))
            samples.append(["file":url.lastPathComponent,"bytes":s.data.count,"indexTokens":s.count,"parseSeconds":s.elapsed,"visitedNodes":nodes,"embeddedJSON":embedded,"html":html,"markdown":md,"imageURL":images,"ocrRegions":ocr?.regions.count ?? 0])
        }
        if CommandLine.arguments.contains("--benchmark") {
            let file=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".json")
            defer{try? FileManager.default.removeItem(at:file)}
            FileManager.default.createFile(atPath:file.path,contents:nil)
            let handle=try FileHandle(forWritingTo:file);try handle.write(contentsOf:Data("[".utf8))
            let row="{\"id\":9007199254740993123,\"body\":\""+String(repeating:"x",count:4000)+"\",\"nested\":\"{\\\"score\\\":1}\"}"
            let chunk=Data((row+",").utf8);let n=100_000_000/chunk.count
            for _ in 0..<n{try handle.write(contentsOf:chunk)}
            try handle.write(contentsOf:Data((row+"]").utf8));try handle.close()
            let s=try JSONDocument(data:Data(contentsOf:file,options:.mappedIfSafe),name:"100MB synthetic")
            let start=CFAbsoluteTimeGetCurrent();let r=JSONNode(s,0);let groups=r.children();let first=groups[0].children()[0]
            check(first.children()[0].rawValue()=="9007199254740993123","100MB long ID preserved")
            let expandSeconds=CFAbsoluteTimeGetCurrent()-start
            let editStart=CFAbsoluteTimeGetCurrent(),target=first.children()[0]
            let changed=try editedDocument(root:s,target:target.document,index:target.index,replacement:Data("9007199254740993124".utf8))
            check(JSONNode(changed.document,0).children()[0].children()[0].children()[0].rawValue()=="9007199254740993124","100MB field edit preserves long integer")
            let restored=try changed.patch.applying(to:changed.document.data,reverse:true)
            check(restored==s.data,"100MB edit exact undo")
            samples.append(["file":"100MB synthetic (not user data)","bytes":s.data.count,"indexTokens":s.count,"parseSeconds":s.elapsed,"firstExpandSeconds":expandSeconds,"editAndUndoSeconds":CFAbsoluteTimeGetCurrent()-editStart,"groups":groups.count])
        }
        passed += try runEditTests()
        passed += try runExperienceTests()
        let result:[String:Any]=["passed":passed,"samples":samples]
        let output=try JSONSerialization.data(withJSONObject:result,options:[.prettyPrinted,.sortedKeys]);print(String(decoding:output,as:UTF8.self))
    }catch{fputs("FAIL: \(error)\n",stderr);exit(1)}
}
