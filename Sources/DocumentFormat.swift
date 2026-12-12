import Foundation

enum DocumentFormat {case json,jsonLines}
extension JSONDocument {
    static func open(data:Data,name:String)throws->JSONDocument {
        let lines=["jsonl","ndjson"].contains((name as NSString).pathExtension.lowercased())
        if !lines,let document=try? JSONDocument(data:data,name:name){return document}
        var array=Data([91]),start=0,line=0,records=0
        array.reserveCapacity(data.count)
        try data.withUnsafeBytes { buffer in
            let bytes=buffer.bindMemory(to:UInt8.self)
            func appendLine(_ end:Int)throws {
                line += 1
                var a=start,b=end
                if a==0,bytes.starts(with:[239,187,191]){a=3}
                while a<b && [UInt8(32),9,13].contains(bytes[a]){a += 1}
                while b>a && [UInt8(32),9,13].contains(bytes[b-1]){b -= 1}
                guard a<b,let base=bytes.baseAddress else{return}
                // Validate straight from the input buffer, retaining source-line diagnostics.
                let record=js_index(base+a,b-a)
                defer{js_free(record)}
                if let error=record.error{
                    let cause=JSONFailure.invalid(String(cString:error),Int(record.error_offset))
                    throw JSONFailure.invalid("JSONL 第 \(line) 行不是有效 JSON："+cause.localizedDescription,a)
                }
                if records>0{array.append(44)}
                array.append(base+a,count:b-a)
                records += 1
            }
            for p in bytes.indices where bytes[p]==10{try appendLine(p);start=p+1}
            if start<bytes.count{try appendLine(bytes.count)}
        }
        guard lines || records>=2 else{return try JSONDocument(data:data,name:name)}
        array.append(93)
        return try JSONDocument(data:array,name:name,format:.jsonLines,originalLines:data,originalArray:array)
    }
    func fileData()throws->Data {
        guard format == .jsonLines else{return data}
        if let originalArray,let originalLines,data==originalArray{return originalLines}
        guard token(0).kind==J_ARRAY else{throw JSONFailure.invalid("JSONL 根节点必须保留为记录数组",0)}
        var result=Data()
        for (index,_,_) in childEntries(0){
            let token=token(index);var quoted=false,escaped=false
            for byte in data[Int(token.start)..<Int(token.end)] {
                if quoted{result.append(byte);if escaped{escaped=false}else if byte==92{escaped=true}else if byte==34{quoted=false}}
                else if byte==34{quoted=true;result.append(byte)}
                else if ![UInt8(32),9,10,13].contains(byte){result.append(byte)}
            }
            result.append(10)
        }
        return result
    }
}
