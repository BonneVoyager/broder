import Foundation

public enum SafariUserAgent {
  public static var current: String {
    let safari = Bundle(url: URL(fileURLWithPath: "/Applications/Safari.app"))
    let version = safari?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "26.0"
    // Safari freezes the OS token to 10_15_7, including on Apple silicon.
    return "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) "
      + "AppleWebKit/605.1.15 (KHTML, like Gecko) Version/\(version) Safari/605.1.15"
  }
}
