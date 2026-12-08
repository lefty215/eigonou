import SwiftUI

struct HomeView: View {
    let repository: ContentRepository
    @Binding var path: [Destination]
    let onHome: () -> Void
    @AppStorage("lessonID") private var lastLessonID: String?
    @AppStorage("lastSeriesID") private var lastSeriesID: String?
    @AppStorage("completedLessonID") private var completedLessonID: String?
    @AppStorage("lastPracticeMode") private var lastPracticeMode: TrainingMode = .reading
    @AppStorage("favoriteLessonIDs") private var storedFavorites = Data()
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var genreID: String?
    @State private var difficulty: LessonDifficulty?
    @State private var showingFavorites = false
    @State private var showingSettings = false
    @State private var showingGenres = false

    enum Destination: Hashable {
        case series(String)
        case practice(lessonID: String, seriesID: String?, mode: TrainingMode)
        case standalone
    }

    private var genres: [Category] { repository.categories.filter { $0.axis == .genre } }
    private var visibleSeries: [LessonSeries] {
        repository.series.filter { series in
            (genreID == nil || series.genreID == genreID) &&
                (difficulty.map { difficulties(in: series).contains($0) } ?? true)
        }
    }
    private var favoriteLessonIDs: Set<String> {
        (try? JSONDecoder().decode(Set<String>.self, from: storedFavorites)) ?? []
    }
    private var lastLesson: Lesson? { lastLessonID.flatMap { repository.lesson(id: $0) } }
    private var lastSeries: LessonSeries? {
        repository.series.first { $0.id == lastSeriesID && $0.lessonIDs.contains(lastLessonID ?? "") }
    }
    private var resumeLesson: Lesson? {
        guard let lastLesson, lastLesson.id == completedLessonID, let lastSeries else { return lastLesson }
        return repository.lessons(in: lastSeries)
            .drop(while: { $0.id != lastLesson.id }).dropFirst().first ?? lastLesson
    }
    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: dynamicTypeSize.isAccessibilitySize ? 1 : 2)
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack(spacing: 8) {
                        Text("英語脳")
                            .font(.largeTitle.weight(.heavy))
                            .accessibilityAddTraits(.isHeader)
                        Spacer()
                        headerButton("お気に入り", icon: "bookmark") { showingFavorites = true }
                        headerButton("設定", icon: "gearshape") { showingSettings = true }
                    }

                    quickTraining
                    genrePicker

                    if visibleSeries.isEmpty {
                        ContentUnavailableView("条件に合うシリーズがありません", systemImage: "books.vertical")
                    } else {
                        LazyVGrid(columns: columns, alignment: .leading, spacing: 16) {
                            ForEach(visibleSeries) { series in
                                Button {
                                    path.append(.series(series.id))
                                } label: {
                                    seriesCard(series)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .frame(maxWidth: 680)
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity)
            }
            .background(paper.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Destination.self) { destination in
                switch destination {
                case .series(let id):
                    if let series = repository.series.first(where: { $0.id == id }) {
                        SeriesView(series: series, repository: repository, genre: genreLabel(series.genreID),
                                   initialDifficulty: difficulty) { lesson, mode in
                            open(lesson, in: series, mode: mode)
                        }
                    }
                case let .practice(id, seriesID, mode):
                    let series = repository.series.first { $0.id == seriesID }
                    StudyView(repository: repository, initialLesson: repository.lesson(id: id), series: series,
                              mode: mode, onHome: onHome)
                case .standalone:
                    StudyView(repository: repository, onHome: onHome)
                }
            }
        }
        .sheet(isPresented: $showingFavorites) { favoritesSheet }
        .sheet(isPresented: $showingSettings) { settingsSheet }
        .sheet(isPresented: $showingGenres) { genresSheet }
        .foregroundStyle(ink)
        .tint(ink)
    }

    private var quickTraining: some View {
        Button {
            if let lesson = resumeLesson {
                open(lesson, in: lastSeries, mode: lastPracticeMode)
            } else if let series = repository.series.first, let lesson = repository.lessons(in: series).first {
                open(lesson, in: series, mode: .reading)
            } else {
                path.append(.standalone)
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "play.fill")
                    .font(.headline)
                    .frame(width: 34, height: 34)
                    .background(.white.opacity(0.45), in: Circle())
                VStack(alignment: .leading, spacing: 3) {
                    Text(lastLesson == nil ? "すぐ練習" : "続きから")
                        .font(.headline)
                    if let resumeLesson {
                        Text(resumeLesson.title)
                            .font(.subheadline)
                    }
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
            }
            .padding(12)
            .background(yellow, in: RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
    }

    private var genrePicker: some View {
        VStack(alignment: .leading, spacing: 9) {
            ViewThatFits(in: .horizontal) {
                HStack {
                    genreHeading
                    Spacer()
                    genreActions
                }
                VStack(alignment: .leading, spacing: 0) {
                    genreHeading
                    genreActions
                }
            }
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(genres) { genre in
                            Button {
                                genreID = genreID == genre.id ? nil : genre.id
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: genre.icon ?? "books.vertical")
                                        .foregroundStyle(genreColor(genre))
                                        .accessibilityHidden(true)
                                    Text(genre.japaneseLabel ?? genre.label)
                                }
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 8)
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                                .overlay(alignment: .bottom) {
                                    if genreID == genre.id {
                                        Rectangle()
                                            .fill(genreColor(genre))
                                            .frame(height: 2)
                                            .padding(.horizontal, 8)
                                            .accessibilityHidden(true)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(genreID == genre.id ? .isSelected : [])
                            .id(genre.id)
                        }
                    }
                }
                .scrollIndicators(.hidden)
                .onChange(of: genreID) { _, id in
                    if let id { withAnimation(.easeInOut(duration: 0.2)) { proxy.scrollTo(id, anchor: .center) } }
                }
            }
        }
    }

    private var genreHeading: some View {
        Text("シリーズを探す")
            .font(.title3.bold())
            .accessibilityAddTraits(.isHeader)
    }

    private var genreActions: some View {
        HStack(spacing: 8) {
            Button {
                showingGenres = true
            } label: {
                Text("ジャンル一覧")
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Menu {
                Button("指定なし") { difficulty = nil }
                ForEach(LessonDifficulty.allCases, id: \.self) { band in
                    Button(band.rawValue) { difficulty = band }
                }
            } label: {
                Label(difficulty?.rawValue ?? "難易度",
                      systemImage: difficulty == nil ? "line.3.horizontal.decrease" : "checkmark")
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("難易度で絞り込み")
            .accessibilityValue(difficulty?.rawValue ?? "指定なし")
        }
        .font(.subheadline.weight(.semibold))
        .fixedSize(horizontal: true, vertical: false)
    }

    private var genresSheet: some View {
        NavigationStack {
            List {
                if genreID != nil {
                    Button("絞り込みを解除") { chooseGenre(nil) }
                }
                ForEach(genres) { genre in
                    Button {
                        chooseGenre(genre.id)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: genre.icon ?? "books.vertical")
                                .foregroundStyle(genreColor(genre))
                                .frame(width: 24)
                                .accessibilityHidden(true)
                            Text(genre.japaneseLabel ?? genre.label)
                            Spacer()
                            if genre.id == genreID {
                                Image(systemName: "checkmark").accessibilityHidden(true)
                            }
                        }
                        .frame(minHeight: 35)
                    }
                    .accessibilityAddTraits(genre.id == genreID ? .isSelected : [])
                }
            }
            .navigationTitle("ジャンル一覧")
            .toolbar { Button("閉じる") { showingGenres = false } }
        }
    }

    private func chooseGenre(_ id: String?) {
        genreID = id
        showingGenres = false
    }

    private func seriesCard(_ series: LessonSeries) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            SeriesCover(asset: series.cover, height: 125)
                .overlay {
                    LinearGradient(
                        stops: [
                            .init(color: .black.opacity(0.67), location: 0),
                            .init(color: .clear, location: 0.38),
                            .init(color: .clear, location: 0.58),
                            .init(color: .black.opacity(0.78), location: 1)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
                .overlay(alignment: .topLeading) {
                    if let genre = genres.first(where: { $0.id == series.genreID }) {
                        Image(systemName: genre.icon ?? "books.vertical")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(.white)
                            .accessibilityLabel(genreLabel(series.genreID))
                            .padding(11)
                    }
                }
                .overlay(alignment: .bottomLeading) {
                    Text(difficulties(in: series).map(\.rawValue).joined(separator: "・"))
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(11)
                }
            VStack(alignment: .leading, spacing: 6) {
                Text(series.title)
                    .font(.headline.weight(.bold))
                    .fixedSize(horizontal: false, vertical: true)
                Text(series.summary)
                    .font(.subheadline)
                    .foregroundStyle(ink.opacity(0.8))
                    .fixedSize(horizontal: false, vertical: true)
                Text("\(series.lessonIDs.count)レッスン")
                    .font(.caption)
                    .foregroundStyle(ink.opacity(0.75))
            }
            .padding(11)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(.white)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16).strokeBorder(muted)
        }
        .accessibilityElement(children: .combine)
    }

    private func genreLabel(_ id: String) -> String {
        let genre = genres.first { $0.id == id }
        return genre?.japaneseLabel ?? genre?.label ?? ""
    }

    private func genreColor(_ genre: Category) -> Color {
        guard let colorHex = genre.colorHex, let rgb = UInt32(colorHex, radix: 16) else { return ink }
        return Color(red: Double((rgb >> 16) & 255) / 255,
                     green: Double((rgb >> 8) & 255) / 255,
                     blue: Double(rgb & 255) / 255)
    }

    private func difficulties(in series: LessonSeries) -> [LessonDifficulty] {
        let bands = Set(repository.lessons(in: series).map { repository.difficulty(of: $0) })
        return LessonDifficulty.allCases.filter { bands.contains($0) }
    }

    private func headerButton(_ label: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.title3.weight(.semibold))
                .frame(width: 44, height: 44)
                .background(muted, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private var favoritesSheet: some View {
        let favorites = repository.lessons.filter { favoriteLessonIDs.contains($0.id) }
        return NavigationStack {
            Group {
                if favorites.isEmpty {
                    ContentUnavailableView("お気に入りはまだありません", systemImage: "bookmark")
                } else {
                    List(favorites) { lesson in
                        Button(lesson.title) {
                            showingFavorites = false
                            let series = repository.series.first { $0.lessonIDs.contains(lesson.id) }
                            open(lesson, in: series, mode: lastPracticeMode)
                        }
                        .swipeActions {
                            Button("削除", systemImage: "bookmark.slash", role: .destructive) {
                                var ids = favoriteLessonIDs
                                ids.remove(lesson.id)
                                if let data = try? JSONEncoder().encode(ids) { storedFavorites = data }
                            }
                        }
                    }
                }
            }
            .navigationTitle("お気に入り")
            .toolbar { Button("閉じる") { showingFavorites = false } }
        }
    }

    private var settingsSheet: some View {
        NavigationStack {
            Form {
                LabeledContent("自動で読む", value: "単語数に応じる（最低2秒）")
                AdminLoginSection()
                Section("基本語彙の出典") {
                    Link("New General Service List 1.2",
                         destination: URL(string: "https://www.newgeneralservicelist.com/new-general-service-list")!)
                    Text("Charles Browne, Brent Culligan, Joseph Phillips")
                        .font(.footnote)
                    Link("CC BY-SA 4.0",
                         destination: URL(string: "https://creativecommons.org/licenses/by-sa/4.0/")!)
                }
            }
            .navigationTitle("設定")
            .toolbar { Button("閉じる") { showingSettings = false } }
        }
    }

    private func open(_ lesson: Lesson, in series: LessonSeries?, mode: TrainingMode) {
        path.append(.practice(lessonID: lesson.id, seriesID: series?.id, mode: mode))
    }
}

private struct SeriesView: View {
    let series: LessonSeries
    let repository: ContentRepository
    let genre: String
    let onOpen: (Lesson, TrainingMode) -> Void
    @State private var mode: TrainingMode = .reading
    @State private var difficulty: LessonDifficulty?

    init(series: LessonSeries, repository: ContentRepository, genre: String, initialDifficulty: LessonDifficulty?,
         onOpen: @escaping (Lesson, TrainingMode) -> Void) {
        self.series = series
        self.repository = repository
        self.genre = genre
        self.onOpen = onOpen
        _difficulty = State(initialValue: initialDifficulty)
    }

    private var lessons: [Lesson] { repository.lessons(in: series) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 15) {
                SeriesCover(asset: series.cover, height: 182)
                    .clipShape(RoundedRectangle(cornerRadius: 18))
                Text("\(genre)・\(lessons.count)レッスン")
                    .font(.subheadline)
                    .foregroundStyle(ink.opacity(0.75))
                Text(series.title)
                    .font(.largeTitle.bold())
                    .accessibilityAddTraits(.isHeader)
                Text(series.summary)
                    .font(.body)
                PracticeModePicker(mode: $mode)
                Picker("教材の難易度", selection: $difficulty) {
                    Text("指定なし").tag(nil as LessonDifficulty?)
                    ForEach(LessonDifficulty.allCases, id: \.self) { band in
                        Text(band.rawValue).tag(Optional(band))
                    }
                }
                .pickerStyle(.menu)
                let visible = Array(lessons.enumerated()).filter { item in
                    difficulty.map { repository.difficulty(of: item.element) == $0 } ?? true
                }
                if visible.isEmpty {
                    ContentUnavailableView("この難易度のレッスンはありません", systemImage: "books.vertical")
                }
                LazyVStack(spacing: 8) {
                    ForEach(visible, id: \.element.id) { index, lesson in
                        Button {
                            onOpen(lesson, mode)
                        } label: {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("レッスン \(index + 1)・\(repository.difficulty(of: lesson).rawValue)")
                                        .font(.caption)
                                        .foregroundStyle(ink.opacity(0.75))
                                    Text(lesson.title)
                                        .font(.headline)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.footnote.weight(.semibold))
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                            .background(.white, in: RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(maxWidth: 560)
            .padding(18)
            .frame(maxWidth: .infinity)
        }
        .background(paper.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }
}

private struct SeriesCover: View {
    let asset: String
    let height: CGFloat

    var body: some View {
        Rectangle()
            .fill(muted)
            .frame(height: height)
            .overlay {
                GeometryReader { geometry in
                    Image(asset)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .clipped()
                }
            }
            .accessibilityHidden(true)
    }
}
