import Testing

@testable import MyFanCore

// MARK: - 电量着色分档

@Test func batteryLevelBandThresholds() {
    #expect(BatteryRules.levelBand(forPercent: 0) == .low)
    #expect(BatteryRules.levelBand(forPercent: 19.9) == .low)
    #expect(BatteryRules.levelBand(forPercent: 20) == .medium)
    #expect(BatteryRules.levelBand(forPercent: 49.9) == .medium)
    #expect(BatteryRules.levelBand(forPercent: 50) == .normal)
    #expect(BatteryRules.levelBand(forPercent: 100) == .normal)
}

@Test func batteryLevelBandWithoutReadingIsNormal() {
    #expect(BatteryRules.levelBand(forPercent: nil) == .normal)
}

// MARK: - 健康度

@Test func batteryHealthFromCapacities() {
    // 本机实测：NominalChargeCapacity 6988 / DesignCapacity 8694 ≈ 80%，与系统信息一致。
    let health = BatteryRules.healthPercent(fullChargeCapacity: 6988, designCapacity: 8694)

    #expect(abs((health ?? -1) - 80.377) < 0.01)
}

@Test func batteryHealthIsCappedAtHundred() {
    #expect(BatteryRules.healthPercent(fullChargeCapacity: 5200, designCapacity: 5000) == 100)
}

@Test func batteryHealthIsNilForMissingOrInvalidCapacity() {
    #expect(BatteryRules.healthPercent(fullChargeCapacity: nil, designCapacity: 5000) == nil)
    #expect(BatteryRules.healthPercent(fullChargeCapacity: 4000, designCapacity: nil) == nil)
    #expect(BatteryRules.healthPercent(fullChargeCapacity: 4000, designCapacity: 0) == nil)
    #expect(BatteryRules.healthPercent(fullChargeCapacity: -1, designCapacity: 5000) == nil)
}

@Test func fullChargeCapacityPrefersNominalThenRawMax() {
    #expect(BatteryRules.fullChargeCapacity(nominal: 6988, rawMax: 6700, fullCharge: 6744) == 6988)
    #expect(BatteryRules.fullChargeCapacity(nominal: nil, rawMax: 6700, fullCharge: 6744) == 6700)
    #expect(BatteryRules.fullChargeCapacity(nominal: 0, rawMax: nil, fullCharge: 6744) == 6744)
    #expect(BatteryRules.fullChargeCapacity(nominal: nil, rawMax: nil, fullCharge: nil) == nil)
}

// MARK: - 充电状态

@Test func batteryChargeStateMapping() {
    #expect(
        BatteryRules.chargeState(onExternalPower: false, isCharging: false, isCharged: false, percent: 60)
            == .discharging
    )
    #expect(
        BatteryRules.chargeState(onExternalPower: true, isCharging: true, isCharged: false, percent: 60) == .charging
    )
    #expect(
        BatteryRules.chargeState(onExternalPower: true, isCharging: false, isCharged: true, percent: 99) == .charged
    )
    #expect(
        BatteryRules.chargeState(onExternalPower: true, isCharging: false, isCharged: false, percent: 100) == .charged
    )
    // 优化充电在 80% 暂停时：接着电源但未充电。
    #expect(
        BatteryRules.chargeState(onExternalPower: true, isCharging: false, isCharged: false, percent: 80)
            == .pluggedNotCharging
    )
}

// MARK: - 时间

@Test func batteryMinutesRejectSentinelsAndEstimates() {
    #expect(BatteryRules.validMinutes(nil) == nil)
    #expect(BatteryRules.validMinutes(-1) == nil)
    #expect(BatteryRules.validMinutes(0) == nil)
    #expect(BatteryRules.validMinutes(65_535) == nil)
    #expect(BatteryRules.validMinutes(178) == 178)
}

@Test func batteryRelevantMinutesFollowState() {
    #expect(BatteryRules.relevantMinutes(state: .charging, timeToEmpty: 300, timeToFull: 45) == 45)
    #expect(BatteryRules.relevantMinutes(state: .discharging, timeToEmpty: 300, timeToFull: 45) == 300)
    #expect(BatteryRules.relevantMinutes(state: .charged, timeToEmpty: 300, timeToFull: 45) == nil)
    #expect(BatteryRules.relevantMinutes(state: .pluggedNotCharging, timeToEmpty: 300, timeToFull: 45) == nil)
}

@Test func batteryDurationFormatting() {
    let parts = BatteryRules.durationComponents(minutes: 125)
    #expect(parts?.hours == 2)
    #expect(parts?.minutes == 5)

    #expect(BatteryRules.compactDuration(minutes: 125) == "2:05")
    #expect(BatteryRules.compactDuration(minutes: 45) == "0:45")
    #expect(BatteryRules.compactDuration(minutes: 65_535) == nil)
    #expect(BatteryRules.durationComponents(minutes: -1) == nil)
}

// MARK: - 温度

@Test func batteryTemperaturePrefersRegistryCentiCelsius() {
    #expect(BatteryRules.temperatureCelsius(registryCentiCelsius: 3050, smcCelsius: [40]) == 30.5)
}

@Test func batteryTemperatureFallsBackToSMCAverage() {
    let celsius = BatteryRules.temperatureCelsius(registryCentiCelsius: nil, smcCelsius: [33.4, 32.8, 33.4])

    #expect(abs((celsius ?? -1) - 33.2) < 0.001)
}

@Test func batteryTemperatureDropsImplausibleReadings() {
    #expect(BatteryRules.temperatureCelsius(registryCentiCelsius: 0, smcCelsius: [-1, 0, 130]) == nil)
    #expect(BatteryRules.temperatureCelsius(registryCentiCelsius: nil, smcCelsius: []) == nil)
    #expect(BatteryRules.temperatureCelsius(registryCentiCelsius: nil, smcCelsius: [0, 31]) == 31)
}
