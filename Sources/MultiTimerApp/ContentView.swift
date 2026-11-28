import SwiftUI
import TimerCore

private let accent = Color(red: 0.12, green: 0.47, blue: 0.41)

struct ContentView: View {
    @ObservedObject var model: AppModel
    @State private var confirmingReset = false
    @State private var confirmingRunAgain = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().opacity(0.55)
            ScrollViewReader { reader in
                ScrollView {
                    VStack(spacing: 12) {
                        if let error = model.storageError {
                            notice(error, symbol: "exclamationmark.triangle", isError: true)
                            HStack {
                                if !model.needsRecovery { Button("Retry save") { model.retrySave() } }
                                Button("Show saved files") { model.openStorageFolder() }
                            }
                            .font(.caption)
                        }
                        if let error = model.audioError { notice(error, symbol: "speaker.slash", isError: true) }
                        if let message = model.recoveryMessage { notice(message, symbol: "archivebox", isError: false) }
                        if model.session.timers.isEmpty { emptyState }
                        ForEach(Array(model.session.timers.enumerated()), id: \.element.id) { index, timer in
                            TimerCard(model: model, timer: timer, index: index)
                                .id(timer.id)
                        }
                        if model.session.phase == .ready {
                            Button { model.addTimer() } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: "plus.circle.fill")
                                    Text(model.session.mode == .stopwatch
                                         ? (model.session.timers.isEmpty ? "Add your first task" : "Add task")
                                         : (model.session.timers.isEmpty ? "Add your first timer" : "Add timer"))
                                    Spacer()
                                    Text("\(model.session.timers.count) / 8").font(.caption.monospacedDigit())
                                }
                                .font(.system(size: 13, weight: .medium))
                                .padding(14)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(accent)
                            .background(accent.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(accent.opacity(0.18), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                            .disabled(!model.isEditable || model.session.timers.count == 8)
                            .opacity(model.session.timers.count == 8 ? 0.45 : 1)
                            .keyboardShortcut("n", modifiers: .command)
                            .accessibilityIdentifier("addTimer")
                            .id("addTimer")
                            if model.session.timers.count == 8 {
                                Text("All eight task slots are in use.").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(20)
                }
                .onChange(of: model.session.activeTimer?.id) { _, id in
                    if let id { withAnimation(.easeOut(duration: 0.2)) { reader.scrollTo(id, anchor: .bottom) } }
                }
                .onChange(of: model.session.timers.count) { previous, count in
                    if count > previous { withAnimation(.easeOut(duration: 0.2)) { reader.scrollTo("addTimer", anchor: .bottom) } }
                }
                .onAppear {
                    if let id = model.session.activeTimer?.id { reader.scrollTo(id, anchor: .bottom) }
                }
            }
            footer
        }
        .background(colorScheme == .dark ? Color(nsColor: .windowBackgroundColor) : Color(red: 0.97, green: 0.97, blue: 0.95))
        .tint(accent)
        .alert("Replace these results?", isPresented: $confirmingRunAgain) {
            Button("Cancel", role: .cancel) {}
            Button("Run again", role: .destructive) { model.runAgain() }
        } message: {
            Text("This clears the recorded times and keeps your task names and order for a new stopwatch session.")
        }
        .alert("Reset all timers?", isPresented: $confirmingReset) {
            Button("Cancel", role: .cancel) {}
            Button("Reset everything", role: .destructive) { model.reset() }
        } message: {
            Text(model.needsRecovery
                 ? "The unreadable saved file will be archived for recovery, then you can start a new session."
                 : "This stops the session and permanently clears every timer and its saved progress.")
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 19) {
            HStack(alignment: .top) {
                HStack(spacing: 9) {
                    Image(systemName: model.session.mode == .stopwatch ? "stopwatch" : "timer").font(.system(size: 24, weight: .medium)).foregroundStyle(accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("MultiTimer").font(.system(size: 21, weight: .semibold, design: .rounded))
                        Text("One task at a time.").font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button { model.isPinned.toggle() } label: {
                    Image(systemName: model.isPinned ? "pin.fill" : "pin")
                        .font(.system(size: 13, weight: .medium))
                        .frame(width: 30, height: 30)
                        .background(model.isPinned ? accent.opacity(0.1) : Color.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .foregroundStyle(model.isPinned ? accent : .secondary)
                .help(model.isPinned ? "Always on top is on" : "Keep this window on top")
                .accessibilityLabel("Always on top")
                .accessibilityValue(model.isPinned ? "On" : "Off")
            }
            if model.session.phase == .ready {
                Picker("Timing mode", selection: Binding(
                    get: { model.session.mode }, set: { model.selectMode($0) }
                )) {
                    ForEach(TimingMode.allCases, id: \.self) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .disabled(!model.isEditable)
                .accessibilityIdentifier("timingMode")
            } else {
                Label(model.session.mode.title, systemImage: model.session.mode == .stopwatch ? "stopwatch" : "timer")
                    .font(.caption).foregroundStyle(.secondary)
            }
            HStack(alignment: .firstTextBaseline) {
                Text(summaryLabel).font(.system(size: 10, weight: .semibold)).tracking(1.1).foregroundStyle(.secondary)
                Spacer()
                Text(summaryTime)
                    .font(.system(size: 23, weight: .medium, design: .rounded)).monospacedDigit()
                    .accessibilityLabel("\(model.session.mode == .stopwatch ? "Total elapsed time" : "Total time remaining"), \(summaryTime)")
            }
            HStack(spacing: 10) {
                Button { model.startOrResume() } label: {
                    Label(model.session.phase == .paused ? "Resume" : "Start", systemImage: "play.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(maxWidth: .infinity).frame(height: 36)
                        .foregroundStyle(.white)
                        .background(model.canStart ? accent : accent.opacity(0.38), in: RoundedRectangle(cornerRadius: 9))
                }
                .buttonStyle(.plain)
                .disabled(!model.canStart)
                .keyboardShortcut(.return, modifiers: .command)
                .accessibilityIdentifier("startTimer")
                Button { model.pause() } label: {
                    Label("Pause", systemImage: "pause.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(maxWidth: .infinity).frame(height: 36)
                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 9))
                }
                .buttonStyle(.plain)
                .disabled(model.session.phase != .running)
                .keyboardShortcut("p", modifiers: .command)
                .accessibilityIdentifier("pauseTimer")
            }
        }
        .padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 19)
    }

    private var summaryTime: String {
        if let stopwatch = model.session.stopwatch {
            return formattedElapsed(stopwatch.totalElapsed(at: model.now))
        }
        return formattedTime(model.session.totalRemaining(at: model.now))
    }

    private var summaryLabel: String {
        if model.session.mode == .stopwatch {
            return model.session.phase == .ended ? "SESSION TOTAL" : "TOTAL ELAPSED"
        }
        return switch model.session.phase {
        case .ready: "SESSION LENGTH"
        case .running: "SESSION REMAINING"
        case .paused: "SESSION PAUSED"
        case .ended: "SESSION ENDED"
        }
    }

    private var emptyState: some View {
        VStack(spacing: 13) {
            ZStack {
                Circle().fill(accent.opacity(0.06)).frame(width: 88, height: 88)
                Image(systemName: "list.bullet.clipboard").font(.system(size: 35, weight: .light)).foregroundStyle(accent)
            }
            .padding(.bottom, 4)
            Text("Make time for each step.").font(.system(size: 17, weight: .semibold, design: .rounded))
            Text(model.session.mode == .stopwatch
                 ? "Add up to eight tasks.\nMeasure each step and your total time."
                 : "Break your interview into up to eight tasks.\nWe’ll keep time, so you can stay present.")
                .font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.center).lineSpacing(4)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 35)
    }

    private var footer: some View {
        VStack(spacing: 0) {
            Divider().opacity(0.55)
            if let stopwatch = model.session.stopwatch,
               stopwatch.undoCompletionIndex != nil || stopwatch.phase == .ended {
                HStack(spacing: 12) {
                    if stopwatch.undoCompletionIndex != nil {
                        Button("Undo last completion") { model.undoCompletion() }
                            .accessibilityIdentifier("undoCompletion")
                    }
                    Spacer(minLength: 0)
                    if stopwatch.phase == .ended {
                        Button("Run again") { confirmingRunAgain = true }
                            .accessibilityIdentifier("runAgain")
                    }
                }
                .font(.system(size: 11, weight: .medium))
                .padding(.horizontal, 20).padding(.top, 12)
            }
            HStack(spacing: 12) {
                Label(footerText, systemImage: model.session.phase == .running ? "waveform.path" : "internaldrive")
                    .font(.system(size: 10)).foregroundStyle(.secondary)
                    .lineLimit(2)
                Spacer(minLength: 4)
                Button("Reset") { confirmingReset = true }
                    .font(.system(size: 12, weight: .medium))
                    .buttonStyle(.plain).foregroundStyle(.red)
                    .disabled(model.session.timers.isEmpty && !model.needsRecovery)
                    .accessibilityLabel("Reset all timers")
            }
            .padding(.horizontal, 20).padding(.vertical, 15)
        }
    }

    private var footerText: String {
        if model.storageError != nil { return "Check saved-session notice" }
        if model.session.phase == .running { return "Keeps running when closed" }
        if model.session.phase == .ended && model.session.unconfirmedCount > 0 {
            return "\(model.session.unconfirmedCount) task(s) awaiting confirmation"
        }
        return "Saved on this Mac · Works offline"
    }

    private func notice(_ text: String, symbol: String, isError: Bool) -> some View {
        Label(text, systemImage: symbol)
            .font(.caption).frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(isError ? Color.orange : accent)
            .padding(12).background(Color.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 9))
    }
}

private struct TimerCard: View {
    @ObservedObject var model: AppModel
    let timer: TimerItem
    let index: Int
    private var isActive: Bool { model.session.activeTimer?.id == timer.id }
    private var isOverrun: Bool { isActive && model.session.hasUnfinishedEarlierTasks }
    private var awaitingConfirmation: Bool { timer.isExpired && !timer.isCompleted }
    private var canComplete: Bool { !timer.isCompleted && (isActive || timer.isExpired) }
    private var statusColor: Color {
        if isOverrun { return .red }
        if awaitingConfirmation { return .orange }
        if isActive || timer.isCompleted { return accent }
        return .secondary
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text(String(format: "%02d", index + 1))
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(statusColor)
                    .frame(width: 24, height: 24)
                    .background(statusColor.opacity(0.09), in: RoundedRectangle(cornerRadius: 6))
                if model.session.phase == .ready {
                    TextField("Task \(index + 1)", text: Binding(
                        get: { timer.title }, set: { model.update(timer.id, title: $0) }
                    ))
                    .textFieldStyle(.plain).font(.system(size: 14, weight: .semibold))
                    .disabled(!model.isEditable)
                    .accessibilityLabel("Task \(index + 1) name")
                } else {
                    Text(timer.title).font(.system(size: 14, weight: .semibold)).lineLimit(2)
                }
                Spacer(minLength: 0)
                if model.isEditable { setupControls }
                else if timer.isCompleted {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(accent)
                        .accessibilityLabel("Task completed")
                }
            }

            if model.session.phase == .ready {
                if model.session.mode == .countdown {
                    DurationEditor(duration: timer.duration, taskNumber: index + 1) { model.update(timer.id, duration: $0) }
                        .disabled(!model.isEditable)
                    if timer.duration == 0 {
                        Text("Enter a duration to start.").font(.caption).foregroundStyle(.orange)
                    }
                }
            } else if let stopwatch = model.session.stopwatch {
                stopwatchDetails(stopwatch)
            } else if timer.isCompleted {
                Text("Completed").font(.system(size: 11, weight: .medium)).foregroundStyle(accent)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(formattedTime(displayedRemaining))
                        .font(.system(size: 34, weight: .medium, design: .rounded)).monospacedDigit()
                        .foregroundStyle(isOverrun ? Color.red : .primary)
                        .contentTransition(.numericText(countsDown: true))
                        .minimumScaleFactor(0.6).lineLimit(1)
                        .accessibilityLabel("\(timer.title), \(formattedTime(displayedRemaining)) remaining")
                    Spacer(minLength: 0)
                    Text(statusText).font(.system(size: 10, weight: .semibold)).foregroundStyle(statusColor)
                        .padding(.horizontal, 8).padding(.vertical, 5)
                        .background(statusColor.opacity(0.08), in: Capsule())
                }
                if isActive {
                    GeometryReader { geometry in
                        ZStack(alignment: .leading) {
                            Capsule().fill(statusColor.opacity(0.1))
                            Capsule().fill(statusColor).frame(width: geometry.size.width * progress)
                        }
                    }
                    .frame(height: 4)
                    .accessibilityHidden(true)
                }
                if isOverrun {
                    Label("Earlier tasks are using this time.", systemImage: "exclamationmark.circle.fill")
                        .font(.system(size: 11)).foregroundStyle(.red)
                }
                if timer.carriedTime > 0 {
                    Text("+\(formattedTime(timer.carriedTime)) carried from the previous task")
                        .font(.system(size: 10)).foregroundStyle(.secondary)
                }
                if canComplete {
                    Button { model.complete(timer.id) } label: {
                        Label(completionLabel, systemImage: "checkmark.circle")
                            .font(.system(size: 11, weight: .medium))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).foregroundStyle(statusColor)
                    .accessibilityLabel("Complete task \(index + 1): \(timer.title)")
                    .help(isActive && index < model.session.timers.count - 1
                          ? "Unused time carries to the next timer." : "Confirm this task is finished.")
                }
            }
        }
        .padding(15)
        .background(isOverrun ? Color.red.opacity(0.055) : Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 13))
        .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(borderColor, lineWidth: isActive ? 1.5 : 1))
        .contentShape(RoundedRectangle(cornerRadius: 13))
        .onTapGesture { if model.session.mode == .countdown && canComplete { model.complete(timer.id) } }
        .accessibilityElement(children: .contain)
    }

    private func stopwatchDetails(_ stopwatch: StopwatchSession) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(formattedElapsed(stopwatch.elapsed(for: index, at: model.now)))
                    .font(.system(size: 34, weight: .medium, design: .rounded)).monospacedDigit()
                    .contentTransition(.numericText())
                    .minimumScaleFactor(0.6).lineLimit(1)
                    .accessibilityLabel("\(timer.title), \(formattedElapsed(stopwatch.elapsed(for: index, at: model.now))) elapsed")
                Spacer(minLength: 0)
                Text(timer.isCompleted ? "COMPLETED" : statusText)
                    .font(.system(size: 10, weight: .semibold)).foregroundStyle(statusColor)
                    .padding(.horizontal, 8).padding(.vertical, 5)
                    .background(statusColor.opacity(0.08), in: Capsule())
            }
            if timer.isCompleted {
                Text("Cumulative: \(formattedElapsed(stopwatch.cumulativeElapsed(through: index, at: model.now)))")
                    .font(.system(size: 11)).monospacedDigit().foregroundStyle(.secondary)
                    .accessibilityLabel("Cumulative finish time, \(formattedElapsed(stopwatch.cumulativeElapsed(through: index, at: model.now)))")
            }
            if isActive {
                Button { model.complete(timer.id) } label: {
                    Label(index == stopwatch.tasks.count - 1 ? "Finish session" : "Finish task & start next",
                          systemImage: "checkmark.circle")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 5).contentShape(Rectangle())
                }
                .buttonStyle(.plain).foregroundStyle(accent)
                .accessibilityIdentifier("completeTask")
                .accessibilityLabel(index == stopwatch.tasks.count - 1
                                     ? "Finish session: \(timer.title)"
                                     : "Finish task \(index + 1): \(timer.title), and select next task")
                .help(index == stopwatch.tasks.count - 1
                      ? "Stops the stopwatch and keeps all recorded results."
                      : (model.session.phase == .paused
                         ? "Records this task’s time and leaves the next task paused."
                         : "Records this task’s time and immediately starts the next task."))
            }
        }
    }

    private var setupControls: some View {
        HStack(spacing: 7) {
            Button { model.move(timer.id, by: -1) } label: { Image(systemName: "chevron.up") }
                .disabled(index == 0).help("Move up").accessibilityLabel("Move task \(index + 1) up")
            Button { model.move(timer.id, by: 1) } label: { Image(systemName: "chevron.down") }
                .disabled(index == model.session.timers.count - 1).help("Move down").accessibilityLabel("Move task \(index + 1) down")
            Button { model.remove(timer.id) } label: { Image(systemName: "xmark") }
                .help("Remove timer").accessibilityLabel("Remove task \(index + 1)")
        }
        .font(.system(size: 10, weight: .semibold)).buttonStyle(.borderless).foregroundStyle(.secondary)
    }

    private var borderColor: Color {
        isActive ? statusColor.opacity(0.65) : Color.primary.opacity(0.08)
    }

    private var displayedRemaining: TimeInterval {
        isActive ? model.session.remaining(at: model.now) : (timer.isExpired ? 0 : timer.allocatedTime)
    }

    private var progress: CGFloat {
        max(0, min(1, 1 - displayedRemaining / max(1, timer.allocatedTime)))
    }

    private var statusText: String {
        if isActive { return model.session.phase == .paused ? "PAUSED" : (isOverrun ? "OVERRUN" : "IN PROGRESS") }
        if awaitingConfirmation { return "TIME’S UP" }
        return index == (model.session.activeIndex ?? -1) + 1 ? "UP NEXT" : "QUEUED"
    }

    private var completionLabel: String {
        if !isActive { return "Mark task done" }
        return index == model.session.timers.count - 1 ? "Finish session" : "Mark done & continue"
    }
}

private struct DurationEditor: View {
    @State private var minutes: String
    @State private var seconds: String
    let taskNumber: Int
    let onChange: (TimeInterval) -> Void

    init(duration: TimeInterval, taskNumber: Int, onChange: @escaping (TimeInterval) -> Void) {
        _minutes = State(initialValue: String(Int(duration) / 60))
        _seconds = State(initialValue: String(format: "%02d", Int(duration) % 60))
        self.taskNumber = taskNumber
        self.onChange = onChange
    }

    var body: some View {
        HStack(alignment: .lastTextBaseline, spacing: 9) {
            field("Minutes", value: $minutes, width: 92)
            Text(":").font(.system(size: 25, weight: .light)).foregroundStyle(.tertiary)
            field("Seconds", value: $seconds, width: 66)
            Spacer()
        }
        .onChange(of: minutes) { _, value in
            let clean = String(value.filter { "0123456789".contains($0) }.prefix(4))
            if clean != value { minutes = clean }
            publish()
        }
        .onChange(of: seconds) { _, value in
            let digits = String(value.filter { "0123456789".contains($0) }.prefix(2))
            let clean = (Int(digits) ?? 0) > 59 ? "59" : digits
            if clean != value { seconds = clean }
            publish()
        }
    }

    private func field(_ label: String, value: Binding<String>, width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label.uppercased()).font(.system(size: 8, weight: .semibold)).tracking(1).foregroundStyle(.secondary)
            TextField("00", text: value)
                .font(.system(size: 28, weight: .medium, design: .rounded)).monospacedDigit()
                .textFieldStyle(.plain)
                .padding(.horizontal, 9).padding(.vertical, 4)
                .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 6))
                .accessibilityLabel("Task \(taskNumber) \(label.lowercased())")
        }.frame(width: width)
    }

    private func publish() { onChange(TimeInterval((Int(minutes) ?? 0) * 60 + (Int(seconds) ?? 0))) }
}
