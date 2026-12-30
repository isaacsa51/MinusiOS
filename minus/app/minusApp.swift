//
//  minusApp.swift
//  minus
//
//  Created by Isaac Emmanuel Serrano Altamirano on 07/05/26.
//

import SwiftUI
import SwiftData
import SwiftThemeKit
import UserNotifications

@main
struct minusApp: App {

    // Create single instance of the navigator(router)
    @State private var router = NavigationRouter()
    @State private var themeManager = ThemeManager()
    @AppStorage("onboardingCompleted") private var onboardingCompleted = false

    let container: ModelContainer
    private let dependencies: AppDependencies

    init() {
        container = ModelContainerProvider.makeContainer()
        let periodRepository = PeriodReportRepositoryImpl(context: container.mainContext)
        let transactionRepository = TransactionRepositoryImpl(context: container.mainContext)
        let categoryRepository = CategoryRepositoryImpl(context: container.mainContext)
        dependencies = AppDependencies(
            transactionRepository: transactionRepository,
            periodRepository: periodRepository,
            categoryRepository: categoryRepository,
            savingsPocketRepository: SavingsPocketRepositoryImpl(context: container.mainContext),
            savingsPreferencesRepository: UserDefaultsSavingsPreferencesRepository(),
            recurrentOccurrenceRepository: RecurrentOccurrenceRepositoryImpl(context: container.mainContext),
            splitModePreferenceRepository: UserDefaultsSplitModePreferenceRepository(),
            creditCardPreferenceRepository: UserDefaultsCreditCardPreferenceRepository(),
            reservedChargesPreferenceRepository: UserDefaultsReservedChargesPreferenceRepository()
        )

        // Someone who already has a budget is not a new install: showing them
        // the welcome screen after an update would be a regression. This runs
        // synchronously, before the first frame, so there's no flash of it.
        if !UserDefaults.standard.bool(forKey: "onboardingCompleted"),
           let existingPeriods = try? container.mainContext.fetchCount(
               FetchDescriptor<PeriodEntity>()
           ),
           existingPeriods > 0 {
            UserDefaults.standard.set(true, forKey: "onboardingCompleted")
        }

        UNUserNotificationCenter.current().delegate = NotificationPresenter.shared
        RecurringNotificationService.requestAuthorizationIfNeeded()

        // Self-heals both widget snapshots for state that already existed before
        // this sync existed, or if a reload was ever missed — not just on mutation.
        Task { @MainActor in
            // No-op once the table has rows, so this only pays off on the
            // first launch after categories became rows of their own.
            try? await BackfillCategoriesUseCase(
                categoryRepository: categoryRepository,
                transactionRepository: transactionRepository
            ).execute()

            let active = try? await periodRepository.getActivePeriod()
            BudgetOverviewSnapshotWriter.refresh(activePeriod: active)

            guard let active else {
                SpendingHeatmapSnapshotWriter.refresh(period: nil, expenses: [])
                return
            }
            let analytics = try? await GetPeriodAnalyticsUseCase(transactionRepository: transactionRepository)
                .execute(periodId: active.id)
            SpendingHeatmapSnapshotWriter.refresh(period: active, expenses: analytics?.expenses ?? [])
        }
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if onboardingCompleted {
                    main
                } else {
                    OnboardingView()
                }
            }
            // `Color.minus` is a global the theme manager swaps, so nothing
            // redraws on its own. Keying the tree on the revision rebuilds it
            // once when the palette changes, and never otherwise.
            .id(themeManager.revision)
            .preferredColorScheme(themeManager.colorScheme)
            .environment(themeManager)
        }
    }

    private var main: some View {
        NavigationStack(path: $router.path) {
                ThemeProvider(light: AppTheme.light, dark: AppTheme.dark) {
                    // initial screen is numpad
                    EditorView()
                        .navigationDestination(for: Destinations.self) { destination in
                            // here the Router checks what to render
                            switch destination {
                            case .editor:
                                EditorView()
                            case .settings:
                                SettingsView()
                            case .appearance:
                                AppearanceScreen()
                            case .savings:
                                SavingsSettingsScreen()
                            case .featureLab:
                                FeatureLabScreen()
                            case .csvGuide:
                                CsvGuideScreen()
                            case .bugReport:
                                BugReportScreen()
                            case .history:
                                HistoryScreen()
                            case .analytics(let periodId):
                                AnalyticsView(periodId: periodId)
                            case .subscriptions:
                                SubscriptionsScreen()
                            case .pastPeriods:
                                PastPeriodsView()
                            }
                        }
                        .tint(Color.minus.primaryAction)
                }
            }
        .ignoresSafeArea(.keyboard)
        .environment(router)
        .environment(\.dependencies, dependencies)
        .modelContainer(container)
    }
}
