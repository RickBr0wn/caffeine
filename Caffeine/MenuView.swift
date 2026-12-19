import SwiftUI
import ServiceManagement

struct MenuView: View {
    let session: CaffeineSession
    @ObservedObject private var caffeineManager: CaffeineManager
    @ObservedObject private var timerManager: TimerManager
    @State private var showDuration = false
    @State private var showAbout = false
    @State private var settingsExpanded = true
    @AppStorage("activateAtLaunch") private var activateAtLaunch = false
    @AppStorage(AppDelegate.pauseOnLockKey) private var pauseOnLock = false
    @AppStorage(AppDelegate.batteryGuardKey) private var batteryGuard = true
    @State private var loginEnabled = SMAppService.mainApp.status == .enabled
    @State private var allowDisplaySleep: Bool
    private let hasBattery = BatteryMonitor.hasBattery

    init(session: CaffeineSession) {
        self.session = session
        caffeineManager = session.caffeine
        timerManager = session.timer
        _allowDisplaySleep = State(initialValue: session.allowDisplaySleep)
    }

    var body: some View {
        Group {
            if showDuration {
                DurationView(session: session, showDuration: $showDuration)
            } else if showAbout {
                AboutView(showAbout: $showAbout)
            } else {
                mainView
            }
        }
        .frame(width: 280)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var mainView: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Caffeine")
                    .font(.headline)
                    .fontWeight(.bold)
                Spacer()
                Toggle("Caffeine", isOn: Binding(
                    get: { caffeineManager.isActive },
                    set: { newValue in
                        if newValue { session.start() } else { session.stop() }
                    }
                ))
                .toggleStyle(ColouredSwitchStyle())
                .labelsHidden()
                .accessibilityLabel("Caffeine")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)

            menuDivider

            HoverRow(action: { showDuration = true }) {
                HStack {
                    Text("Duration")
                        .foregroundStyle(.secondary)
                    Spacer()
                    if caffeineManager.isActive {
                        Text(timerManager.formattedRemaining ?? SessionDuration.indefinite.label)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Image(systemName: "chevron.right")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityHint("Choose how long Caffeine stays on")

            menuDivider

            HoverRow(action: { settingsExpanded.toggle() }) {
                HStack {
                    Text("Settings")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Image(systemName: settingsExpanded ? "chevron.down" : "chevron.right")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
            }
            .accessibilityValue(settingsExpanded ? "Expanded" : "Collapsed")

            if settingsExpanded {
                SettingsRow(icon: "power", active: loginEnabled, title: "Launch at login", action: toggleLogin)
                SettingsRow(icon: "bolt.fill", active: activateAtLaunch, title: "Activate at launch") {
                    activateAtLaunch.toggle()
                }
                SettingsRow(icon: "lock.fill", active: pauseOnLock, title: "Pause while locked") {
                    pauseOnLock.toggle()
                }
                SettingsRow(icon: "display", active: allowDisplaySleep, title: "Allow display to sleep") {
                    session.allowDisplaySleep.toggle()
                    allowDisplaySleep = session.allowDisplaySleep
                }
                if hasBattery {
                    SettingsRow(
                        icon: "battery.25",
                        active: batteryGuard,
                        title: "Turn off at \(BatteryGuard.threshold)% battery"
                    ) {
                        batteryGuard.toggle()
                        // The guard tells you when it acts, so it needs notifications.
                        if batteryGuard { NotificationManager.requestPermission() }
                    }
                }
            }

            menuDivider

            HoverRow(action: { showAbout = true }) {
                Text("About").foregroundStyle(.primary)
            }
            HoverRow(action: { NSApplication.shared.terminate(nil) }) {
                Text("Quit Caffeine").foregroundStyle(.primary)
            }
        }
    }

    private func toggleLogin() {
        do {
            if loginEnabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
            loginEnabled.toggle()
        } catch {
            // operation failed; loginEnabled stays unchanged so icon stays correct
        }
    }

    private var menuDivider: some View { Divider().opacity(0.3) }
}

struct DurationView: View {
    let session: CaffeineSession
    @ObservedObject private var timerManager: TimerManager
    @ObservedObject private var caffeineManager: CaffeineManager
    @Binding var showDuration: Bool
    @State private var showUntil = false
    @State private var untilTime = Date().addingTimeInterval(60 * 60)

    init(session: CaffeineSession, showDuration: Binding<Bool>) {
        self.session = session
        timerManager = session.timer
        caffeineManager = session.caffeine
        _showDuration = showDuration
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HoverRow(action: { showDuration = false }) {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.left").font(.caption)
                    Text("Duration").font(.headline).fontWeight(.bold)
                }
                .foregroundStyle(.primary)
            }

            Divider().opacity(0.3)

            ForEach(SessionDuration.allCases, id: \.self) { duration in
                HoverRow(action: {
                    session.start(duration)
                    showDuration = false
                }) {
                    HStack {
                        Text(duration.label).foregroundStyle(.primary)
                        Spacer()
                        if isSelected(duration) {
                            Image(systemName: "checkmark").font(.caption).foregroundStyle(.blue)
                                .accessibilityHidden(true)
                        }
                    }
                }
                .accessibilityAddTraits(isSelected(duration) ? .isSelected : [])
            }

            Divider().opacity(0.3)

            HoverRow(action: { showUntil.toggle() }) {
                HStack {
                    Text("Until…").foregroundStyle(.primary)
                    Spacer()
                    if caffeineManager.isActive, let end = timerManager.customEndDate {
                        Text(end, style: .time).font(.caption).foregroundStyle(.secondary)
                        Image(systemName: "checkmark").font(.caption).foregroundStyle(.blue)
                            .accessibilityHidden(true)
                    }
                }
            }
            .accessibilityHint("Keep Caffeine on until a time you choose")

            if showUntil {
                HStack {
                    DatePicker("Until", selection: $untilTime, displayedComponents: .hourAndMinute)
                        .labelsHidden()
                        // Arrows, not just a text field: the popover can't take typing,
                        // because Caffeine isn't the active app while it's open.
                        .datePickerStyle(.stepperField)
                    Spacer()
                    Button("Start") {
                        let parts = Calendar.current.dateComponents([.hour, .minute], from: untilTime)
                        let end = TimerManager.nextOccurrence(
                            hour: parts.hour ?? 0, minute: parts.minute ?? 0, after: Date()
                        )
                        session.start(until: end)
                        showDuration = false
                    }
                    .keyboardShortcut(.defaultAction)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
        }
    }

    private func isSelected(_ duration: SessionDuration) -> Bool {
        caffeineManager.isActive && timerManager.customEndDate == nil && timerManager.selectedDuration == duration
    }
}

struct SettingsRow: View {
    let icon: String
    let active: Bool
    let title: String
    let action: () -> Void

    var body: some View {
        HoverRow(action: action) {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(active ? Color.blue : Color.primary.opacity(0.18))
                        .frame(width: 28, height: 28)
                    Image(systemName: icon)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(active ? Color.white : Color.primary)
                }
                .accessibilityHidden(true)
                Text(title).foregroundStyle(.primary)
                Spacer()
            }
        }
        .accessibilityLabel(title)
        .accessibilityValue(active ? "On" : "Off")
    }
}

struct AboutView: View {
    @Binding var showAbout: Bool

    private let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"

    var body: some View {
        VStack(spacing: 0) {
            HoverRow(action: { showAbout = false }) {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.left").font(.caption)
                    Text("About").font(.headline).fontWeight(.bold)
                }
                .foregroundStyle(.primary)
            }

            Divider().opacity(0.3)

            VStack(spacing: 16) {
                VStack(spacing: 6) {
                    Text("☕").font(.system(size: 40)).accessibilityHidden(true)
                    Text("Caffeine")
                        .font(.title2)
                        .fontWeight(.bold)
                    Text("v\(version)")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                .padding(.top, 8)

                Text("Keeps your Mac wide awake,\none cup at a time.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                Divider().opacity(0.3)

                VStack(spacing: 0) {
                    AboutLink(
                        systemIcon: "chevron.left.forwardslash.chevron.right",
                        label: "Source on GitHub",
                        url: "https://github.com/RickBr0wn/caffeine"
                    )
                    AboutLink(
                        systemIcon: "cup.and.saucer.fill",
                        label: "Buy me a coffee",
                        url: "https://buymeacoffee.com/RickBrown"
                    )
                    AboutLink(
                        systemIcon: "briefcase.fill",
                        label: "Hire me. No seriously.",
                        url: "mailto:ricky.brown.00@gmail.com"
                    )
                }

                Text("Built with ☕ and SwiftUI")
                    .font(.caption2)
                    .foregroundStyle(.quaternary)
                    .padding(.bottom, 8)
            }
            .padding(.horizontal, 16)
        }
    }
}

struct AboutLink: View {
    let systemIcon: String
    let label: String
    let url: String

    var body: some View {
        HoverRow(action: {
            if let u = URL(string: url) { NSWorkspace.shared.open(u) }
        }) {
            HStack(spacing: 10) {
                Image(systemName: systemIcon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 18)
                Text(label).foregroundStyle(.primary)
                Spacer()
                Image(systemName: "arrow.up.right")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .accessibilityLabel(label)
        .accessibilityHint("Opens in your browser or mail app")
    }
}

struct HoverRow<Content: View>: View {
    let action: () -> Void
    @ViewBuilder let content: Content
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(isHovered ? Color.primary.opacity(0.08) : Color.clear)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

/// A switch that is always drawn in colour when on.
///
/// The standard macOS switch drops its accent colour when its app isn't active. Clicking a
/// menu bar icon never makes Caffeine active, so a standard "on" switch looked grey, and off.
struct ColouredSwitchStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            Capsule()
                .fill(configuration.isOn ? Color.blue : Color.primary.opacity(0.18))
                .frame(width: 38, height: 22)
                .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                    Circle()
                        .fill(Color.white)
                        .shadow(color: .black.opacity(0.25), radius: 1, y: 0.5)
                        .padding(2)
                }
                .animation(.easeOut(duration: 0.15), value: configuration.isOn)
        }
        .buttonStyle(.plain)
        .accessibilityValue(configuration.isOn ? "On" : "Off")
        .accessibilityAddTraits(.isButton)
    }
}
