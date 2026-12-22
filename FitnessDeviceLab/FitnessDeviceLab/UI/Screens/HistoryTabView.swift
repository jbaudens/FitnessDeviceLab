import SwiftUI

struct HistoryTabView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Bindable var viewModel: HistoryViewModel
    @State private var garminImportPayload: GarminImportPayload?
    
    var body: some View {
        VStack(spacing: 0) {
            // Segmented mode toggle (Calendar | List)
            HStack(spacing: 12) {
                Picker("History View", selection: $viewModel.displayMode) {
                    ForEach(HistoryViewModel.DisplayMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 260)
                .labelsHidden()
                .accessibilityIdentifier("history_display_mode_picker")
                
                Spacer()
                
                if viewModel.isIntervalsConfigured {
                    Button {
                        Task { await viewModel.syncDisplayedMonth() }
                    } label: {
                        if viewModel.isSyncingIntervals {
                            HStack(spacing: 6) {
                                ProgressView().controlSize(.small)
                                Text("Syncing...")
                                    .font(.caption.weight(.semibold))
                            }
                        } else {
                            Label("Sync Intervals", systemImage: "arrow.clockwise")
                                .font(.caption.weight(.semibold))
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(viewModel.isSyncingIntervals)
                    .accessibilityIdentifier("history_sync_intervals_button")
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 10)
            .background(Color.systemBackground)
            
            Divider()
            
            if let feedback = viewModel.actionFeedbackMessage {
                statusBanner(
                    icon: "checkmark.circle.fill",
                    message: feedback,
                    color: .green
                ) {
                    viewModel.actionFeedbackMessage = nil
                }
            }
            
            if let syncError = viewModel.intervalsSyncError {
                statusBanner(
                    icon: "exclamationmark.triangle.fill",
                    message: syncError,
                    color: .red
                ) {
                    viewModel.intervalsSyncError = nil
                }
            }
            
            Group {
                switch viewModel.displayMode {
                case .calendar:
                    calendarContent
                case .list:
                    listContent
                }
            }
        }
        .background(Color.systemGroupedBackground)
        .navigationTitle("History")
        .task(id: "\(viewModel.displayedMonth.timeIntervalSinceReferenceDate)-\(viewModel.isIntervalsConfigured)") {
            guard viewModel.isIntervalsConfigured else { return }
            await viewModel.syncDisplayedMonth()
        }
        .sheet(isPresented: Binding(
            get: { viewModel.selectedComparisonArchive != nil },
            set: { if !$0 { viewModel.selectedComparisonArchive = nil } }
        )) {
            if let archive = viewModel.selectedComparisonArchive {
                let (recA, recB) = viewModel.makeComparisonRecorders(from: archive)
                DualPowerComparisonView(recorderA: recA, recorderB: recB)
            }
        }
        .sheet(item: $garminImportPayload) { payload in
            GarminConnectImportView(workoutName: payload.workoutName, files: payload.files)
        }
        .confirmationDialog(
            "Delete Session?",
            isPresented: Binding(
                get: { viewModel.sessionToDelete != nil },
                set: { if !$0 { viewModel.sessionToDelete = nil } }
            ),
            titleVisibility: .visible,
            presenting: viewModel.sessionToDelete
        ) { session in
            Button("Delete Session & Files", role: .destructive) {
                viewModel.delete(session)
            }
            Button("Cancel", role: .cancel) {
                viewModel.sessionToDelete = nil
            }
        } message: { session in
            Text("This will permanently remove \"\(session.workoutName)\" and its exported .FIT/.TCX files.")
        }
    }
    
    // MARK: - Calendar Layout
    
    private var calendarContent: some View {
        GeometryReader { geo in
            let isWide = geo.size.width > 780 && horizontalSizeClass != .compact
            if isWide {
                HStack(alignment: .top, spacing: 16) {
                    ScrollView {
                        CalendarMonthGridView(viewModel: viewModel, isCompact: false)
                            .padding()
                    }
                    .frame(maxWidth: 560)
                    
                    Divider()
                    
                    ScrollView {
                        selectedDayAgenda
                            .padding()
                    }
                    .frame(maxWidth: .infinity)
                }
            } else {
                ScrollView {
                    VStack(spacing: 16) {
                        CalendarMonthGridView(viewModel: viewModel, isCompact: true)
                        selectedDayAgenda
                    }
                    .padding()
                }
            }
        }
    }
    
    private var selectedDayAgenda: some View {
        let planned = viewModel.selectedDayPlannedWorkouts
        let completed = viewModel.selectedDaySessions
        
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(viewModel.selectedDateTitle)
                        .font(.title3.weight(.bold))
                    Text(daySubtitle(plannedCount: planned.count, completedCount: completed.count))
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
            }
            
            if !planned.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("PLANNED WORKOUTS (INTERVALS.ICU)")
                        .font(.caption2.weight(.black))
                        .foregroundColor(.blue)
                    
                    ForEach(planned) { item in
                        PlannedWorkoutCard(planned: item, viewModel: viewModel)
                    }
                }
            }
            
            if !completed.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("COMPLETED RIDES")
                        .font(.caption2.weight(.black))
                        .foregroundColor(.green)
                    
                    ForEach(completed) { session in
                        HistorySessionRow(
                            session: session,
                            viewModel: viewModel,
                            onUploadToGarmin: { files in
                                garminImportPayload = GarminImportPayload(
                                    workoutName: session.workoutName,
                                    files: files
                                )
                            }
                        )
                    }
                }
            }
            
            if planned.isEmpty && completed.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "calendar.badge.checkmark")
                        .font(.system(size: 30))
                        .foregroundColor(.secondary)
                    Text("No Workouts on This Day")
                        .font(.subheadline.weight(.semibold))
                    Text(viewModel.isIntervalsConfigured
                         ? "Tap another day or sync your Intervals.icu calendar to load planned rides."
                         : "Connect your Intervals.icu API key in Settings to display planned workouts alongside your ride history.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                    if !viewModel.isIntervalsConfigured {
                        Button {
                            viewModel.openSettings()
                        } label: {
                            Label("Open Settings", systemImage: "gear")
                                .font(.caption.weight(.semibold))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(24)
                .background(Color.secondarySystemGroupedBackground)
                .cornerRadius(14)
                .overlay(
                    RoundedRectangle(cornerRadius: 14)
                        .stroke(Color.secondary.opacity(0.14), lineWidth: 1)
                )
            }
        }
    }
    
    // MARK: - List Layout
    
    private var listContent: some View {
        Group {
            if viewModel.sessions.isEmpty && viewModel.upcomingPlannedWorkouts.isEmpty {
                ContentUnavailableView(
                    "No Saved Sessions",
                    systemImage: "clock.arrow.circlepath",
                    description: Text("Completed rides and planned Intervals.icu workouts will appear here.")
                )
            } else {
                List {
                    if !viewModel.upcomingPlannedWorkouts.isEmpty {
                        Section("Upcoming Planned (Intervals.icu)") {
                            ForEach(viewModel.upcomingPlannedWorkouts) { planned in
                                PlannedWorkoutCard(planned: planned, viewModel: viewModel, showDateBadge: true)
                                    .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                                    .listRowBackground(Color.clear)
                                    .listRowSeparator(.hidden)
                            }
                        }
                    }
                    
                    if !viewModel.sessions.isEmpty {
                        Section("Completed Rides") {
                            ForEach(viewModel.sessions) { session in
                                HistorySessionRow(
                                    session: session,
                                    viewModel: viewModel,
                                    onUploadToGarmin: { files in
                                        garminImportPayload = GarminImportPayload(
                                            workoutName: session.workoutName,
                                            files: files
                                        )
                                    }
                                )
                                .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                            }
                        }
                    }
                }
                .adaptiveListStyle()
                .background(Color.systemGroupedBackground)
            }
        }
    }
    
    // MARK: - Helpers
    
    private func statusBanner(icon: String, message: String, color: Color, onDismiss: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .foregroundColor(color)
            Text(message)
                .font(.caption.weight(.medium))
                .foregroundColor(.primary)
                .lineLimit(2)
            Spacer()
            Button(action: onDismiss) {
                Image(systemName: "xmark.circle.fill")
                    .foregroundColor(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss message")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(color.opacity(0.12))
    }
    
    private func daySubtitle(plannedCount: Int, completedCount: Int) -> String {
        switch (plannedCount, completedCount) {
        case (0, 0): return "Rest day"
        case (let p, 0): return "\(p) planned \(p == 1 ? "workout" : "workouts")"
        case (0, let c): return "\(c) completed \(c == 1 ? "ride" : "rides")"
        case (let p, let c): return "\(p) planned • \(c) completed"
        }
    }
}

// MARK: - Planned Workout Card

private struct PlannedWorkoutCard: View {
    let planned: IntervalsPlannedWorkout
    @Bindable var viewModel: HistoryViewModel
    var showDateBadge: Bool = false
    
    var body: some View {
        let parsed = planned.parsedStructuredWorkout(userFTP: viewModel.settings.userFTP)
        let isBusy = viewModel.loadingPlannedIDs.contains(planned.id)
        let isSaved = viewModel.savedPlannedIDs.contains(planned.id)
        let durationSeconds = planned.movingTimeSeconds ?? parsed?.totalDuration
        let estTSS = planned.plannedTSS ?? parsed?.tss
        
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(planned.name)
                        .font(.headline)
                    HStack(spacing: 6) {
                        if showDateBadge {
                            Text(planned.startDateLocal.formatted(date: .abbreviated, time: .omitted))
                                .font(.caption2.weight(.semibold))
                                .foregroundColor(.blue)
                        }
                        if let durationSeconds, durationSeconds > 0 {
                            Text(viewModel.formatCompactHoursMinutes(durationSeconds))
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        if let estTSS, estTSS > 0 {
                            Text("• Est. \(Int(round(estTSS))) TSS")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }
                Spacer()
                Text("INTERVALS")
                    .font(.caption2.weight(.black))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(Color.blue.opacity(0.15))
                    .foregroundColor(.blue)
                    .cornerRadius(5)
            }
            
            if let parsed {
                WorkoutGraphView(
                    workout: parsed,
                    userFTP: viewModel.settings.userFTP,
                    userLTHR: Double(viewModel.settings.userLTHR),
                    showAxis: false
                )
                .frame(height: 64)
            }
            
            if !planned.description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(planned.description.trimmingCharacters(in: .whitespacesAndNewlines))
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(3)
            }
            
            HStack(spacing: 8) {
                Button {
                    Task { await viewModel.loadPlannedWorkoutIntoPlayer(planned) }
                } label: {
                    if isBusy {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("Load in Player", systemImage: "play.fill")
                            .font(.caption.weight(.bold))
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(.blue)
                .controlSize(.small)
                .disabled(isBusy)
                .accessibilityIdentifier("planned_load_button_\(planned.id)")
                
                Button {
                    Task { await viewModel.savePlannedWorkoutToLibrary(planned) }
                } label: {
                    Label(isSaved ? "Saved" : "Save to Library", systemImage: isSaved ? "checkmark.circle.fill" : "books.vertical")
                        .font(.caption.weight(.bold))
                }
                .buttonStyle(.bordered)
                .tint(isSaved ? .green : .primary)
                .controlSize(.small)
                .disabled(isBusy || isSaved)
                .accessibilityIdentifier("planned_save_button_\(planned.id)")
                
                Spacer(minLength: 0)
            }
        }
        .padding()
        .background(Color.blue.opacity(0.05))
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.blue.opacity(0.22), lineWidth: 1)
        )
    }
}

// MARK: - Completed Session Row

private struct HistorySessionRow: View {
    let session: RecordedSessionSummary
    @Bindable var viewModel: HistoryViewModel
    let onUploadToGarmin: ([URL]) -> Void
    
    var body: some View {
        let files = viewModel.fileURLs(for: session)
        let catalog = SessionExportFile.catalog(from: files)
        let isUploading = viewModel.uploadingSessionIDs.contains(session.id)
        let isUploaded = viewModel.uploadedSessionIDs.contains(session.id)
        let uploadError = viewModel.uploadErrors[session.id]
        
        let showAltitudeNP: Bool = {
            guard let actual = session.normalizedPower, let sl = session.seaLevelNP else { return false }
            return abs(sl - actual) >= 1.0
        }()
        
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(session.workoutName)
                        .font(.headline)
                    Text(session.startTime.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
                if session.hasDualComparison {
                    Text("DUAL LAB")
                        .font(.caption2.weight(.black))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(Color.purple.opacity(0.15))
                        .foregroundColor(.purple)
                        .cornerRadius(5)
                }
            }
            
            HStack(spacing: 14) {
                compactStat(label: "TIME", value: viewModel.formatDuration(session.durationSeconds), color: .primary)
                compactStat(label: "AVG PWR", value: session.avgPower.map { "\(Int(round($0)))W" } ?? "--", color: .powerAccent)
                compactStat(label: "NP", value: session.normalizedPower.map { "\(Int(round($0)))W" } ?? "--", color: .orange)
                if showAltitudeNP, let slNP = session.seaLevelNP {
                    compactStat(label: "SL NP", value: "\(Int(round(slNP)))W", color: .teal)
                }
                compactStat(label: "AVG HR", value: session.avgHR.map { "\(Int(round($0)))" } ?? "--", color: .red)
                Spacer(minLength: 0)
            }
            
            HStack(spacing: 12) {
                if let tss = session.tss {
                    Text("TSS \(Int(round(tss)))")
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(.secondary)
                }
                if let kJ = session.workKJ {
                    Text("\(Int(round(kJ))) kJ")
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(.secondary)
                }
                if session.distanceMeters != nil {
                    Text(viewModel.formatDistance(session.distanceMeters))
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(.secondary)
                }
                Spacer()
            }
            
            if let uploadError {
                Text(uploadError)
                    .font(.caption2)
                    .foregroundColor(.red)
                    .lineLimit(2)
            }
            
            Divider()
            
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    if session.hasDualComparison {
                        Button {
                            viewModel.openComparison(for: session)
                        } label: {
                            Label("Compare", systemImage: "chart.bar.xaxis")
                                .font(.caption.weight(.bold))
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.blue)
                        .controlSize(.small)
                    }
                    
                    if viewModel.isIntervalsConfigured, SessionExportFile.preferredGarminFile(from: catalog) != nil {
                        Button {
                            Task { await viewModel.uploadSessionToIntervals(session) }
                        } label: {
                            if isUploading {
                                ProgressView().controlSize(.mini)
                            } else {
                                Label(isUploaded ? "Intervals ✓" : "Intervals", systemImage: isUploaded ? "checkmark.icloud.fill" : "icloud.and.arrow.up")
                                    .font(.caption.weight(.bold))
                                    .lineLimit(1)
                            }
                        }
                        .buttonStyle(.bordered)
                        .tint(isUploaded ? .green : .purple)
                        .controlSize(.small)
                        .disabled(isUploading || isUploaded)
                        .accessibilityLabel("Upload \(session.workoutName) to Intervals.icu")
                    }
                    
                    if SessionExportFile.preferredGarminFile(from: catalog) != nil {
                        Button {
                            onUploadToGarmin(files)
                        } label: {
                            Label("Garmin", systemImage: "icloud.and.arrow.up")
                                .font(.caption.weight(.bold))
                                .lineLimit(1)
                        }
                        .buttonStyle(.bordered)
                        .tint(.blue)
                        .controlSize(.small)
                        .accessibilityLabel("Upload \(session.workoutName) to Garmin Connect")
                    }
                    
                    if !catalog.isEmpty {
                        SessionExportMenu(files: files, title: "Export", isCompact: true)
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    }
                    
                    Button(role: .destructive) {
                        viewModel.sessionToDelete = session
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityLabel("Delete \(session.workoutName)")
                }
            }
        }
        .padding()
        .background(Color.secondarySystemGroupedBackground)
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.secondary.opacity(0.14), lineWidth: 1)
        )
    }
    
    private func compactStat(label: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(.caption2.weight(.black))
                .foregroundColor(.secondary)
            Text(value)
                .font(.system(.subheadline, design: .rounded).weight(.bold))
                .monospacedDigit()
                .foregroundColor(color)
        }
    }
}
