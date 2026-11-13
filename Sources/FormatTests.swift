import AppKit

func runFormatTests()throws->Int {
    var checks=0
    func check(_ condition:Bool,_ message:String)throws{guard condition else{throw JSONFailure.invalid("格式测试失败："+message,0)};checks += 1}
    let source=Data("\r\n{\"id\":900719925474099312345,\"id\":2,\"text\":\"a\\nb\"}\r\n\n{\"score\":1}\r\n".utf8)
    let lines=try JSONDocument.open(data:source,name:"fixture.jsonl")
    try check(lines.format == .jsonLines && lines.token(0).count==2,"JSONL exposes one array item per nonblank line")
    try check(try lines.fileData()==source,"unmodified JSONL retains exact original CRLF and blanks")
    let root=JSONNode(lines,0),id=root.children()[0].children()[0]
    try check(id.rawValue()=="900719925474099312345" && root.children()[0].children().count==3,"JSONL retains long numbers and duplicate keys")
    let score=root.children()[1].children()[0]
    let edit=try editedDocument(root:lines,target:lines,index:score.index,replacement:Data("42".utf8))
    let saved=try edit.document.fileData(),again=try JSONDocument.open(data:saved,name:"fixture.ndjson")
    try check(again.format == .jsonLines && JSONNode(again,0).children()[1].children()[0].rawValue()=="42","JSONL edit saves and reloads as JSONL")
    try check(String(decoding:saved,as:UTF8.self).split(separator:"\n").count==2,"saved JSONL has exactly one JSON value per line")
    let original=try edit.patch.applying(to:edit.document.data,reverse:true)
    let restored=try JSONDocument(data:original,name:lines.name,format:lines.format,originalLines:lines.originalLines,originalArray:lines.originalArray)
    try check(try restored.fileData()==source,"undo returns exact original JSONL file bytes")
    do{_=try editedDocument(root:lines,target:lines,index:0,replacement:Data("{}".utf8));try check(false,"JSONL root changed to object")}catch is JSONFailure{checks += 1}
    try check(try JSONDocument.open(data:Data("[1,2]\n".utf8),name:"one.jsonl").token(0).count==1,"a JSONL line can itself be an array")
    try check(try JSONDocument.open(data:Data("{\"a\":1}\n{\"b\":2}".utf8),name:"粘贴的 JSON").format == .jsonLines,"paste detects JSONL without a file extension")
    try check(try JSONDocument.open(data:Data("{\n\"a\":1\n}".utf8),name:"fixture.json").format == .json,"pretty JSON is not mistaken for JSONL")
    do{_=try JSONDocument.open(data:Data("{}\n{\"bad\":}\n".utf8),name:"bad.jsonl");try check(false,"invalid JSONL accepted")}catch{try check(error.localizedDescription.contains("第 2 行"),"JSONL error identifies original line")}
    let bitmap=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:2,pixelsHigh:2,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    let png=bitmap.representation(using:.png,properties:[:])!,base64=png.base64EncodedString()
    try check(detectedMode(base64) == .image,"plain Base64 PNG is recognized")
    try check(Base64Image.dataURL("data:image/jpeg;base64,"+base64)?.hasPrefix("data:image/png;base64,")==true,"image type comes from bytes rather than claimed MIME")
    try check(Base64Image.dataURL(base64.chunkedForTest()) != nil,"Base64 whitespace is accepted")
    try check(Base64Image.dataURL(Data("{\"a\":1}".utf8).base64EncodedString())==nil,"encoded JSON is not misidentified as an image")
    try check(Base64Image.dataURL("data:text/html;base64,"+base64)==nil,"nonimage Data URL is not rendered")
    try check(Base64Image.dataURL("data:image/png;base64,invalid!")==nil,"invalid image data is rejected")
    return checks
}
private extension String {func chunkedForTest()->String{enumerated().map{($0.offset>0 && $0.offset%24==0 ? "\n":"")+String($0.element)}.joined()}}
