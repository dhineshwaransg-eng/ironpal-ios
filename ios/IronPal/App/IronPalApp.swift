import SwiftUI
import UniformTypeIdentifiers
import UserNotifications

@main
struct IronPalApp: App {
    @State private var store: AppStore

    init() {
        // warm the big bundled files off the main thread (food DB ~6 MB, body figure)
        DispatchQueue.global(qos: .userInitiated).async { FoodLibrary.shared.load(); _ = BodyFigure.shared }
        _store = State(initialValue: AppStore.shared)
    }
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .preferredColorScheme(.dark)
                .tint(Theme.accent)
                .onAppear {
                    guard !store.demo else { return }
                    SoundEngine.shared.configureSession(mode: store.data.settings.soundMode)
                    UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
                    store.dailyBackup()
                    if let t = ClaudeLink.takePending() { store.pendingClaudeReply = t }
                    WidgetActions.applyQueued()
                    WidgetSync.push(store)
                    Reminders.schedule(store)
                    Spotlight.indexIfNeeded()
                    LiveActivities.reconcile(store)
                }
                .onOpenURL { url in
                    if url.scheme == "ironpal" {
                        switch url.host {
                        // Claude callbacks are only accepted while IronPal itself is waiting for the shortcut,
                        // so a web page can't open ironpal://claude-error?… and put its own text in the app.
                        case "claude-done":
                            guard store.awaitingClaude else { break }
                            if let t = ClaudeLink.takePending() { store.awaitingClaude = false; store.pendingClaudeReply = t }
                        case "claude-error":
                            guard store.awaitingClaude else { break }
                            let msg = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "errorMessage" }?.value ?? ""
                            let clean = String(msg.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }.map(Character.init)).prefix(240)
                            store.claudeError = clean.isEmpty ? "The shortcut stopped with an error." : "Shortcuts says: " + clean
                        case "claude-cancel":
                            store.awaitingClaude = false
                        case "food": store.requestedTab = 4
                        case "start": store.startTodayRequested = true
                        case "progress": store.requestedTab = 2
                        default: store.requestedTab = 0
                        }
                    } else if url.isFileURL, url.pathExtension.lowercased() == "json" {
                        store.pendingImport = url        // confirm first: an import replaces everything on this phone
                    }
                }
        }
        .onChange(of: phase) { _, p in
            if p == .active {
                store.dailyBackup()
                if let t = ClaudeLink.takePending() { store.pendingClaudeReply = t }
                WidgetActions.applyQueued()
                WidgetSync.push(store)
                Reminders.schedule(store)
                LiveActivities.reconcile(store)
            }
        }
    }
}

struct RootView: View {
    @Environment(AppStore.self) private var store
    @State private var tab = 0
    @State private var showProfile = false
    @State private var spotlightExercise: SpotlightKey?
    @State private var whatsNew = false
    @State private var shotSheet: String?

    var body: some View {
        @Bindable var store = store
        Group {
            if !store.hasData {
                WelcomeView()
            } else {
                TabView(selection: $tab) {
                    NavigationStack { WorkoutTab(showProfile: $showProfile) }
                        .tabItem { Label("Workout", systemImage: "figure.strengthtraining.traditional") }.tag(0)
                    NavigationStack { RoutinesTab(showProfile: $showProfile) }
                        .tabItem { Label("Routines", systemImage: "list.bullet.rectangle") }.tag(1)
                    NavigationStack { ProgressTab(showProfile: $showProfile) }
                        .tabItem { Label("Progress", systemImage: "chart.line.uptrend.xyaxis") }.tag(2)
                    NavigationStack { LibraryTab(showProfile: $showProfile) }
                        .tabItem { Label("Exercises", systemImage: "magnifyingglass") }.tag(3)
                    NavigationStack { FoodTab(showProfile: $showProfile) }
                        .tabItem { Label("Food", systemImage: "fork.knife") }.tag(4)
                }
                .modifier(QuickBarModifier(tab: $tab))
                .sheet(isPresented: $showProfile) { NavigationStack { ProfileView() } }
                .fullScreenCover(isPresented: Binding(get: { store.session != nil && store.showPlayer }, set: { store.showPlayer = $0 })) {
                    PlayerRoot()
                }
            }
        }
        .overlay(alignment: .top) { ToastView() }
        .overlay(alignment: .bottom) { if store.awaitingClaude && store.pendingClaudeReply == nil { ClaudePasteBanner().padding(.bottom, 120) } }
        .background(Theme.bg.ignoresSafeArea())
        .onChange(of: store.session) { _, s in LiveActivities.syncWorkout(s) }
        .onChange(of: store.requestedTab) { _, t in if let t { tab = t; showProfile = false; store.requestedTab = nil } }
        .onChange(of: store.startTodayRequested) { _, v in if v { tab = 0; showProfile = false } }
        .onContinueUserActivity(Spotlight.activityType) { a in
            if let id = Spotlight.exerciseId(from: a) { spotlightExercise = SpotlightKey(id: id) }
        }
        .sheet(item: $spotlightExercise) { k in NavigationStack { ExerciseDetail(id: k.id) } }
        .sheet(isPresented: $whatsNew) { WhatsNewView() }
        .confirmationDialog("Replace everything on this phone with “\(store.pendingImport?.lastPathComponent ?? "this file")”?",
                            isPresented: Binding(get: { store.pendingImport != nil }, set: { if !$0 { store.pendingImport = nil } }), titleVisibility: .visible) {
            Button("Replace (you can undo)", role: .destructive) {
                if let u = store.pendingImport {
                    do { store.toast = try store.importFile(u) } catch { store.toast = "Couldn't import: \(error.localizedDescription)" }
                }
                store.pendingImport = nil
            }
            Button("Cancel", role: .cancel) { store.pendingImport = nil }
        } message: { Text("Your current data stays in Backups, and Undo works until you close the app.") }
        .sheet(isPresented: Binding(get: { shotSheet != nil }, set: { if !$0 { shotSheet = nil } })) {
            switch shotSheet {
            case "widgets": NavigationStack { PhoneFeaturesView() }
            case "reminders": NavigationStack { RemindersView() }
            default: WhatsNewView()
            }
        }
        .task { if store.hasData && WhatsNewView.shouldShow { try? await Task.sleep(for: .seconds(1)); whatsNew = true } }
        .onChange(of: store.pendingClaudeReply) { _, t in
            guard let t, store.hasData else { return }
            store.pendingClaudeReply = nil
            store.awaitingClaude = false
            store.claudeError = nil
            TopPresenter.present(ClaudeReviewView(text: t, onClose: { TopPresenter.dismissTop() }).environment(store))
        }
        .onAppear {
            guard let r = Shots.route else { return }
            tab = Shots.tab(for: r)
            showProfile = r.hasPrefix("profile")
            if ["widgets", "reminders", "whatsnew"].contains(r) { shotSheet = r }
            if r == "claude.review" { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { store.pendingClaudeReply = Shots.sampleClaudeReply } }
        }
    }
}

/// First run: import a backup or start fresh.
struct WelcomeView: View {
    @Environment(AppStore.self) private var store
    @State private var picking = false
    @State private var error: String?
    @State private var confirmFresh = false

    private func startFresh() { store.loadError = nil; store.change("Started fresh", silent: true) { _ in }; store.save() }

    var body: some View {
        VStack(spacing: 22) {
            Spacer()
            Image(systemName: "dumbbell.fill").font(.system(size: 64)).foregroundStyle(Theme.accent)
            Text("IronPal").font(.largeTitle.bold())
            Text("Your workouts, plan, food and progress, all on this iPhone. No server needed.")
                .multilineTextAlignment(.center).foregroundStyle(.secondary).padding(.horizontal, 30)
            Spacer()
            VStack(spacing: 12) {
                Button { picking = true } label: { Label("Import my IronPal data", systemImage: "square.and.arrow.down").frame(maxWidth: .infinity) }
                    .buttonStyle(BigButton())
                Text("Pick ironpal-import.json or a backup (Files → On My iPhone → IronPal → Backups).").font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                if let e = store.loadError {
                    Text(e).font(.footnote).foregroundStyle(Theme.warn).multilineTextAlignment(.center)
                }
                Button("Start fresh") { if store.loadError != nil { confirmFresh = true } else { startFresh() } }
                    .padding(.top, 8)
                if let error { Text(error).font(.footnote).foregroundStyle(.red).multilineTextAlignment(.center) }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 40)
        }
        .confirmationDialog("Start with an empty app? Your unreadable data stays in Backups.", isPresented: $confirmFresh, titleVisibility: .visible) {
            Button("Start fresh", role: .destructive) { startFresh() }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.json]) { r in
            switch r {
            case .success(let url):
                do { store.toast = try store.importFile(url) } catch { self.error = "Couldn't read that file: \(error.localizedDescription)" }
            case .failure(let e): error = e.localizedDescription
            }
        }
    }
}

/// iOS 26+: a glass quick bar above the tab bar (like Music's mini player): Log food + Start/Resume workout.
/// Content scrolls clear of it, so nothing hides behind a floating button. Older iOS keeps the + button on Food.
struct QuickBarModifier: ViewModifier {
    @Binding var tab: Int
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .tabViewBottomAccessory { QuickBar(tab: $tab) }
                .tabBarMinimizeBehavior(.onScrollDown)
        } else {
            content
        }
    }
}

struct QuickBar: View {
    @Environment(AppStore.self) private var store
    @Binding var tab: Int
    var body: some View {
        HStack(spacing: 0) {
            Button {
                Haptics.tap()
                tab = 4
                store.logFoodRequested = true
            } label: {
                Label("Log food", systemImage: "plus.circle.fill").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 44)
            }
            Divider().frame(height: 22)
            Button {
                Haptics.tap()
                if store.session != nil { store.showPlayer = true } else { store.startTodayRequested = true }
            } label: {
                Label(store.session != nil ? "Resume workout" : startTitle, systemImage: store.session != nil ? "play.circle.fill" : "play.fill")
                    .font(.subheadline.weight(.semibold)).lineLimit(1).frame(maxWidth: .infinity, minHeight: 44)
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.accentSoft)
    }
    private var startTitle: String {
        if let p = Planner.today(store), !p.trainedToday { return "Start \(p.day.name)" }
        return "Start workout"
    }
}
