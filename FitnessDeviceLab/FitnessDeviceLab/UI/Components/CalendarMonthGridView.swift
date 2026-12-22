import SwiftUI

/// Interactive month calendar grid displaying completed sessions, planned Intervals.icu workouts, and weekly load summaries.
struct CalendarMonthGridView: View {
    @Bindable var viewModel: HistoryViewModel
    let isCompact: Bool
    
    var body: some View {
        let rollup = viewModel.monthRollup
        
        VStack(alignment: .leading, spacing: 12) {
            // Month navigation header
            HStack(spacing: 10) {
                Button {
                    viewModel.previousMonth()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.subheadline.weight(.bold))
                        .frame(width: 32, height: 32)
                        .background(Color.secondary.opacity(0.12))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Previous Month")
                .accessibilityIdentifier("calendar_prev_month_button")
                
                Text(viewModel.monthTitle)
                    .font(.headline.weight(.bold))
                    .frame(minWidth: 140, alignment: .center)
                
                Button {
                    viewModel.nextMonth()
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.subheadline.weight(.bold))
                        .frame(width: 32, height: 32)
                        .background(Color.secondary.opacity(0.12))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Next Month")
                .accessibilityIdentifier("calendar_next_month_button")
                
                Spacer()
                
                Button("Today") {
                    viewModel.jumpToToday()
                }
                .font(.caption.weight(.semibold))
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityIdentifier("calendar_today_button")
            }
            
            // Monthly training rollup strip
            HStack(spacing: 10) {
                rollupPill(
                    icon: "checkmark.circle.fill",
                    text: "\(rollup.completedCount) \(rollup.completedCount == 1 ? "ride" : "rides")",
                    color: .green
                )
                if rollup.durationSeconds > 0 {
                    rollupPill(
                        icon: "clock",
                        text: viewModel.formatCompactHoursMinutes(rollup.durationSeconds),
                        color: .secondary
                    )
                }
                if rollup.completedTSS > 0 {
                    rollupPill(
                        icon: "flame.fill",
                        text: "\(Int(round(rollup.completedTSS))) TSS",
                        color: .orange
                    )
                }
                if rollup.plannedCount > 0 {
                    rollupPill(
                        icon: "calendar",
                        text: "\(rollup.plannedCount) planned",
                        color: .blue
                    )
                }
                Spacer(minLength: 0)
            }
            
            // Weekday headers
            HStack(spacing: 4) {
                ForEach(viewModel.orderedWeekdaySymbols, id: \.self) { symbol in
                    Text(symbol.uppercased())
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity)
                }
                if !isCompact {
                    Text("WEEK")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(.secondary)
                        .frame(width: 68, alignment: .trailing)
                }
            }
            .padding(.top, 2)
            
            // Week rows
            VStack(spacing: 6) {
                ForEach(viewModel.calendarWeeks) { week in
                    HStack(spacing: 4) {
                        ForEach(week.days) { day in
                            dayCell(day)
                        }
                        if !isCompact {
                            weekSummaryCell(week)
                        }
                    }
                }
            }
            
            Divider()
            
            // Legend & Intervals.icu sync footer
            HStack(spacing: 12) {
                HStack(spacing: 4) {
                    Circle().fill(Color.green).frame(width: 7, height: 7)
                    Text("Completed")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
                HStack(spacing: 4) {
                    Circle().fill(Color.blue).frame(width: 7, height: 7)
                    Text("Planned")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
                
                Spacer()
                
                if viewModel.isIntervalsConfigured {
                    if let lastSynced = viewModel.lastSyncedAt {
                        Text("Synced \(lastSynced.formatted(date: .omitted, time: .shortened))")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                    Button {
                        Task { await viewModel.syncDisplayedMonth() }
                    } label: {
                        if viewModel.isSyncingIntervals {
                            ProgressView().controlSize(.mini)
                        } else {
                            Label("Sync", systemImage: "arrow.clockwise")
                                .font(.caption2.weight(.semibold))
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .disabled(viewModel.isSyncingIntervals)
                    .accessibilityIdentifier("calendar_sync_intervals_button")
                } else {
                    Button {
                        viewModel.openSettings()
                    } label: {
                        Label("Connect Intervals.icu", systemImage: "link")
                            .font(.caption2.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .tint(.blue)
                    .accessibilityIdentifier("calendar_connect_intervals_button")
                }
            }
        }
        .padding()
        .background(Color.secondarySystemGroupedBackground)
        .cornerRadius(16)
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(Color.secondary.opacity(0.14), lineWidth: 1)
        )
    }
    
    // MARK: - Subviews
    
    private func dayCell(_ day: CalendarDayCellModel) -> some View {
        Button {
            viewModel.selectDay(day.dayKey)
        } label: {
            VStack(spacing: 4) {
                Text("\(day.dayNumber)")
                    .font(.system(size: 13, weight: day.isToday || day.isSelected ? .bold : .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(dayNumberColor(day))
                    .frame(width: 24, height: 24)
                    .background(
                        Circle()
                            .fill(day.isToday ? Color.blue : Color.clear)
                    )
                
                // Activity / planned workout markers
                HStack(spacing: 3) {
                    if day.completedCount > 0 {
                        Circle()
                            .fill(Color.green)
                            .frame(width: 6, height: 6)
                    }
                    if day.plannedCount > 0 {
                        Circle()
                            .fill(Color.blue)
                            .frame(width: 6, height: 6)
                    }
                }
                .frame(height: 7)
                
                if !isCompact {
                    let tss = day.completedTSS > 0 ? day.completedTSS : day.plannedTSS
                    if tss >= 1 {
                        Text("\(Int(round(tss)))")
                            .font(.system(size: 9, weight: .semibold, design: .monospaced))
                            .foregroundColor(day.completedTSS > 0 ? .green : .blue)
                            .lineLimit(1)
                    } else {
                        Text(" ")
                            .font(.system(size: 9))
                    }
                }
            }
            .frame(maxWidth: .infinity, minHeight: isCompact ? 46 : 58)
            .padding(.vertical, 3)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(day.isSelected ? Color.blue.opacity(0.14) : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(day.isSelected ? Color.blue.opacity(0.6) : Color.clear, lineWidth: 1.2)
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .opacity(day.isInDisplayedMonth ? 1.0 : 0.4)
        .accessibilityLabel(dayAccessibilityLabel(day))
        .accessibilityIdentifier("calendar_day_\(day.dayKey)")
    }
    
    private func weekSummaryCell(_ week: CalendarWeekSummary) -> some View {
        VStack(alignment: .trailing, spacing: 2) {
            if week.completedDurationSeconds > 0 {
                Text(viewModel.formatCompactHoursMinutes(week.completedDurationSeconds))
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundColor(.primary)
            }
            if week.completedTSS > 0 {
                Text("\(Int(round(week.completedTSS))) TSS")
                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                    .foregroundColor(.green)
            } else if week.plannedTSS > 0 {
                Text("\(Int(round(week.plannedTSS))) pln")
                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                    .foregroundColor(.blue)
            } else {
                Text("—")
                    .font(.caption2)
                    .foregroundColor(.secondary.opacity(0.5))
            }
        }
        .frame(width: 68, alignment: .trailing)
    }
    
    private func rollupPill(icon: String, text: String, color: Color) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.caption2)
                .foregroundColor(color)
            Text(text)
                .font(.caption2.weight(.semibold))
                .foregroundColor(.primary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(8)
    }
    
    private func dayNumberColor(_ day: CalendarDayCellModel) -> Color {
        if day.isToday { return .white }
        return day.isInDisplayedMonth ? .primary : .secondary
    }
    
    private func dayAccessibilityLabel(_ day: CalendarDayCellModel) -> String {
        var parts = ["Day \(day.dayNumber)"]
        if day.isToday { parts.append("Today") }
        if day.completedCount > 0 { parts.append("\(day.completedCount) completed") }
        if day.plannedCount > 0 { parts.append("\(day.plannedCount) planned") }
        return parts.joined(separator: ", ")
    }
}
