import XCTest
import SwiftData
@testable import DiPo

/// Every phone with DiPo on it holds a store written WITHOUT a schema version.
/// Declaring V1 must open those stores as they are — if it didn't, every user
/// would land in StoreRecovery's quarantine on the update that ships this.
@MainActor
final class StoreMigrationTests: XCTestCase {

    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("StoreMigrationTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        StoreRecovery.acknowledge()
    }

    override func tearDownWithError() throws {
        StoreRecovery.acknowledge()
        UserDefaults.standard.removeObject(forKey: "dipo_store_unplanned_migration")
        try? FileManager.default.removeItem(at: dir)
    }

    /// Writes a store the way builds before versioning did: a bare Schema of
    /// the V1 models, no migration plan. V1's models are the frozen copies, so
    /// this is exactly the shape on phones running 3.3 and earlier.
    private func writeUnversionedStore(at url: URL) throws -> (cardID: UUID, txID: UUID) {
        let schema = Schema(DiPoSchemaV1.models)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url))
        let context = ModelContext(container)
        let card = DiPoSchemaV1.BankCard()
        card.holderName = "Lama"
        card.cardNumber = "423456••••••7890"
        card.balance = 1_250_000
        card.currency = "IDR"
        context.insert(card)
        let tx = DiPoSchemaV1.TxRecord()
        tx.name = "Pupuk"
        tx.amount = 85_000
        tx.currency = "IDR"
        tx.categoryRaw = "other"
        context.insert(tx)
        card.transactions.append(tx)
        try context.save()
        return (card.id, tx.id)
    }

    /// The frozen V1 copies must describe the same store as the live classes
    /// did before V2: same entities, same stored properties.
    func testFrozenV1MatchesTheLiveModelsMinusWhatV2Added() {
        let v1 = SchemaFingerprintTests.fingerprint(Schema(versionedSchema: DiPoSchemaV1.self))
        let v2 = SchemaFingerprintTests.fingerprint(Schema(versionedSchema: DiPoSchemaV2.self))
        let v2WithoutAssets = v2.split(separator: "\n").filter { !$0.hasPrefix("PhysicalAsset.") }
        XCTAssertEqual(v1.split(separator: "\n"), v2WithoutAssets)
    }

    /// Frozen V2 is the live models without what V3 added.
    func testFrozenV2MatchesTheLiveModelsMinusWhatV3Added() {
        let v2 = SchemaFingerprintTests.fingerprint(Schema(versionedSchema: DiPoSchemaV2.self))
        let v3 = SchemaFingerprintTests.fingerprint(Schema(versionedSchema: DiPoSchemaV3.self))
        XCTAssertEqual(v2.split(separator: "\n"),
                       v3.split(separator: "\n").filter { !$0.hasPrefix("PhysicalAsset.boughtUsed:") })
    }

    /// Frozen V3 is the live models without what V4 added.
    func testFrozenV3MatchesTheLiveModelsMinusWhatV4Added() {
        let v3 = SchemaFingerprintTests.fingerprint(Schema(versionedSchema: DiPoSchemaV3.self))
        let v4 = SchemaFingerprintTests.fingerprint(Schema(versionedSchema: DiPoSchemaV4.self))
        XCTAssertEqual(v3.split(separator: "\n"),
                       v4.split(separator: "\n").filter { !$0.hasPrefix("HeldWant.") })
    }

    /// Frozen V4 is the live models without what V5 added: the holding's goal
    /// and its inverse.
    func testFrozenV4MatchesTheLiveModelsMinusWhatV5Added() {
        let v4 = SchemaFingerprintTests.fingerprint(Schema(versionedSchema: DiPoSchemaV4.self))
        let v5 = SchemaFingerprintTests.fingerprint(Schema(versionedSchema: DiPoSchemaV5.self))
        XCTAssertEqual(v4.split(separator: "\n"),
                       v5.split(separator: "\n").filter {
                           $0 != "InvestmentHolding.goal -> SavingsGoal" && $0 != "SavingsGoal.holdings -> InvestmentHolding[]"
                       })
    }

    /// Frozen V5 is the live models without what V6 added: the holding a
    /// monthly expense buys.
    func testFrozenV5MatchesTheLiveModelsMinusWhatV6Added() {
        let v5 = SchemaFingerprintTests.fingerprint(Schema(versionedSchema: DiPoSchemaV5.self))
        let v6 = SchemaFingerprintTests.fingerprint(Schema(versionedSchema: DiPoSchemaV6.self))
        XCTAssertEqual(v5.split(separator: "\n"),
                       v6.split(separator: "\n").filter { $0 != "RecurringExpense.holdingID: Optional<UUID>?" })
    }

    /// A phone on 3.5 (up to 217) holds a V5 store. Its monthly expenses come
    /// through V6 as they were, buying nothing until one is linked to a holding.
    func testV5StoreOpensAsCurrentWithItsPlansBuyingNothing() throws {
        let url = dir.appendingPathComponent("default.store")
        let schemaV5 = Schema(DiPoSchemaV5.models)
        let planID: UUID, holdingID: UUID
        do {
            let container = try ModelContainer(for: schemaV5,
                                               configurations: ModelConfiguration(schema: schemaV5, url: url))
            let context = ModelContext(container)
            let plan = DiPoSchemaV1.RecurringExpense()
            plan.label = "Tabungan emas"
            plan.amount = 150_000
            plan.dayOfMonth = 5
            plan.currency = "IDR"
            plan.categoryRaw = "Commitment"
            plan.isActive = true
            plan.lastChargedMonth = 11
            plan.lastChargedYear = 2026
            context.insert(plan)
            let holding = InvestmentHolding(type: .gold, name: "Emas", symbol: GoldFeed.symbol,
                                            currency: "IDR", lastPrice: 1_000_000)
            context.insert(holding)
            try context.save()
            planID = plan.id
            holdingID = holding.id
        }

        let schema = Schema(versionedSchema: DiPoSchemaCurrent.self)
        let container = try ModelContainer(for: schema, migrationPlan: DiPoMigrationPlan.self,
                                           configurations: ModelConfiguration(schema: schema, url: url))
        let context = ModelContext(container)
        let plans = try context.fetch(FetchDescriptor<RecurringExpense>())
        XCTAssertEqual(plans.map(\.id), [planID])
        let plan = try XCTUnwrap(plans.first)
        XCTAssertEqual(plan.label, "Tabungan emas")
        XCTAssertEqual(plan.amount, 150_000)
        XCTAssertEqual(plan.dayOfMonth, 5)
        XCTAssertEqual(plan.lastChargedMonth, 11)
        XCTAssertEqual(plan.lastChargedYear, 2026)
        XCTAssertTrue(plan.autoRecord)
        XCTAssertNil(plan.holdingID)

        plan.holdingID = holdingID
        try context.save()
        XCTAssertEqual(try context.fetch(FetchDescriptor<RecurringExpense>()).first?.holdingID, holdingID)
    }

    /// A phone on 3.3 (137–142) holds a V4 store. Its goals and holdings come
    /// through V5 as they were, each holding kept for no goal until it is
    /// chosen for one.
    func testV4StoreOpensAsCurrentWithItsHoldingsForNoGoal() throws {
        let url = dir.appendingPathComponent("default.store")
        let schemaV4 = Schema(DiPoSchemaV4.models)
        let holdingID: UUID
        do {
            let container = try ModelContainer(for: schemaV4,
                                               configurations: ModelConfiguration(schema: schemaV4, url: url))
            let context = ModelContext(container)
            let goal = DiPoSchemaV1.SavingsGoal()
            goal.name = "Holiday"
            goal.targetAmount = 120_000_000
            goal.savedAmount = 12_000_000
            context.insert(goal)
            let holding = DiPoSchemaV1.InvestmentHolding()
            holding.typeRaw = "stock"
            holding.name = "Broker A"
            holding.symbol = "TLKM"
            holding.currency = "IDR"
            holding.lastPrice = 2_750
            context.insert(holding)
            let want = DiPoSchemaV4.HeldWant()
            want.name = "Sepatu lari"
            want.amount = 450_000
            context.insert(want)
            try context.save()
            holdingID = holding.id
        }

        let schema = Schema(versionedSchema: DiPoSchemaCurrent.self)
        let container = try ModelContainer(for: schema, migrationPlan: DiPoMigrationPlan.self,
                                           configurations: ModelConfiguration(schema: schema, url: url))
        let context = ModelContext(container)
        let goals = try context.fetch(FetchDescriptor<SavingsGoal>())
        XCTAssertEqual(goals.map(\.name), ["Holiday"])
        XCTAssertEqual(goals.first?.savedAmount, 12_000_000)
        XCTAssertEqual(goals.first?.holdings.count, 0)
        let holdings = try context.fetch(FetchDescriptor<InvestmentHolding>())
        XCTAssertEqual(holdings.map(\.id), [holdingID])
        XCTAssertNil(holdings.first?.goal)
        XCTAssertEqual(try context.fetch(FetchDescriptor<HeldWant>()).map(\.name), ["Sepatu lari"])

        let goal = try XCTUnwrap(goals.first), holding = try XCTUnwrap(holdings.first)
        goal.keep(in: [holding])
        try context.save()
        XCTAssertTrue(holding.goal === goal)
    }

    /// A phone on 3.3 (113–136) holds a V3 store. Its rows come through V4 as
    /// they were, with an empty list of held wants that takes new ones.
    func testV3StoreOpensAsCurrentWithAnEmptyHoldList() throws {
        let url = dir.appendingPathComponent("default.store")
        let schemaV3 = Schema(DiPoSchemaV3.models)
        let assetID: UUID
        do {
            let container = try ModelContainer(for: schemaV3,
                                               configurations: ModelConfiguration(schema: schemaV3, url: url))
            let context = ModelContext(container)
            let goal = DiPoSchemaV1.SavingsGoal()
            goal.name = "Motor"
            goal.targetAmount = 15_000_000
            context.insert(goal)
            let asset = DiPoSchemaV3.PhysicalAsset()
            asset.kindRaw = "motorcycle"
            asset.name = "Beat"
            asset.currency = "IDR"
            asset.boughtUsed = true
            context.insert(asset)
            try context.save()
            assetID = asset.id
        }

        let schema = Schema(versionedSchema: DiPoSchemaCurrent.self)
        let container = try ModelContainer(for: schema, migrationPlan: DiPoMigrationPlan.self,
                                           configurations: ModelConfiguration(schema: schema, url: url))
        let context = ModelContext(container)
        XCTAssertEqual(try context.fetch(FetchDescriptor<SavingsGoal>()).map(\.name), ["Motor"])
        let assets = try context.fetch(FetchDescriptor<PhysicalAsset>())
        XCTAssertEqual(assets.map(\.id), [assetID])
        XCTAssertEqual(assets.first?.boughtUsed, true)
        XCTAssertEqual(try context.fetch(FetchDescriptor<HeldWant>()).count, 0)

        context.insert(HeldWant(name: "Sepatu lari", amount: 450_000, currency: "IDR", waitDays: 3))
        try context.save()
        XCTAssertEqual(try context.fetch(FetchDescriptor<HeldWant>()).map(\.name), ["Sepatu lari"])
    }

    /// A phone on 3.3 (106–112) holds a V2 store with assets in it. They come
    /// through V3 as they were, counted as bought new.
    func testV2StoreOpensAsCurrentWithItsAssets() throws {
        let url = dir.appendingPathComponent("default.store")
        let schemaV2 = Schema(DiPoSchemaV2.models)
        let assetID: UUID
        do {
            let container = try ModelContainer(for: schemaV2,
                                               configurations: ModelConfiguration(schema: schemaV2, url: url))
            let context = ModelContext(container)
            let card = DiPoSchemaV1.BankCard()
            card.holderName = "Lama"
            context.insert(card)
            let asset = DiPoSchemaV2.PhysicalAsset()
            asset.kindRaw = "car"
            asset.name = "Brio"
            asset.currency = "IDR"
            asset.purchasePrice = 175_000_000
            asset.manualValue = 101_000_000
            context.insert(asset)
            try context.save()
            assetID = asset.id
        }

        let schema = Schema(versionedSchema: DiPoSchemaCurrent.self)
        let container = try ModelContainer(for: schema, migrationPlan: DiPoMigrationPlan.self,
                                           configurations: ModelConfiguration(schema: schema, url: url))
        let context = ModelContext(container)
        XCTAssertEqual(try context.fetch(FetchDescriptor<BankCard>()).map(\.holderName), ["Lama"])
        let assets = try context.fetch(FetchDescriptor<PhysicalAsset>())
        XCTAssertEqual(assets.map(\.id), [assetID])
        XCTAssertEqual(assets.first?.purchasePrice, 175_000_000)
        XCTAssertEqual(assets.first?.manualValue, 101_000_000)
        XCTAssertEqual(assets.first?.boughtUsed, false)
    }

    func testV1StoreOpensAsCurrentWithItsRowsAndAnEmptyAssetTable() throws {
        let url = dir.appendingPathComponent("default.store")
        let ids = try writeUnversionedStore(at: url)

        let schema = Schema(versionedSchema: DiPoSchemaCurrent.self)
        let container = try ModelContainer(for: schema, migrationPlan: DiPoMigrationPlan.self,
                                           configurations: ModelConfiguration(schema: schema, url: url))
        let context = ModelContext(container)
        XCTAssertEqual(try context.fetch(FetchDescriptor<TxRecord>()).map(\.id), [ids.txID])
        XCTAssertEqual(try context.fetch(FetchDescriptor<PhysicalAsset>()).count, 0)

        context.insert(PhysicalAsset(kind: .motorcycle, name: "Beat", currency: "IDR",
                                     purchasePrice: 18_000_000, purchaseDate: .now))
        try context.save()
        XCTAssertEqual(try context.fetch(FetchDescriptor<PhysicalAsset>()).count, 1)
    }

    func testUnversionedStoreOpensUnderV1WithItsRows() throws {
        let url = dir.appendingPathComponent("default.store")
        let ids = try writeUnversionedStore(at: url)

        // Opened directly, not through StoreRecovery, so a failure is a thrown
        // error here rather than a silent quarantine.
        let schema = Schema(versionedSchema: DiPoSchemaCurrent.self)
        let container = try ModelContainer(for: schema, migrationPlan: DiPoMigrationPlan.self,
                                           configurations: ModelConfiguration(schema: schema, url: url))
        let context = ModelContext(container)

        let cards = try context.fetch(FetchDescriptor<BankCard>())
        XCTAssertEqual(cards.map(\.id), [ids.cardID])
        XCTAssertEqual(cards.first?.balance, 1_250_000)
        XCTAssertEqual(cards.first?.transactions.map(\.id), [ids.txID])
    }

    func testTheAppsOpenPathDoesNotQuarantineAnUnversionedStore() throws {
        let url = dir.appendingPathComponent("default.store")
        _ = try writeUnversionedStore(at: url)

        let schema = Schema(versionedSchema: DiPoSchemaCurrent.self)
        let container = StoreRecovery.openContainer(schema: schema,
                                                    config: ModelConfiguration(schema: schema, url: url),
                                                    migrationPlan: DiPoMigrationPlan.self)
        XCTAssertNil(StoreRecovery.pendingNotice)
        XCTAssertEqual(try ModelContext(container).fetch(FetchDescriptor<BankCard>()).count, 1)
    }

    /// A store the plan doesn't list (here: the full schema, opened with a plan
    /// that only knows a one-model schema) must not go to quarantine while
    /// SwiftData's own lightweight migration can still open it — and whatever
    /// happens, the bytes as they were must survive somewhere.
    func testStoreThePlanDoesNotListIsCopiedThenOpenedWithoutThePlan() throws {
        let url = dir.appendingPathComponent("default.store")
        _ = try writeUnversionedStore(at: url)
        let original = try Data(contentsOf: url)

        let schema = Schema(versionedSchema: OneModelSchema.self)
        let container = StoreRecovery.openContainer(schema: schema,
                                                    config: ModelConfiguration(schema: schema, url: url),
                                                    migrationPlan: OneModelPlan.self)
        XCTAssertNil(StoreRecovery.pendingNotice, "should not have quarantined")
        XCTAssertNoThrow(try ModelContext(container).fetch(FetchDescriptor<DayCheckIn>()))

        // If SwiftData refused the plan (the case this path exists for), the
        // copy taken before the unplanned migration holds the original bytes.
        let root = dir.appendingPathComponent("StoreQuarantine")
        let copies = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
        for copy in copies {
            XCTAssertTrue(copy.hasSuffix("-before-unplanned-migration"))
            XCTAssertEqual(try Data(contentsOf: root.appendingPathComponent(copy).appendingPathComponent("default.store")),
                           original)
        }
    }

    func testPlanEndsAtTheCurrentVersionAndOnlyMovesForward() {
        func key(_ v: Schema.Version) -> Int { v.major * 1_000_000 + v.minor * 1_000 + v.patch }
        let versions = DiPoMigrationPlan.schemas.map { key($0.versionIdentifier) }
        XCTAssertEqual(versions.last, key(DiPoSchemaCurrent.versionIdentifier))
        XCTAssertEqual(versions, versions.sorted())
        XCTAssertEqual(Set(versions).count, versions.count)
    }
}

/// A plan that knows only a one-model schema, so a full store is unknown to it.
nonisolated private enum OneModelSchema: VersionedSchema {
    static let versionIdentifier = Schema.Version(9, 0, 0)
    static var models: [any PersistentModel.Type] { [DayCheckIn.self] }
}

nonisolated private enum OneModelPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [OneModelSchema.self] }
    static var stages: [MigrationStage] { [] }
}
