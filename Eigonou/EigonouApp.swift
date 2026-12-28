import SwiftUI

@main
struct EigonouApp: App {
    private let content = Result { try ContentRepository() }
    private let starterCourse = ContentRepository.loadStarterCourse()
    private let starterSprints = ContentRepository.loadStarterSprints()
    private let starterWriting = ContentRepository.loadStarterWriting()
    private let starterAssessments = ContentRepository.loadStarterReadingAssessments()
    private let starterSpinouts = (try? ContentRepository.loadStarterSpinouts().get()) ?? []
    @State private var admin = AdminSession()
    @State private var homePath: [HomeView.Destination] = []
    @State private var bookPath: [BookView.Destination] = []
    @State private var selectedTab: AppTab = .home
    @State private var showsOnboarding = OnboardingView.isNeeded
    #if DEBUG
    @State private var showsStoreScreens = StoreScreensView.isRequested
    #endif

    private enum AppTab {
        case home, starter, training, book
    }

    var body: some Scene {
        WindowGroup {
            switch content {
            case .success(let repository):
                ZStack {
                    if showsOnboarding {
                        OnboardingView(onFinish: finishOnboarding)
                    } else {
                        TabView(selection: $selectedTab) {
                            HomeView(repository: repository, sprints: (try? starterSprints.get()) ?? [],
                                     writing: (try? starterWriting.get()) ?? [], path: $homePath, onHome: showHome,
                                     onStarter: { selectedTab = .starter },
                                     onTraining: { selectedTab = .training },
                                     onBook: showBook,
                                     onIntro: { showsOnboarding = true })
                                .tabItem { Label("ホーム", systemImage: "house") }
                                .tag(AppTab.home)
                            StarterView(course: starterCourse, sprints: starterSprints, writing: starterWriting,
                                        assessments: starterAssessments, spinouts: starterSpinouts)
                                .tabItem { Label("スターター", systemImage: "flag") }
                                .tag(AppTab.starter)
                            TrainingView(repository: repository, onHome: showHome)
                                .tabItem { Label("トレーニング", systemImage: "dumbbell") }
                                .tag(AppTab.training)
                            BookView(repository: repository, path: $bookPath, onHome: showHome)
                                .tabItem { Label("ブック", systemImage: "book") }
                                .tag(AppTab.book)
                        }
                    }
                }
                #if DEBUG
                .overlay {
                    if showsStoreScreens { StoreScreensView { showsStoreScreens = false } }
                }
                #endif
                .tint(ink)
                .preferredColorScheme(.light)
                .environment(admin)
                .task { Ads.start() }
                .task { await admin.restore() }
                .onChange(of: admin.isAdmin, initial: true) { LessonAccess.shared.opensAll = admin.isAdmin }
                .sheet(isPresented: Binding(get: { LevelTracker.shared.change != nil },
                                            set: { if !$0 { LevelTracker.shared.change = nil } })) {
                    if let (mode, change) = LevelTracker.shared.change {
                        LevelChangeView(change: change, mode: mode) { LevelTracker.shared.change = nil }
                    }
                }
            case .failure:
                ContentUnavailableView("教材を読み込めません", systemImage: "exclamationmark.triangle")
            }
        }
    }

    private func finishOnboarding(_ finish: OnboardingView.Finish) {
        showHome()
        if finish == .today { homePath = [.today] }
        showsOnboarding = false
    }

    private func showHome() {
        homePath.removeAll()
        bookPath.removeAll()
        selectedTab = .home
    }

    /// シリーズを指定するとその詳細を、指定しなければ一覧を開く。
    private func showBook(_ seriesID: String?) {
        bookPath = seriesID.map { [.series($0)] } ?? []
        selectedTab = .book
    }
}
