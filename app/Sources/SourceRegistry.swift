enum SourceRegistry {
    static let all: [any DataSource] = [ClaudeSource(), OpenAISource(), TestValueSource()]
}
