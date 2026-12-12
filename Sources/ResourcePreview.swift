import AppKit

extension ViewerController {
    @objc func openResource(){if let url=currentResourceURL{NSWorkspace.shared.open(url)}}
    @objc func openResourceJSON(){guard let data=remoteJSON else{return};onOpenData?(data,remoteName)}
    @objc func loadResource(){
        if resourceLoading {
            resourceRequestID=UUID();remoteRequest?.cancel();remoteRequest=nil;resourceLoading=false;loadResourceButton.title="重新加载";status.stringValue="已取消链接加载";return
        }
        guard let url=currentResourceURL,let node=currentNode,tabs.selectedSegment==0 else{return}
        expandTextButton.isHidden=true
        let generation=previewGeneration,identity=node.identity,requestID=UUID();resourceRequestID=requestID
        remoteJSON=nil;openResourceJSONButton.isHidden=true;resourceLoading=true;loadResourceButton.title="取消加载";status.stringValue="正在读取链接内容…"
        remoteRequest=RemoteResourceLoader(url:url){[weak self] result in
            guard let self,self.previewGeneration==generation,self.currentNode?.identity==identity,self.resourceRequestID==requestID,self.resourceLoading,self.currentResourceURL==url else{return}
            self.remoteRequest=nil;self.resourceLoading=false;self.loadResourceButton.title="重新加载"
            switch result {
            case .failure(let error):
                self.status.stringValue="链接加载失败："+error.localizedDescription
                self.imageTools.isHidden=true;self.currentImageURL=nil;self.previewMode = .url;self.previewText=url.absoluteString
                self.setRawText(url.absoluteString+"\n\n"+error.localizedDescription);self.web.isHidden=true;self.rawScroll.isHidden=false
            case .success(let resource):
                self.remoteJSON=resource.json;self.openResourceJSONButton.isHidden=resource.json==nil
                self.remoteName=url.lastPathComponent.isEmpty ? "链接中的 JSON":url.lastPathComponent
                if !["json","jsonl","ndjson"].contains((self.remoteName as NSString).pathExtension.lowercased()){self.remoteName=(self.remoteName as NSString).deletingPathExtension+".json"}
                self.previewText=resource.text;self.previewMode=resource.mode
                self.rawText.canBeginEdit=false
                let kind=resource.json != nil ? "JSON":resource.mode.rawValue
                self.details.stringValue="链接内容 · "+kind+(resource.bytes>0 ? " · "+ByteCountFormatter.string(fromByteCount:Int64(resource.bytes),countStyle:.file):"")+" · 只读"
                if resource.mode == .text {
                    self.showTextPreview(resource.text,highlight:resource.json != nil);self.web.isHidden=true;self.rawScroll.isHidden=false
                }else{
                    self.web.isHidden=false;self.rawScroll.isHidden=true;self.setPayload(["mode":resource.mode == .image ? "image":resource.mode.rawValue.lowercased(),"text":resource.text])
                }
                self.imageTools.isHidden=resource.mode != .image
                if resource.mode == .image{self.currentImageURL=url;self.imageZoom=100}
                self.status.stringValue=resource.json != nil ? "已按实际内容识别为 JSON · 可单独打开并展开查看":"已加载链接内容 · 原始值仍保留 URL"
            }
        }
    }
    func windowWillClose(_ notification:Notification){
        loadGeneration += 1;previewGeneration += 1;searchGeneration += 1;overviewGeneration += 1
        visibleExpansionTask?.cancel();searchTask?.cancel();searchCancellation?.cancel();previewQueue.cancelAllOperations()
        remoteRequest?.cancel();remoteRequest=nil
    }
}
