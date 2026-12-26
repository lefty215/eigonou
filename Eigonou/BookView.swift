import SwiftUI

extension ContentRepository {
    /// 本の難しさの目安。1文の平均の単語数を四捨五入する。
    func levelLabel(of series: LessonSeries) -> String {
        "\(Int(averageWords(of: series).rounded()))語レベル"
    }
}

/// 読み物（記事シリーズ）の一覧。
struct BookView: View {
    let repository: ContentRepository
    @Binding var path: [Destination]
    let onHome: () -> Void
    @AppStorage("lastPracticeMode") private var lastPracticeMode: TrainingMode = .reading
    @AppStorage("favoriteLessonIDs") private var storedFavorites = Data()
    @AppStorage("homeSeriesSortOrder") private var seriesSortOrder = SeriesSortOrder.easiest
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var genreID: String?
    @State private var completionFilter = SeriesCompletionFilter.all
    @State private var completedIDs: [TrainingMode: Set<String>]?
    @State private var showingFavorites = false
    @State private var showingGenres = false

    enum Destination: Hashable {
        case series(String)
        case practice(lessonID: String, seriesID: String?, mode: TrainingMode)
    }

    private var genres: [Category] { repository.categories.filter { $0.axis == .genre } }
    private var visibleSeries: [LessonSeries] {
        let matches = repository.series.filter { series in
            guard genreID == nil || series.genreID == genreID else { return false }
            if completionFilter == .all { return true }
            guard let completedIDs else { return false }
            return completionFilter.includes(series.lessonIDs, completed: completedIDs)
        }
        return seriesSortOrder.sorted(matches, in: repository)
    }
    private enum GridEntry: Identifiable {
        case series(LessonSeries)
        case ad(Int)

        var id: String {
            switch self {
            case .series(let series): series.id
            case .ad(let index): "ad-\(index)"
            }
        }
    }
    /// 10冊ごとに広告を1枠はさむ。
    private var gridItems: [GridEntry] {
        visibleSeries.enumerated().flatMap { index, series -> [GridEntry] in
            let count = index + 1
            guard Ads.isAvailable, count.isMultiple(of: BookAdSlot.interval) else { return [.series(series)] }
            return [.series(series), .ad(count / BookAdSlot.interval)]
        }
    }
    /// ブックをまだ1本もクリアしていない人にすすめるシリーズ。
    private var firstSeries: LessonSeries? {
        guard genreID == nil, completionFilter == .all, let completedIDs else { return nil }
        let cleared = completedIDs.values.reduce(into: Set<String>()) { $0.formUnion($1) }
        guard repository.series.allSatisfy({ cleared.isDisjoint(with: $0.lessonIDs) }) else { return nil }
        return repository.series.first { $0.id == "travel-english" }
    }
    private var favoriteLessonIDs: Set<String> {
        (try? JSONDecoder().decode(Set<String>.self, from: storedFavorites)) ?? []
    }
    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: dynamicTypeSize.isAccessibilitySize ? 1 : 2)
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack(spacing: 8) {
                        Text("ブック")
                            .font(.largeTitle.weight(.heavy))
                            .accessibilityAddTraits(.isHeader)
                        Spacer()
                        HeaderButton(label: "お気に入り", icon: "bookmark") { showingFavorites = true }
                    }

                    if let firstSeries { firstSeriesCard(firstSeries) }

                    if genreID == nil && completionFilter == .all { featuredShelves }

                    genrePicker

                    if completionFilter != .all && completedIDs == nil {
                        ContentUnavailableView("学習履歴を読み込めませんでした", systemImage: "exclamationmark.triangle")
                    } else if visibleSeries.isEmpty {
                        ContentUnavailableView("条件に合うシリーズがありません", systemImage: "books.vertical")
                    } else {
                        LazyVGrid(columns: columns, alignment: .leading, spacing: 16) {
                            ForEach(gridItems) { item in
                                switch item {
                                case .series(let series):
                                    Button {
                                        path.append(.series(series.id))
                                    } label: {
                                        seriesCard(series)
                                    }
                                    .buttonStyle(.plain)
                                case .ad(let index):
                                    BookAdCard(index: index)
                                }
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
            .onAppear { completedIDs = try? TrainingHistoryRepository().completedLessonIDsByMode() }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Destination.self) { destination in
                switch destination {
                case .series(let id):
                    if let series = repository.series(id: id) {
                        SeriesView(series: series, repository: repository,
                                   genre: repository.featured.contains { $0.id == id } ? "おすすめ" : genreLabel(series.genreID)) { lesson, mode in
                            open(lesson, in: series, mode: mode)
                        }
                    }
                case let .practice(id, seriesID, mode):
                    StudyView(repository: repository, initialLesson: repository.lesson(id: id), series: repository.series(id: seriesID),
                              mode: mode, onHome: onHome)
                }
            }
        }
        .sheet(isPresented: $showingFavorites) { favoritesSheet }
        .sheet(isPresented: $showingGenres) { genresSheet }
        .foregroundStyle(ink)
        .tint(ink)
    }

    /// 全レッスンから選んだ読み物を、テーマごとの棚で並べる。
    private var featuredShelves: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("おすすめの読み物")
                .font(.title3.bold())
                .accessibilityAddTraits(.isHeader)
            Text("読みやすく、短くまとまったレッスンを選びました。")
                .font(.subheadline)
                .foregroundStyle(ink.opacity(0.8))
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(SeriesSortOrder.easiest.sorted(repository.featured, in: repository)) { shelf in
                        Button {
                            path.append(.series(shelf.id))
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                SeriesCover(asset: shelf.cover, height: 104, level: repository.levelLabel(of: shelf))
                                    .clipShape(RoundedRectangle(cornerRadius: 14))
                                Text(shelf.title)
                                    .font(.subheadline.bold())
                                    .fixedSize(horizontal: false, vertical: true)
                                Text("\(shelf.lessonIDs.count)レッスン")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(ink.opacity(0.75))
                            }
                            .multilineTextAlignment(.leading)
                            .frame(width: 168, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
    }

    private var genrePicker: some View {
        VStack(alignment: .leading, spacing: 9) {
            ViewThatFits(in: .horizontal) {
                HStack {
                    seriesHeading.fixedSize(horizontal: true, vertical: false)
                    Spacer(minLength: 0)
                    genreActions
                }
                VStack(alignment: .leading, spacing: 0) {
                    seriesHeading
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

    private var seriesHeading: some View {
        Text("すべての記事")
            .font(.title3.bold())
            .accessibilityAddTraits(.isHeader)
    }

    private var genreActions: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                seriesSortMenu
                genreListButton
                completionFilterMenu
            }
            VStack(alignment: .leading, spacing: 0) {
                seriesSortMenu
                genreListButton
                completionFilterMenu
            }
        }
        .font(.subheadline.weight(.semibold))
    }

    private var seriesSortMenu: some View {
        Menu {
            Picker("並び替え", selection: $seriesSortOrder) {
                ForEach(SeriesSortOrder.allCases, id: \.self) { order in
                    Text(order.rawValue).tag(order)
                }
            }
            .pickerStyle(.inline)
        } label: {
            Label("並び替え", systemImage: "arrow.up.arrow.down")
                .frame(minHeight: 44)
                .fixedSize(horizontal: true, vertical: false)
        }
        .accessibilityValue(seriesSortOrder.rawValue)
    }

    private var completionFilterMenu: some View {
        Menu {
            Picker("クリア状況", selection: $completionFilter) {
                ForEach(SeriesCompletionFilter.allCases, id: \.self) { filter in
                    Text(filter.rawValue).tag(filter)
                }
            }
            .pickerStyle(.inline)
        } label: {
            Image(systemName: completionFilter == .all
                  ? "line.3.horizontal.decrease.circle"
                  : "line.3.horizontal.decrease.circle.fill")
                .font(.title3)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("クリア状況")
        .accessibilityValue(completionFilter.rawValue)
    }

    private var genreListButton: some View {
        Button {
            showingGenres = true
        } label: {
            Text("ジャンル一覧")
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
            SeriesCover(asset: series.cover, height: 125, level: repository.levelLabel(of: series))
                .overlay {
                    LinearGradient(
                        stops: [
                            .init(color: .black.opacity(0.67), location: 0),
                            .init(color: .clear, location: 0.38)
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
            VStack(alignment: .leading, spacing: 6) {
                Text(series.title)
                    .font(.headline.weight(.bold))
                    .fixedSize(horizontal: false, vertical: true)
                Text(series.summary)
                    .font(.subheadline)
                    .foregroundStyle(ink.opacity(0.8))
                    .fixedSize(horizontal: false, vertical: true)
                Text("\(series.lessonIDs.count)レッスン")
                    .font(.caption.weight(.semibold))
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

    private func firstSeriesCard(_ series: LessonSeries) -> some View {
        Button {
            path.append(.series(series.id))
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("最初の1冊におすすめ").font(.caption.weight(.semibold))
                    Text(series.title).font(.headline)
                    Text("\(repository.levelLabel(of: series))・短い文が中心です").font(.subheadline)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right").accessibilityHidden(true)
            }
            .padding(14)
            .background(lemon, in: RoundedRectangle(cornerRadius: 16))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
    @State private var completedIDs: [TrainingMode: Set<String>] = [:]

    private var lessons: [Lesson] { repository.lessons(in: series) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 15) {
                SeriesCover(asset: series.cover, height: 182, level: repository.levelLabel(of: series))
                    .clipShape(RoundedRectangle(cornerRadius: 18))
                Text("\(genre)・\(lessons.count)レッスン")
                    .font(.subheadline)
                    .foregroundStyle(ink.opacity(0.75))
                Text(series.title)
                    .font(.largeTitle.bold())
                    .accessibilityAddTraits(.isHeader)
                Text(series.summary)
                    .font(.body)
                Text("クリア状況").font(.subheadline.weight(.semibold))
                PracticeModePicker(mode: $mode)
                if let note = LessonAccess.shared.note {
                    Text(note).font(.subheadline)
                }
                LessonPracticeList(lessons: lessons, completedIDs: completedIDs, listMode: mode,
                                   isLocked: LessonAccess.shared.isLocked, onOpen: onOpen)
            }
            .frame(maxWidth: 560)
            .padding(18)
            .frame(maxWidth: .infinity)
        }
        .onAppear {
            if let loaded = try? TrainingHistoryRepository().completedLessonIDsByMode() {
                completedIDs = loaded
            }
        }
        .background(paper.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }
}

struct SeriesCover: View {
    let asset: String
    let height: CGFloat
    let level: String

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
                .accessibilityHidden(true)
            }
            .overlay(alignment: .bottomLeading) {
                Text(level)
                    .font(.headline.weight(.heavy))
                    .foregroundStyle(ink)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(lemon, in: Capsule())
                    .padding(8)
            }
    }
}
