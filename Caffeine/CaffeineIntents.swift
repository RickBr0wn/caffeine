import AppIntents

extension SessionDuration: AppEnum {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Duration"
    static var caseDisplayRepresentations: [SessionDuration: DisplayRepresentation] = [
        .fifteenMinutes: "15 minutes",
        .thirtyMinutes: "30 minutes",
        .oneHour: "1 hour",
        .twoHours: "2 hours",
        .fiveHours: "5 hours",
        .indefinite: "Indefinitely",
    ]
}

struct ActivateCaffeineIntent: AppIntent {
    static var title: LocalizedStringResource = "Turn On Caffeine"
    static var description = IntentDescription("Keeps your Mac display awake, for a set time or indefinitely.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Duration", description: "Leave empty to use the last duration you picked.")
    var duration: SessionDuration?

    static var parameterSummary: some ParameterSummary {
        Summary("Turn on Caffeine for \(\.$duration)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let session = CaffeineSession.shared
        guard session.start(duration) else {
            return .result(dialog: "Caffeine couldn't turn on. macOS refused the request.")
        }
        let label = session.timer.selectedDuration.label.lowercased()
        return .result(dialog: "Caffeine is on (\(label)).")
    }
}

struct DeactivateCaffeineIntent: AppIntent {
    static var title: LocalizedStringResource = "Turn Off Caffeine"
    static var description = IntentDescription("Allows your Mac display to sleep normally.")
    static var openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        CaffeineSession.shared.stop()
        return .result(dialog: "Caffeine is off.")
    }
}

struct ToggleCaffeineIntent: AppIntent {
    static var title: LocalizedStringResource = "Toggle Caffeine"
    static var description = IntentDescription("Turns Caffeine on if it's off, and off if it's on.")
    static var openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let session = CaffeineSession.shared
        session.toggle()
        return .result(dialog: session.isActive ? "Caffeine is on." : "Caffeine is off.")
    }
}

struct GetCaffeineStatusIntent: AppIntent {
    static var title: LocalizedStringResource = "Is Caffeine On?"
    static var description = IntentDescription("Returns true if Caffeine is currently keeping your Mac awake.")
    static var openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Bool> & ProvidesDialog {
        let session = CaffeineSession.shared
        let dialog: IntentDialog
        if let remaining = session.timer.formattedRemaining {
            dialog = "Caffeine is on, \(remaining) left."
        } else {
            dialog = session.isActive ? "Caffeine is on." : "Caffeine is off."
        }
        return .result(value: session.isActive, dialog: dialog)
    }
}

struct CaffeineShortcutsProvider: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ActivateCaffeineIntent(),
            phrases: ["Turn on \(.applicationName)", "Activate \(.applicationName)"],
            shortTitle: "Turn On Caffeine",
            systemImageName: "cup.and.saucer.fill"
        )
        AppShortcut(
            intent: DeactivateCaffeineIntent(),
            phrases: ["Turn off \(.applicationName)", "Deactivate \(.applicationName)"],
            shortTitle: "Turn Off Caffeine",
            systemImageName: "cup.and.saucer"
        )
        AppShortcut(
            intent: ToggleCaffeineIntent(),
            phrases: ["Toggle \(.applicationName)"],
            shortTitle: "Toggle Caffeine",
            systemImageName: "arrow.triangle.2.circlepath"
        )
        AppShortcut(
            intent: GetCaffeineStatusIntent(),
            phrases: ["Is \(.applicationName) on", "\(.applicationName) status"],
            shortTitle: "Is Caffeine On?",
            systemImageName: "questionmark.circle"
        )
    }
}
