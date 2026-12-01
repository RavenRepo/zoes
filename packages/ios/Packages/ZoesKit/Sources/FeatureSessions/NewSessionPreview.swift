import Wire

enum NewSessionOpen: Hashable {
    case attach, agent, model, access, place, project
}

/// What the gallery sets that the host can't hold.
struct NewSessionPreview {
    var open: NewSessionOpen?
    var branches: BranchList?
    var accounts: [Account]?
    var noProject = false
    var provider: ProviderId?
    var model: String?
    var effort: String?
    /// A rendered scene leaves it unfocused.
    var focuses = true
}
