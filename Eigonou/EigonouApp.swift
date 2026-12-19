import SwiftUI

@main
struct EigonouApp: App {
    private let content = Result { try ContentRepository() }
    private let starterCourse = ContentRepository.loadStarterCourse()
    private let starterSprints = ContentRepository.loadStarterSprints()
    private let starterWriting = ContentRepository.loadStarterWriting()
    private let starterAssessments = ContentRepository.loadStarterReadingAssessments()
    @State private var admin = AdminSession()
    @State private var homePath: [HomeView.Destination] = []
    @State private var selectedTab: AppTab = .home

    private enum AppTab {
        case home, training, analytics, starter
    }

    var body: some Scene {
        WindowGroup {
            switch content {
            case .success(let repository):
                TabView(selection: $selectedTab) {
                    HomeView(repository: repository, path: $homePath, onHome: showHome)
                        .tabItem { Label("Home", systemImage: "house") }
                        .tag(AppTab.home)
                    TrainingView(repository: repository, onHome: showHome)
                        .tabItem { Label("Training", systemImage: "dumbbell") }
                        .tag(AppTab.training)
                    AnalyticsView(repository: repository)
                        .tabItem { Label("Analytics", systemImage: "chart.bar.xaxis") }
                        .tag(AppTab.analytics)
                    StarterView(course: starterCourse, sprints: starterSprints, writing: starterWriting,
                                assessments: starterAssessments)
                        .tabItem { Label("Starter", systemImage: "flag") }
                        .tag(AppTab.starter)
                }
                .tint(ink)
                .preferredColorScheme(.light)
                .environment(admin)
                .task { await admin.restore() }
            case .failure:
                ContentUnavailableView("教材を読み込めません", systemImage: "exclamationmark.triangle")
            }
        }
    }

    private func showHome() {
        homePath.removeAll()
        selectedTab = .home
    }
}
