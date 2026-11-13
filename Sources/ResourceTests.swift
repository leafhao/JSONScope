import Foundation

private final class ResourceFixtureProtocol:URLProtocol {
    static var status=200,mime="text/plain",body=Data(),declaredLength:Int?
    override class func canInit(with request:URLRequest)->Bool{request.url?.host=="resource.example.test"}
    override class func canonicalRequest(for request:URLRequest)->URLRequest{request}
    override func startLoading(){
        let response=HTTPURLResponse(url:request.url!,statusCode:Self.status,httpVersion:"HTTP/1.1",headerFields:["Content-Type":Self.mime,"Content-Length":String(Self.declaredLength ?? Self.body.count)])!
        client?.urlProtocol(self,didReceive:response,cacheStoragePolicy:.notAllowed)
        client?.urlProtocol(self,didLoad:Self.body);client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading(){}
}
func runResourceTests()throws->Int {
    var checks=0
    func check(_ condition:Bool,_ message:String)throws{guard condition else{throw JSONFailure.invalid("链接预览测试失败："+message,0)};checks += 1}
    let url=URL(string:"https://resource.example.test/ocr-result.txt")!
    try check(detectedMode(url.absoluteString) == .url,"TXT URL does not become an image")
    try check(detectedMode("https://example.test/api/data?format=json") == .url,"JSON endpoint stays URL until loaded")
    try check(detectedMode("https://example.test/") == .url,"website is not assumed to be an image")
    try check(detectedMode("https://example.test/photo.PNG?signature=123") == .image,"image extension still previews signed image")
    try check(detectedMode("https://example.test/photo.jpg/metadata.json") == .url,"image name in ancestor path does not identify resource as image")
    try check(webResourceURL("https:///missing-host")==nil,"URL requires a host")
    try check(webResourceURL("https://example.test/x\nother")==nil,"multiline strings are not URLs")
    let json=Data("[{\"id\":900719925474099312345,\"name\":\"测试\",\"nested\":\"{\\\"score\\\":1}\"}]".utf8)
    let decoded=try RemoteResource.decode(json,mime:"text/plain",url:url)
    try check(decoded.json==json && decoded.mode == .text,"TXT body recognized as JSON without changing original bytes")
    try check(decoded.text.contains("900719925474099312345") && decoded.text.contains("\n"),"remote JSON is formatted without losing integer precision")
    let tree=JSONNode(try JSONDocument(data:decoded.json!,name:"remote fixture"),0)
    try check(tree.children()[0].children()[2].embedded != nil,"loaded remote JSON supports nested string tree expansion")
    let plain=try RemoteResource.decode(Data("just text\nsecond line".utf8),mime:"text/plain",url:url)
    try check(plain.mode == .text && plain.json==nil,"ordinary TXT remains text")
    let html=try RemoteResource.decode(Data("<h1>标题</h1>".utf8),mime:"text/html",url:url)
    try check(html.mode == .html,"HTML recognized by response MIME")
    let markdown=try RemoteResource.decode(Data("# 标题\n\n**说明**".utf8),mime:"text/markdown",url:url)
    try check(markdown.mode == .markdown,"Markdown recognized by response MIME")
    let image=try RemoteResource.decode(Data([137,80,78,71,13,10,26,10,0]),mime:"application/octet-stream",url:url)
    try check(image.mode == .image && image.json==nil,"image magic works without an image URL extension")
    do{_=try RemoteResource.decode(Data([0,1,2,255]),mime:"application/octet-stream",url:url);try check(false,"binary accepted as text")}catch is RemoteResourceFailure{checks += 1}
    func load(status:Int,mime:String,body:Data,length:Int?=nil)throws->Result<RemoteResource,Error>{
        ResourceFixtureProtocol.status=status;ResourceFixtureProtocol.mime=mime;ResourceFixtureProtocol.body=body;ResourceFixtureProtocol.declaredLength=length
        let config=URLSessionConfiguration.ephemeral;config.protocolClasses=[ResourceFixtureProtocol.self]
        var result:Result<RemoteResource,Error>?
        let loader=RemoteResourceLoader(url:url,configuration:config){result=$0}
        let deadline=Date().addingTimeInterval(5)
        while result==nil && Date()<deadline{_=RunLoop.current.run(mode:.default,before:Date().addingTimeInterval(0.01))}
        guard let result else{loader.cancel();throw JSONFailure.invalid("URL fixture timed out",0)}
        return result
    }
    let loaded=try load(status:200,mime:"text/plain",body:json).get()
    try check(loaded.json==json,"network response body determines type")
    if case .failure(let error)=try load(status:404,mime:"text/html",body:Data("not found".utf8)){try check(error is RemoteResourceFailure,"HTTP errors are reported without rendering an error page")}else{try check(false,"HTTP error accepted")}
    if case .failure(let error)=try load(status:200,mime:"text/plain",body:Data(),length:RemoteResourceLoader.limit+1){try check(error is RemoteResourceFailure,"large response is rejected from headers")}else{try check(false,"large resource accepted")}
    let loadedImage=try load(status:200,mime:"image/png",body:Data()).get()
    try check(loadedImage.mode == .image,"extensionless image response gets image preview")
    return checks
}
