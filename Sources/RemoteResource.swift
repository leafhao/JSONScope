import Foundation

enum RemoteResourceFailure:LocalizedError {
    case status(Int),tooLarge,binary
    var errorDescription:String? {
        switch self {
        case .status(let status):return "服务器返回 HTTP \(status)。可在浏览器检查链接是否过期或需要认证。"
        case .tooLarge:return "链接内容超过 100 MB，已停止读取。可先下载文件再打开。"
        case .binary:return "这个链接不是可预览的图片或文本。可在浏览器中打开或下载。"
        }
    }
}
struct RemoteResource {
    let mode:ContentMode
    let text:String
    let json:Data?
    let bytes:Int
    static func isImage(_ data:Data,mime:String)->Bool {
        if mime.lowercased().hasPrefix("image/"){return true}
        let b=Array(data.prefix(16))
        if b.starts(with:[137,80,78,71,13,10,26,10]) || b.starts(with:[255,216,255]) || b.starts(with:Array("GIF8".utf8)){return true}
        if b.count>=12,String(decoding:b[0..<4],as:UTF8.self)=="RIFF",String(decoding:b[8..<12],as:UTF8.self)=="WEBP"{return true}
        return false
    }
    static func decode(_ data:Data,mime:String,url:URL)throws->RemoteResource {
        if isImage(data,mime:mime){return RemoteResource(mode:.image,text:url.absoluteString,json:nil,bytes:data.count)}
        if let doc=try? JSONDocument.open(data:data,name:url.lastPathComponent) {
            let limit=1_500_000,raw=doc.raw(0,limit:limit)
            var text=doc.data.count>limit ? raw:prettyJSON(raw)
            let truncated=text.utf8.count>limit || data.count>limit
            if text.utf8.count>limit{text=String(decoding:text.utf8.prefix(limit),as:UTF8.self)}
            if truncated{text += "\n\n… 预览已截断，选择「作为 JSON 打开」查看完整内容。"}
            return RemoteResource(mode:.text,text:text,json:data,bytes:data.count)
        }
        let b=Array(data.prefix(2)),utf16=b==[255,254] || b==[254,255]
        guard let text=String(data:data,encoding:utf16 ? .utf16:.utf8),!text.contains("\0") else{throw RemoteResourceFailure.binary}
        var sample=String(decoding:text.utf8.prefix(1_500_000),as:UTF8.self)
        if text.utf8.count>1_500_000{sample += "\n\n… 文本预览已截断；可在浏览器下载完整文件。"}
        let kind=mime.lowercased().split(separator:";").first.map(String.init) ?? ""
        let mode:ContentMode
        if kind=="text/html" || kind=="application/xhtml+xml"{mode = .html}
        else if kind=="text/markdown" || ["md","markdown"].contains(url.pathExtension.lowercased()){mode = .markdown}
        else {
            let inferred=detectedMode(sample)
            mode=[ContentMode.html,.markdown].contains(inferred) ? inferred:.text
        }
        return RemoteResource(mode:mode,text:sample,json:nil,bytes:data.count)
    }
}

/// A user-initiated, bounded request. No disk cache, shared cookies or viewing history.
final class RemoteResourceLoader:NSObject,URLSessionDataDelegate {
    static let limit=100_000_000
    private let lock=NSLock()
    private var finished=false,data=Data(),response:HTTPURLResponse?
    private var completion:((Result<RemoteResource,Error>)->Void)?
    private var session:URLSession?,task:URLSessionDataTask?
    private let url:URL
    init(url:URL,configuration:URLSessionConfiguration = .ephemeral,completion:@escaping(Result<RemoteResource,Error>)->Void){
        self.url=url;self.completion=completion;super.init()
        configuration.urlCache=nil;configuration.httpCookieStorage=nil;configuration.httpShouldSetCookies=false;configuration.requestCachePolicy = .reloadIgnoringLocalCacheData;configuration.timeoutIntervalForRequest=20;configuration.timeoutIntervalForResource=60
        let queue=OperationQueue();queue.maxConcurrentOperationCount=1
        let session=URLSession(configuration:configuration,delegate:self,delegateQueue:queue);self.session=session
        var request=URLRequest(url:url);request.setValue("application/json, text/plain, text/markdown, text/html, image/*;q=0.8, */*;q=0.5",forHTTPHeaderField:"Accept")
        let task=session.dataTask(with:request);self.task=task;task.resume()
    }
    func cancel(){finish(.failure(URLError(.cancelled)))}
    private var isFinished:Bool{lock.lock();defer{lock.unlock()};return finished}
    private func finish(_ result:Result<RemoteResource,Error>){
        lock.lock();guard !finished else{lock.unlock();return};finished=true;let callback=completion;completion=nil;lock.unlock()
        task?.cancel();session?.invalidateAndCancel()
        DispatchQueue.main.async{callback?(result)}
    }
    func urlSession(_ session:URLSession,dataTask:URLSessionDataTask,didReceive response:URLResponse,completionHandler:@escaping(URLSession.ResponseDisposition)->Void){
        guard !isFinished else{completionHandler(.cancel);return}
        guard let response=response as? HTTPURLResponse else{completionHandler(.cancel);finish(.failure(URLError(.badServerResponse)));return}
        self.response=response
        guard (200..<300).contains(response.statusCode) else{completionHandler(.cancel);finish(.failure(RemoteResourceFailure.status(response.statusCode)));return}
        if RemoteResource.isImage(Data(),mime:response.mimeType ?? "") {
            completionHandler(.cancel);finish(.success(RemoteResource(mode:.image,text:url.absoluteString,json:nil,bytes:0)));return
        }
        guard response.expectedContentLength<=Int64(Self.limit) else{completionHandler(.cancel);finish(.failure(RemoteResourceFailure.tooLarge));return}
        completionHandler(.allow)
    }
    func urlSession(_ session:URLSession,dataTask:URLSessionDataTask,didReceive chunk:Data){
        guard !isFinished else{return}
        if data.isEmpty,RemoteResource.isImage(chunk,mime:""){finish(.success(RemoteResource(mode:.image,text:url.absoluteString,json:nil,bytes:0)));return}
        guard chunk.count<=Self.limit-data.count else{finish(.failure(RemoteResourceFailure.tooLarge));return};data.append(chunk)
    }
    func urlSession(_ session:URLSession,task:URLSessionTask,didCompleteWithError error:Error?){
        guard !isFinished else{return}
        if let error{finish(.failure(error));return}
        finish(Result{try RemoteResource.decode(data,mime:response?.mimeType ?? "",url:url)})
    }
}
