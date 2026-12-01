enum ProjectPath {
    static func short(_ path: String) -> String {
        let parts = path.split(separator: "/", omittingEmptySubsequences: true)
        guard parts.count >= 2, parts[0] == "Users" || parts[0] == "home" else { return path }
        return parts.count == 2 ? "~" : "~/" + parts.dropFirst(2).joined(separator: "/")
    }
}
