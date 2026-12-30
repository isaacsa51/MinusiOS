//
//  DemoData.swift
//  minus
//

import Foundation

/// A made-up budget to look around the app with: an 18-day period on its third
/// day, and three finished ones behind it.
///
/// Every date hangs off `referenceDate`, so it reads the same whenever it is
/// loaded. Nothing here is random, for the same reason.
struct DemoData {
    let currentPeriod: PeriodKey
    /// Most recent first.
    let pastPeriods: [PeriodKey]
    let transactions: [Transaction]
    /// The charges of earlier months that were already paid.
    let occurrences: [RecurrentOccurrence]

    static let periodDays = 18
    static let dayInPeriod = 3

    /// What tells a demo period from one of the user's.
    private static let externalIdPrefix = "demo-"

    static func isDemo(_ period: PeriodKey) -> Bool {
        period.externalId?.hasPrefix(externalIdPrefix) == true
    }

    enum CategoryKind: CaseIterable {
        case groceries, coffee, transport, restaurants, entertainment, home, health, clothes
        case internet, phone, streaming, gym, music
        case freelance, refund

        var name: String {
            switch self {
            case .groceries: return String(localized: "Groceries")
            case .coffee: return String(localized: "Coffee")
            case .transport: return String(localized: "Transport")
            case .restaurants: return String(localized: "Restaurants")
            case .entertainment: return String(localized: "Entertainment")
            case .home: return String(localized: "Home")
            case .health: return String(localized: "Health")
            case .clothes: return String(localized: "Clothes")
            case .internet: return String(localized: "Internet")
            case .phone: return String(localized: "Phone plan")
            case .streaming: return String(localized: "Streaming")
            case .gym: return String(localized: "Gym")
            case .music: return String(localized: "Music")
            case .freelance: return String(localized: "Freelance work")
            case .refund: return String(localized: "Refund")
            }
        }
    }

    init(
        currency: String,
        categoryIds: [CategoryKind: UUID],
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) {
        let today = calendar.startOfDay(for: referenceDate)

        func day(_ offset: Int, from date: Date) -> Date {
            calendar.date(byAdding: .day, value: offset, to: date) ?? date
        }

        func makePeriod(start: Date, days: Int, budget: Decimal) -> PeriodKey {
            PeriodKey(
                id: UUID(), startDate: start,
                endDate: PeriodKey.endOfDay(day(days - 1, from: start), calendar: calendar),
                mappingNode: .activeBucket, totalBudget: budget, currency: currency,
                remainingStrategy: .SPLIT_EQUALLY, periodType: .monthly, daysInPeriod: days,
                externalId: Self.externalIdPrefix + UUID().uuidString
            )
        }

        let start = day(-(Self.dayInPeriod - 1), from: today)
        let current = makePeriod(start: start, days: Self.periodDays, budget: 9000)
        // The middle one ends up overspent.
        let past = [Decimal(10000), 8000, 9500].enumerated().map { index, budget in
            makePeriod(start: day(-30 * (index + 1), from: start), days: 30, budget: budget)
        }

        func make(
            _ kind: CategoryKind, _ amount: Decimal, on date: Date, at hour: Int, _ minute: Int = 0,
            in period: PeriodKey, frequency: RecurrentFrequency? = nil, subscriptionDay: Int? = nil,
            isIncome: Bool = false, note: String? = nil, source: UUID? = nil
        ) -> Transaction {
            let time = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: date) ?? date
            return Transaction(
                id: UUID(), amount: amount,
                // Loaded early in the morning, today's lunch hasn't happened.
                createdAt: min(time, referenceDate),
                clientGeneratedId: UUID().uuidString, periodId: period.id,
                recurrentFrequency: frequency, subscriptionDay: subscriptionDay,
                categoryId: categoryIds[kind] ?? UUID(), categoryName: kind.name,
                isIncome: isIncome, extraNote: note,
                // The numpad records every income as an adjustment.
                isAdjustment: isIncome, sourceTransactionId: source
            )
        }

        let second = day(1, from: start)
        var transactions = [
            make(.transport, 85, on: start, at: 8, 40, in: current),
            make(.groceries, 412, on: start, at: 11, 20, in: current,
                 note: String(localized: "Groceries for the week")),
            make(.freelance, 600, on: start, at: 13, 5, in: current, isIncome: true),
            make(.gym, 180, on: start, at: 18, 30, in: current, frequency: .WEEKLY),

            make(.coffee, 62, on: second, at: 9, 10, in: current),
            make(.music, 129, on: second, at: 10, 0, in: current, frequency: .MONTHLY,
                 subscriptionDay: calendar.component(.day, from: second)),
            make(.refund, 150, on: second, at: 16, 45, in: current, isIncome: true),
            make(.restaurants, 265, on: second, at: 20, 15, in: current,
                 note: String(localized: "Dinner with friends")),

            make(.coffee, 58, on: today, at: 8, 15, in: current),
            make(.transport, 72, on: today, at: 9, 5, in: current),
            make(.restaurants, 145, on: today, at: 13, 30, in: current)
        ]

        // Monthly charges started two months back, so this period has some
        // still to come: soon, next week, and later on.
        var occurrences: [RecurrentOccurrence] = []
        for (kind, amount, daysAhead) in [
            (CategoryKind.internet, Decimal(549), 2), (.phone, 299, 5), (.streaming, 219, 9)
        ] {
            let due = day(daysAhead, from: today)
            guard let first = calendar.date(byAdding: .month, value: -2, to: due),
                  let last = calendar.date(byAdding: .month, value: -1, to: due),
                  let firstPeriod = past.first(where: { $0.contains(first) }),
                  let lastPeriod = past.first(where: { $0.contains(last) })
            else { continue }

            let template = make(
                kind, amount, on: first, at: 10, in: firstPeriod, frequency: .MONTHLY,
                subscriptionDay: calendar.component(.day, from: due)
            )
            transactions.append(template)
            transactions.append(make(kind, amount, on: last, at: 10, in: lastPeriod, source: template.id))
            occurrences.append(RecurrentOccurrence(
                transactionExternalId: template.clientGeneratedId, occurrenceDate: last, status: .PAID
            ))
        }

        // A month of ordinary spending, walked at a different offset in each
        // period so no two of them look alike.
        let pattern: [(CategoryKind, Int)] = [
            (.groceries, 640), (.coffee, 65), (.transport, 120), (.restaurants, 285),
            (.transport, 48), (.entertainment, 320), (.home, 410), (.coffee, 58),
            (.groceries, 512), (.health, 235), (.restaurants, 198), (.transport, 95),
            (.clothes, 599)
        ]
        for (index, period) in past.enumerated() {
            for offset in 0..<period.daysInPeriod where (offset + index) % 9 != 8 {
                let date = day(offset, from: period.startDate)
                let (kind, base) = pattern[(offset + index * 4) % pattern.count]
                let amount = base * (90 + (offset * 7 + index * 13) % 25) / 100
                transactions.append(
                    make(kind, Decimal(amount), on: date, at: 10 + offset % 9, 25, in: period)
                )
                if offset % 3 == 0 {
                    transactions.append(
                        make(.coffee, Decimal(48 + offset), on: date, at: 8, 30, in: period)
                    )
                }
            }
            transactions.append(make(
                .freelance, Decimal(1200 - index * 250), on: day(11, from: period.startDate),
                at: 12, in: period, isIncome: true
            ))
        }

        self.currentPeriod = current
        self.pastPeriods = past
        self.transactions = transactions
        self.occurrences = occurrences
    }
}

private extension PeriodKey {
    func contains(_ date: Date) -> Bool {
        date >= startDate && date <= effectiveEndDate
    }
}
