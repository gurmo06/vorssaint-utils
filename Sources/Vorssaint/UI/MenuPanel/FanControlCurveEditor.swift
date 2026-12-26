// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

struct FanControlCurveEditor: View {
    let strings: FanControlFeatureStrings
    @Binding var curves: [FanControlCurve]
    @Binding var stopTemperature: Int?
    let snapshot: FanControlSnapshot
    let temperatureUnit: TemperatureUnit
    let disabled: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach(curves.indices, id: \.self) { index in
                curveRule(at: index)
                if index < curves.count - 1 { Divider().opacity(0.55) }
            }

            if let source = nextAvailableSource {
                Button {
                    curves.append(FanControlCurve(
                        sensor: source,
                        points: FanControlConfiguration.defaultCurve.points
                    ))
                } label: {
                    Label(strings.addSensor, systemImage: "plus.circle")
                }
                .buttonStyle(.borderless)
                .controlSize(.small)
                .disabled(disabled)
            }
        }
    }

    @ViewBuilder
    private func curveRule(at curveIndex: Int) -> some View {
        let curve = curveBinding(at: curveIndex)
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Picker(strings.sensor, selection: curve.sensor) {
                    ForEach(sourceOptions(at: curveIndex)) { source in
                        Text(sourceName(source)).tag(source)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .controlSize(.small)
                .disabled(disabled)

                Spacer(minLength: 4)

                if let temperature = temperature(for: curve.wrappedValue.sensor) {
                    Text(formattedTemperature(temperature))
                        .font(.system(size: 10, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                if curves.count > 1 {
                    Button {
                        if curveIndex == 0 { stopTemperature = nil }
                        curves.remove(at: curveIndex)
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help(strings.removeSensor)
                    .accessibilityLabel(strings.removeSensor)
                    .disabled(disabled)
                }
            }

            FanControlCurveGraph(points: curve.points,
                                 stopTemperature: curveIndex == 0 ? $stopTemperature : nil,
                                 zeroRPM: zeroRPM,
                                 accessibilityLabel: strings.curveGraph,
                                 disabled: disabled)
                .frame(height: 92)

            HStack {
                Text(strings.temperature)
                Spacer()
                Text(strings.fanSpeed)
                Spacer().frame(width: 20)
            }
            .font(.system(size: 9.5))
            .foregroundStyle(.secondary)

            // Previously the stop threshold could be independent of every
            // point. Keep that saved cutoff editable without rewriting the curve.
            if curveIndex == 0, let stopTemperature, !stopAtFirstPoint {
                savedStopRow(at: stopTemperature)
            }

            ForEach(curve.wrappedValue.points.indices, id: \.self) { pointIndex in
                pointRow(curveIndex: curveIndex, pointIndex: pointIndex)
            }

            if curve.wrappedValue.points.count < FanControlPolicy.maximumCurvePointCount,
               FanControlPolicy.nextCurvePoint(for: curve.wrappedValue.points) != nil {
                Button {
                    guard let updated = FanControlPolicy.addingCurvePoint(to: curves[curveIndex].points) else { return }
                    curves[curveIndex].points = updated
                } label: {
                    Label(strings.addPoint, systemImage: "plus")
                }
                .buttonStyle(.borderless)
                .controlSize(.mini)
                .disabled(disabled)
            }
        }
    }

    private func pointRow(curveIndex: Int, pointIndex: Int) -> some View {
        let point = curves[curveIndex].points[pointIndex]
        let level = levelBinding(curveIndex: curveIndex, pointIndex: pointIndex)
        let speed = level.wrappedValue == Self.stopStep ? zeroRPM : "\(point.coolingLevel)%"
        return HStack(spacing: 5) {
            Text(formattedTemperature(Double(point.temperature)))
                .font(.system(size: 10).monospacedDigit())
                .frame(width: 42, alignment: .trailing)
            Stepper(strings.temperature,
                    value: temperatureBinding(curveIndex: curveIndex,
                                              pointIndex: pointIndex),
                    in: temperatureRange(curveIndex: curveIndex, pointIndex: pointIndex))
                .labelsHidden()
                .controlSize(.mini)
                .accessibilityValue(formattedTemperature(Double(point.temperature)))
                .disabled(disabled)

            Spacer(minLength: 4)

            Text(speed)
                .font(.system(size: 10).monospacedDigit())
                .frame(minWidth: 44, alignment: .trailing)
            Stepper(strings.fanSpeed,
                    value: level,
                    in: levelRange(curveIndex: curveIndex, pointIndex: pointIndex),
                    step: FanControlPolicy.coolingLevelStep)
                .labelsHidden()
                .controlSize(.mini)
                .accessibilityValue(speed)
                .help(levelRange(curveIndex: curveIndex, pointIndex: pointIndex).contains(Self.stopStep)
                      ? strings.curveStopFansWhenCool : strings.fanSpeed)
                .disabled(disabled)

            Button {
                var points = curves[curveIndex].points
                if curveIndex == 0, pointIndex == 0, stopAtFirstPoint { stopTemperature = nil }
                points.remove(at: pointIndex)
                curves[curveIndex].points = points
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .bold))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .frame(width: 16)
            .help(strings.removePoint)
            .accessibilityLabel(strings.removePoint)
            .disabled(disabled
                      || curves[curveIndex].points.count <= FanControlPolicy.minimumCurvePointCount)
        }
    }

    // Only the editor steps below 0%. The helper receives the explicit stop
    // request and a regular 0% anchor for interpolation once the fans restart.
    static let stopStep = FanControlPolicy.minimumCoolingLevel - FanControlPolicy.coolingLevelStep

    private var zeroRPM: String { String(format: strings.rpmFormat, 0) }

    private var stopAtFirstPoint: Bool {
        curves.first?.points.first?.isStopPoint(at: stopTemperature) == true
    }

    private func savedStopRow(at temperature: Int) -> some View {
        HStack(spacing: 5) {
            Text(formattedTemperature(Double(temperature)))
                .frame(width: 42, alignment: .trailing)
            Stepper(strings.temperature, value: Binding(
                get: { stopTemperature ?? temperature },
                set: { stopTemperature = $0 }
            ), in: FanControlPolicy.fanStopActivationRange)
                .labelsHidden()
                .controlSize(.mini)
            Spacer(minLength: 4)
            Text(zeroRPM)
            Stepper(strings.fanSpeed, onIncrement: { stopTemperature = nil }, onDecrement: nil)
                .labelsHidden()
                .controlSize(.mini)
                .accessibilityValue(zeroRPM)
            Button { stopTemperature = nil } label: {
                Image(systemName: "xmark").font(.system(size: 8, weight: .bold))
            }
            .buttonStyle(.plain)
            .frame(width: 16)
            .accessibilityLabel(strings.removePoint)
        }
        .font(.system(size: 10).monospacedDigit())
        .disabled(disabled)
    }

    private func curveBinding(at index: Int) -> Binding<FanControlCurve> {
        Binding(
            get: { curves[index] },
            set: { curves[index] = $0 }
        )
    }

    func temperatureBinding(curveIndex: Int, pointIndex: Int) -> Binding<Int> {
        Binding(
            get: { curves[curveIndex].points[pointIndex].temperature },
            set: { value in
                let linked = curveIndex == 0 && pointIndex == 0 && stopAtFirstPoint
                let range = temperatureRange(curveIndex: curveIndex, pointIndex: pointIndex)
                let temperature = min(max(value, range.lowerBound), range.upperBound)
                curves[curveIndex].points[pointIndex].temperature = temperature
                if linked { stopTemperature = temperature }
            }
        )
    }

    func levelBinding(curveIndex: Int, pointIndex: Int) -> Binding<Int> {
        let first = curveIndex == 0 && pointIndex == 0
        return Binding(
            get: {
                if first && stopAtFirstPoint { return Self.stopStep }
                return curves[curveIndex].points[pointIndex].coolingLevel
            },
            set: { selection in
                if first && selection == Self.stopStep {
                    let point = curves[0].points[0]
                    guard point.coolingLevel == 0,
                          FanControlPolicy.fanStopActivationRange.contains(point.temperature) else { return }
                    stopTemperature = point.temperature
                } else {
                    guard FanControlPolicy.validCoolingLevel(selection) else { return }
                    if first && stopAtFirstPoint { stopTemperature = nil }
                    curves[curveIndex].points[pointIndex].coolingLevel = selection
                }
            }
        )
    }

    private func temperatureRange(curveIndex: Int, pointIndex: Int) -> ClosedRange<Int> {
        let points = curves[curveIndex].points
        let lower = pointIndex == 0
            ? FanControlPolicy.minimumCurveTemperature
            : points[pointIndex - 1].temperature + 1
        let maximum = curveIndex == 0 && pointIndex == 0 && stopAtFirstPoint
            ? FanControlPolicy.fanStopActivationRange.upperBound : FanControlPolicy.maximumCurveTemperature
        let upper = pointIndex == points.count - 1
            ? maximum
            : min(maximum, points[pointIndex + 1].temperature - 1)
        return lower...max(lower, upper)
    }

    func levelRange(curveIndex: Int, pointIndex: Int) -> ClosedRange<Int> {
        let points = curves[curveIndex].points
        let lower: Int
        if pointIndex > 0 {
            lower = points[pointIndex - 1].coolingLevel
        } else if curveIndex == 0 && FanControlPolicy.fanStopActivationRange.contains(points[0].temperature) {
            lower = Self.stopStep
        } else {
            lower = FanControlPolicy.minimumCoolingLevel
        }
        let upper = pointIndex == points.count - 1
            ? FanControlPolicy.maximumCoolingLevel
            : points[pointIndex + 1].coolingLevel
        return lower...max(lower, upper)
    }

    private func sourceOptions(at index: Int) -> [FanControlTemperatureSource] {
        let current = curves[index].sensor
        let detected = snapshot.availableTemperatureSources
        let base = detected.isEmpty ? Set(FanControlTemperatureSource.allCases) : detected
        let used = Set(curves.enumerated().compactMap { $0.offset == index ? nil : $0.element.sensor })
        return FanControlTemperatureSource.allCases.filter {
            ($0 == current || (base.contains($0) && !used.contains($0)))
        }
    }

    private var nextAvailableSource: FanControlTemperatureSource? {
        let used = Set(curves.map(\.sensor))
        let detected = snapshot.availableTemperatureSources
        let candidates = detected.isEmpty ? FanControlTemperatureSource.allCases
                                          : FanControlTemperatureSource.allCases.filter(detected.contains)
        return candidates.first { !used.contains($0) }
    }

    private func temperature(for source: FanControlTemperatureSource) -> Double? {
        snapshot.temperatures?.first { $0.source == source }?.celsius
    }

    private func formattedTemperature(_ celsius: Double) -> String {
        MetricFormat.temperature(celsius, unit: temperatureUnit)
    }

    private func sourceName(_ source: FanControlTemperatureSource) -> String {
        switch source {
        case .averageSoC: return strings.averageSoC
        case .hottestSoC: return strings.hottestSoC
        case .averageCPU: return strings.averageCPU
        case .hottestCPU: return strings.hottestCPU
        case .hottestGPU: return strings.hottestGPU
        }
    }
}

private extension FanControlCurvePoint {
    func isStopPoint(at threshold: Int?) -> Bool {
        coolingLevel == 0 && temperature == threshold
    }
}

struct FanControlCurveGraph: View {
    @Binding var points: [FanControlCurvePoint]
    let stopTemperature: Binding<Int?>?
    let zeroRPM: String
    let accessibilityLabel: String
    let disabled: Bool
    @State private var draggedPoint: Int?

    private var stopSelected: Bool {
        points.first?.isStopPoint(at: stopTemperature?.wrappedValue) == true
    }

    private var stopBand: CGFloat { stopTemperature == nil ? 0 : 15 }

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let curvePath = Path { path in
                for (index, point) in points.enumerated() {
                    let position = position(for: point, in: size)
                    index == 0 ? path.move(to: position) : path.addLine(to: position)
                }
            }
            ZStack {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.primary.opacity(0.035))

                ForEach(0..<5, id: \.self) { index in
                    let fraction = CGFloat(index) / 4
                    Path { path in
                        path.move(to: CGPoint(x: 6, y: 6 + fraction * (geometry.size.height - 12 - stopBand)))
                        path.addLine(to: CGPoint(x: geometry.size.width - 6,
                                                 y: 6 + fraction * (geometry.size.height - 12 - stopBand)))
                    }
                    .stroke(Color.secondary.opacity(0.14), lineWidth: 0.5)
                }

                if stopTemperature != nil {
                    Text(zeroRPM)
                        .font(.system(size: 9).monospacedDigit())
                        .foregroundStyle(stopSelected ? Color.orange : Color.secondary)
                        .position(x: geometry.size.width - 24, y: geometry.size.height - 7)
                }

                curvePath.stroke(Color.cyan,
                                 style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))

                ForEach(points.indices, id: \.self) { index in
                    Circle()
                        .fill(index == 0 && stopSelected ? Color.orange : Color.cyan)
                        .overlay(Circle().stroke(Color.white.opacity(0.9), lineWidth: 1))
                        .frame(width: draggedPoint == index ? 10 : 8,
                               height: draggedPoint == index ? 10 : 8)
                        .position(position(for: points[index], in: geometry.size))
                }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 3)
                .onChanged { value in
                    if draggedPoint == nil {
                        draggedPoint = nearestPoint(to: value.startLocation, in: size)
                    }
                    guard let draggedPoint else { return }
                    movePoint(at: draggedPoint, to: value.location, in: size)
                }
                .onEnded { _ in draggedPoint = nil }
                .exclusively(before: SpatialTapGesture().onEnded { value in
                    let location = value.location
                    let hitStyle = StrokeStyle(lineWidth: 10, lineCap: .round, lineJoin: .round)
                    let hitArea = curvePath.strokedPath(hitStyle)
                    let clickedTemperature = temperature(at: location.x, in: size)
                    guard hitArea.contains(location),
                          !points.contains(where: {
                              squaredDistance(position(for: $0, in: size), location) <= 36
                          }),
                          let updated = FanControlPolicy.addingCurvePoint(to: points,
                                                                        at: clickedTemperature) else { return }
                    points = updated
                }))
            .allowsHitTesting(!disabled)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
    }

    private func position(for point: FanControlCurvePoint, in size: CGSize) -> CGPoint {
        let width = max(1, size.width - 12)
        let height = max(1, size.height - 12 - stopBand)
        let x = Double(point.temperature - FanControlPolicy.minimumCurveTemperature)
            / Double(FanControlPolicy.maximumCurveTemperature
                     - FanControlPolicy.minimumCurveTemperature)
        if stopSelected && point == points.first {
            return CGPoint(x: 6 + CGFloat(x) * width, y: size.height - 6)
        }
        let y = 1 - Double(point.coolingLevel) / Double(FanControlPolicy.maximumCoolingLevel)
        return CGPoint(x: 6 + CGFloat(x) * width, y: 6 + CGFloat(y) * height)
    }

    private func nearestPoint(to location: CGPoint, in size: CGSize) -> Int? {
        points.indices.min { left, right in
            squaredDistance(position(for: points[left], in: size), location)
                < squaredDistance(position(for: points[right], in: size), location)
        }
    }

    private func squaredDistance(_ lhs: CGPoint, _ rhs: CGPoint) -> CGFloat {
        let x = lhs.x - rhs.x
        let y = lhs.y - rhs.y
        return x * x + y * y
    }

    private func temperature(at x: CGFloat, in size: CGSize) -> Int {
        let width = max(1, size.width - 12)
        let fraction = min(1, max(0, (x - 6) / width))
        let temperatureRange = FanControlPolicy.maximumCurveTemperature
            - FanControlPolicy.minimumCurveTemperature
        return FanControlPolicy.minimumCurveTemperature
            + Int((fraction * CGFloat(temperatureRange)).rounded())
    }

    func movePoint(at index: Int, to location: CGPoint, in size: CGSize) {
        guard points.indices.contains(index) else { return }
        let height = max(1, size.height - 12 - stopBand)
        let y = min(1, max(0, (location.y - 6) / height))
        var temperature = temperature(at: location.x, in: size)
        var level = Int(((1 - y) * CGFloat(FanControlPolicy.maximumCoolingLevel)
                         / CGFloat(FanControlPolicy.coolingLevelStep)).rounded())
            * FanControlPolicy.coolingLevelStep

        if index > 0 {
            temperature = max(temperature, points[index - 1].temperature + 1)
            level = max(level, points[index - 1].coolingLevel)
        }
        if index + 1 < points.count {
            temperature = min(temperature, points[index + 1].temperature - 1)
            level = min(level, points[index + 1].coolingLevel)
        }
        temperature = min(FanControlPolicy.maximumCurveTemperature,
                          max(FanControlPolicy.minimumCurveTemperature, temperature))
        level = min(FanControlPolicy.maximumCoolingLevel,
                    max(FanControlPolicy.minimumCoolingLevel, level))
        if index == 0, let stopTemperature {
            // Enter the stop band deliberately. A normal drag to the 0% line
            // still requests the fan's minimum spinning speed.
            if location.y >= size.height - 6 - stopBand / 2,
               temperature <= FanControlPolicy.fanStopActivationRange.upperBound || stopSelected {
                temperature = min(temperature, FanControlPolicy.fanStopActivationRange.upperBound)
                stopTemperature.wrappedValue = temperature
            } else if stopSelected {
                stopTemperature.wrappedValue = nil
            }
        }
        points[index] = FanControlCurvePoint(temperature: temperature, coolingLevel: level)
    }
}
