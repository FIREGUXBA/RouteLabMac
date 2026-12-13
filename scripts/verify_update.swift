import CryptoKit
import Foundation

// 发布前使用客户端内置的公钥独立校验，防止误用了另一把发布密钥。
let args = CommandLine.arguments
let config = NSDictionary(contentsOfFile: "Updates.plist")!
let key = try Curve25519.Signing.PublicKey(rawRepresentation: Data(base64Encoded: config["SUPublicEDKey"] as! String)!)
let feed = try Data(contentsOf: URL(fileURLWithPath: args[1]))
let archive = try Data(contentsOf: URL(fileURLWithPath: args[2]), options: .mappedIfSafe)
let marker = Data("<!-- sparkle-signatures:".utf8)
guard let footer = feed.range(of: marker, options: .backwards),
      let signature = String(decoding: feed[footer.upperBound...], as: UTF8.self).split(separator: "\n").first,
      signature.hasPrefix("edSignature: "),
      let bytes = Data(base64Encoded: String(signature.dropFirst("edSignature: ".count))),
      key.isValidSignature(bytes, for: feed.prefix(footer.lowerBound)) else {
    print("更新清单签名验证失败")
    exit(1)
}
let xml = try XMLDocument(data: feed)
guard let item = try xml.nodes(forXPath: "/rss/channel/item/enclosure").first as? XMLElement,
      item.attribute(forName: "url")?.stringValue == "https://github.com/FIREGUXBA/RouteLabMac/releases/download/v\(args[3])/RouteLabMac.zip",
      item.attribute(forName: "length")?.stringValue == String(archive.count),
      let encoded = item.attribute(forName: "sparkle:edSignature")?.stringValue,
      let signature = Data(base64Encoded: encoded), key.isValidSignature(signature, for: archive) else {
    print("更新包地址、长度或签名验证失败")
    exit(1)
}
print("更新清单和 ZIP 验签通过，版本 \(args[3])")
