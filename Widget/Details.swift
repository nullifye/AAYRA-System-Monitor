import SwiftUI

extension DesktopTile {
    func row(_ name: String, _ value: String) -> some View {
        HStack {
            Text(name).foregroundStyle(.secondary)
            Spacer(minLength: 4)
            Text(value).bold().monospacedDigit().foregroundStyle(color)
        }.lineLimit(1).minimumScaleFactor(0.7)
    }

    func bytes<T: BinaryInteger>(_ n: T) -> String {
        n == 0 ? "0 B" : ByteCountFormatter.string(fromByteCount: Int64(clamping: n), countStyle: .decimal)
    }

    @ViewBuilder var details: some View {
        let large = placement.format == .large
        let expanded = large || !placement.editing
        switch kind {
        case .overview, .combined: EmptyView()
        case .ai:
            ScrollView {
                VStack(spacing: 6) { agentContent }
            }
        case .cpu:
            meter("Usage", monitor.cpu)
            if let stats = monitor.processorStats {
                if expanded {
                    HStack(alignment: .bottom, spacing: 3) {
                        ForEach(stats.perCore.indices, id: \.self) { i in
                            Capsule().fill(color).frame(height: max(2, stats.perCore[i] * (large ? 85 : 26)))
                        }
                    }.frame(height: large ? 85 : 26, alignment: .bottom)
                }
                row("Logical cores", String(stats.perCore.count))
                if large {
                    meter("User", stats.user)
                    meter("System", stats.system, secondary: true)
                }
            }
        case .gpu:
            if let gpu = monitor.graphics {
                meter("Device", gpu.device)
                row("Memory", bytes(gpu.memoryInUse))
                if expanded { meter("Renderer", gpu.renderer, secondary: true) }
                if large {
                    meter("Tiler", gpu.tiler)
                    row("Allocated", bytes(gpu.memoryAllocated))
                    row("Restarts", String(gpu.recoveries))
                }
            } else { Text("GPU data unavailable").font(.caption) }
        case .memory:
            if let ram = monitor.ram {
                meter("Usage", ram.usedFraction)
                row("Used", bytes(ram.used))
                if expanded { row("Swap", bytes(ram.swapUsed)) }
                if large {
                    row("Installed", bytes(ram.total))
                    row("Apps", bytes(ram.app))
                    row("Wired", bytes(ram.wired))
                    row("Compressed", bytes(ram.compressed))
                    row("Cached", bytes(ram.cached))
                }
            } else { Text("Memory unavailable") }
        case .network:
            row("↓ Download", rate(monitor.net.downloadBytesPerSec))
            row("↑ Upload", rate(monitor.net.uploadBytesPerSec))
            if expanded { row("Connection", monitor.net.interfaceKind) }
            if large {
                row("VPN", monitor.net.isVPNConnected ? "Connected" : "Off")
                Divider()
                row("Downloaded since boot", bytes(monitor.net.totalDownloaded))
                row("Uploaded since boot", bytes(monitor.net.totalUploaded))
            }
        case .storage:
            if let disk = monitor.disk {
                meter("Used", disk.usedFraction)
                row("Available", bytes(disk.available))
                if expanded { row("Capacity", bytes(disk.total)) }
                if large {
                    row("Volume", disk.volumeName)
                    row("Purgeable", bytes(disk.purgeable))
                    Divider()
                    row("Read", rate(monitor.io.readBytesPerSec))
                    row("Write", rate(monitor.io.writeBytesPerSec))
                }
            } else { Text("Storage unavailable") }
        case .battery:
            if let power = monitor.power {
                meter("Charge", power.charge)
                row("Source", power.isPluggedIn ? "AC" : "Battery")
                if expanded { meter("Health", power.health, secondary: true) }
                if large {
                    if let cycles = power.cycleCount { row("Cycles", String(cycles)) }
                    if let temp = power.temperatureC { row("Temperature", Format.temperature(celsius: temp, unit: monitor.preferences.unit)) }
                    if let watts = power.powerWatts { row("Power", String(format: "%.1f W", watts)) }
                }
            } else { Text("No battery detected").font(.caption) }
        }
    }
}

extension DesktopTile {
    @ViewBuilder var agentContent: some View {
        if monitor.selected.isEmpty {
            Button("Choose AI Agents…") { widgets.configure(agents: true) }
        } else {
            let usage = monitor.tokens?.filter { monitor.selected.contains($0.key) }
            let total = usage?.values.reduce(Int64(0)) { $0 + $1.total }
            row(kind == .combined ? "AI tokens today" : "Tokens today",
                total?.formatted(.number.notation(.compactName)) ?? "…")
                .help(total?.formatted() ?? "Reading local usage")
            if monitor.selected.contains(.codex) {
                if let limits = monitor.quota?.allowances, !limits.isEmpty {
                    let compact = placement.format != .small && limits.count > 1
                    let layout = compact ? AnyLayout(HStackLayout(spacing: 14)) : AnyLayout(VStackLayout(spacing: 6))
                    layout {
                        ForEach(limits.prefix(2)) { limit in
                            let reset = AllowanceFormat.reset(limit, clock: monitor.preferences.resetClock, now: Date())
                            VStack(spacing: 3) {
                                let used = monitor.preferences.showUsed
                                meter("Codex " + limit.name + (used ? " used" : " left"),
                                      limit.remainingPercent.map { Double(AllowanceFormat.percent(left: $0, showUsed: used)) / 100 })
                                    .lineLimit(1).minimumScaleFactor(0.7)
                                if placement.format == .large && kind == .ai {
                                    Text(reset).font(.caption).foregroundStyle(.secondary)
                                }
                            }.help(reset)
                        }
                    }
                } else {
                    row("Codex", monitor.quota == nil ? "…" : "No recent limits")
                }
            }
            if let usage {
                if usage.isEmpty { Text("No local usage found today").font(.caption) }
                ForEach(monitor.preferences.order) { tool in
                    if let entry = usage[tool] {
                        row(tool.name, entry.total.formatted(.number.notation(.compactName)))
                            .help(entry.byModel.keys.sorted().joined(separator: ", "))
                    }
                }
            }
        }
    }

    var combinedContent: some View {
        let hardware: [TileKind] = [.cpu, .gpu, .memory, .storage, .battery]
        let meters = hardware.filter(collection.grouped.contains)
        let columns = Array(repeating: GridItem(.flexible(), spacing: 16),
                            count: placement.format == .small || meters.count < 2 ? 1 : 2)
        return ScrollView {
            VStack(spacing: 7) {
                ForEach(TileKind.individual.filter { collection.grouped.contains($0) && !hardware.contains($0) }, id: \.self) { item in
                    switch item {
                    case .combined: EmptyView()
                    case .overview:
                        let sections = monitor.preferences.sections
                        if sections.contains(.storage) { speeds("Disk R/W", monitor.io.readBytesPerSec, monitor.io.writeBytesPerSec) }
                        if sections.contains(.cpu) && !collection.grouped.contains(.cpu) { meter("CPU", monitor.cpu) }
                        if sections.contains(.memory) && !collection.grouped.contains(.memory) { meter("Memory", monitor.memory, secondary: true) }
                        if sections.contains(.network) && !collection.grouped.contains(.network) {
                            speeds("Net ↓/↑", monitor.net.downloadBytesPerSec, monitor.net.uploadBytesPerSec)
                        }
                    case .ai: agentContent
                    case .network:
                        speeds("Net ↓/↑", monitor.net.downloadBytesPerSec, monitor.net.uploadBytesPerSec)
                    default: EmptyView()
                    }
                }
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(meters, id: \.self) { item in
                        switch item {
                        case .cpu: meter("CPU", monitor.cpu)
                        case .gpu: meter("GPU", monitor.gpu, secondary: true)
                        case .memory: meter("Memory", monitor.memory)
                        case .storage: meter("Storage", monitor.storage, secondary: true)
                        case .battery: meter("Battery", monitor.battery)
                        default: EmptyView()
                        }
                    }
                }
            }.frame(maxWidth: .infinity).padding(.horizontal, 3)
        }
    }
}
