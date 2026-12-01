import Testing
import Wire
@testable import FeatureSessions

@Suite("New session")
struct NewSessionTests {
    @Test("the slider's first stop is Default, then the agent's efforts under their own names")
    func levels() {
        #expect(ModelPicks.levels(["low", "medium", "high", "xhigh"]) == ["Default", "Low", "Medium", "High", "Extra high"])
        #expect(ModelPicks.levels([]).isEmpty)
    }

    @Test("an effort sits at its stop, and Default or one the agent doesn't offer sits at the first")
    func stops() {
        let efforts = ["low", "medium", "high"]
        #expect(ModelPicks.level(of: "high", in: efforts) == 3)
        #expect(ModelPicks.level(of: nil, in: efforts) == 0)
        #expect(ModelPicks.level(of: "max", in: efforts) == 0)
        #expect(ModelPicks.effort(at: 2, in: efforts) == "medium")
        #expect(ModelPicks.effort(at: 0, in: efforts) == nil)
        #expect(ModelPicks.effort(at: 9, in: efforts) == nil)
    }

    @Test("the hint under the slider says what the agent does at the stop, and that it picks at Default")
    func hints() {
        let efforts = ["low", "medium", "high"]
        #expect(ModelPicks.hint(level: 0, efforts: efforts) == "The agent picks")
        #expect(ModelPicks.hint(level: 2, efforts: efforts) == "Balanced speed and depth")
        #expect(ModelPicks.hint(level: 3, efforts: efforts) == "Thinks deeper before answering")
    }

    @Test("Claude offers Default and its models, the other agents none")
    func models() {
        #expect(ModelPicks.models(.claude).map(\.name) == ["Default", "Opus", "Sonnet", "Haiku"])
        #expect(ModelPicks.models(.claude).first?.id == "")
        #expect(ModelPicks.models(.codex).isEmpty)
    }

    @Test("the model pill shows the model and effort, the effort alone without models, and nothing when there is nothing to pick")
    func pill() {
        let efforts = ["low", "medium", "high"]
        let both = ModelPicks.pill(provider: .claude, model: "opus", effort: "high", efforts: efforts)
        #expect(both?.title == "Opus" && both?.detail == "High")
        let unset = ModelPicks.pill(provider: .claude, model: nil, effort: nil, efforts: efforts)
        #expect(unset?.title == "Default" && unset?.detail == nil)
        let reasoning = ModelPicks.pill(provider: .codex, model: nil, effort: "medium", efforts: efforts)
        #expect(reasoning?.title == "Medium" && reasoning?.detail == nil)
        #expect(ModelPicks.pill(provider: ProviderId(rawValue: "grok"), model: nil, effort: nil, efforts: []) == nil)
    }

    @Test("a folder in a home directory reads from ~, any other as it is")
    func shortPath() {
        #expect(ProjectPath.short("/Users/mingo/code/ferry") == "~/code/ferry")
        #expect(ProjectPath.short("/home/mingo/ferry") == "~/ferry")
        #expect(ProjectPath.short("/Users/mingo") == "~")
        #expect(ProjectPath.short("/srv/ferry") == "/srv/ferry")
    }

    @Test("Claude is named in full in the agent menu, the others as a row has room for them")
    func agentNames() {
        #expect(AgentPopover.name("claude") == "Claude Code")
        #expect(AgentPopover.name("grok") == "Grok")
        #expect(AgentPopover.name("hermes") == "Hermes")
    }

    @Test("a project keeps its tint")
    func tint() {
        #expect(ProjectChip.tint("Ferry") == ProjectChip.tint("Ferry"))
    }
}
