import Foundation
struct WebCall:Decodable {
    struct Function:Decodable {let name,arguments:String?}
    let id:String?
    let index:Int?
    let function:Function?
}
struct SearchStep {
    var name = "", arguments = "", id = ""
    var payload:Object {["id":id,"type":"function","function":["name":name,"arguments":arguments]]}
    static let tools:[Object] = ["search","open"].map { name in
        let key = name == "search" ? "query":"url"
        let parameters:Object = ["type":"object","properties":[key:["type":"string"]],"required":[key]]
        let function:Object = ["name":name,"description":name == "search" ? "Search the web":"Read a public result URL","parameters":parameters]
        return ["type":"function","function":function]
    }
    func perform(_ sources:inout [String]) async throws -> String {
        guard let obj = try JSONSerialization.jsonObject(with:Data(arguments.utf8)) as? Object else {return "Invalid arguments"}
        if name == "search",let q = obj["query"] as? String {
            let response = try await request("/web/search?n=6&q="+encoded(q))
            var lines:[String] = []
            for item in response["results"] as? [Object] ?? [] {
                guard let link = item["url"] as? String else {continue}
                if !sources.contains(link){sources.append(link)}
                lines.append("[\((sources.firstIndex(of:link) ?? 0)+1)] \(item["title"] ?? "") \(link)\n\(item["snippet"] ?? "")")
            }
            return lines.joined(separator:"\n")
        }
        if name == "open",let link = obj["url"] as? String,sources.contains(link) {
            let response = try await request("/web/page?max=4000&url="+encoded(link))
            return response["text"] as? String ?? ""
        }
        return "Only open URLs from search results."
    }
}
