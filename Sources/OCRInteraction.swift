import AppKit

extension ViewerController {
    func imageReferences()->[String:String] {
        if let root{externalImageReferences.merge(OCRExtractor.references(root),uniquingKeysWith:{$1})}
        return externalImageReferences
    }
    func selectOCRRegion(_ index:Int){
        guard let ocr=currentOCR,ocr.regions.indices.contains(index),let node=canonicalNode(ocr.regions[index].identity,reveal:true) else{return}
        suppressSelection=true;let row=outline.row(forItem:node)
        if row>=0{outline.selectRowIndexes(IndexSet(integer:row),byExtendingSelection:false);outline.scrollRowToVisible(row)}
        suppressSelection=false;currentNode=node;refreshBreadcrumbs();refreshPathMenu();addHistory(node.identity);updateDocumentState()
        status.stringValue="已定位 OCR 区域对应的 JSON · 可切换原始值查看或编辑"
    }
    @objc func attachOCRImage(){
        guard currentOCR != nil,let window else{return}
        let panel=NSOpenPanel();panel.allowedContentTypes=[.image];panel.beginSheetModal(for:window){[weak self] response in
            guard response == .OK,let url=panel.url else{return}
            DispatchQueue.global(qos:.userInitiated).async{
                guard let attrs=try? FileManager.default.attributesOfItem(atPath:url.path),(attrs[.size] as? NSNumber)?.intValue ?? Int.max<=100_000_000,let data=try? Data(contentsOf:url),let image=Base64Image.dataURL(data.base64EncodedString()) else{return}
                DispatchQueue.main.async{guard let self,var ocr=self.currentOCR else{return};let page=ocr.selectedPage ?? ocr.pages.first?["id"] as? String;for i in ocr.pages.indices where ocr.pages[i]["id"] as? String==page{ocr.pages[i]["image"]=image};self.currentOCR=ocr;self.setPayload(ocr.payload());self.status.stringValue="已为当前页在本地关联图片 · 原 JSON 不变"}
            }
        }
    }
}
