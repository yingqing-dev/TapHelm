import Foundation

public struct VideoNavigation {
    public enum Route: Equatable {
        case next, recommendation, unavailable
    }

    public static func route(hasNext: Bool, position: String?, hasCollection: Bool) -> Route {
        if let position {
            let parts = position.dropFirst().dropLast().split(separator: "/")
            guard position.hasPrefix("("), position.hasSuffix(")"), parts.count == 2,
                  let index = Int(parts[0]), let total = Int(parts[1]), index > 0, index <= total
            else { return .unavailable }
            if index == total { return .recommendation }
            return hasNext ? .next : .unavailable
        }
        if hasNext { return .next }
        return hasCollection ? .unavailable : .recommendation
    }

    public static func eligible(_ title: String, seen: Set<String>) -> Bool {
        guard !title.isEmpty, !seen.contains(title) else { return false }
        return !["广告", "推广", "赞助", "新史低", "限时优惠", "立即下载"].contains(where: title.contains)
    }
}
