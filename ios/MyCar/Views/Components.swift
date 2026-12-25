import SwiftUI

/// Whole-number input shown with thousands separators.
///
/// Wraps UITextField because reformatting a SwiftUI TextField from onChange runs a step
/// behind the keyboard and drops or revives digits during fast typing.
struct NumberField: UIViewRepresentable {
    let title: String
    @Binding var value: Int?

    func makeUIView(context: Context) -> UITextField {
        let field = UITextField()
        field.placeholder = title
        field.keyboardType = .numberPad
        field.textAlignment = .right
        field.font = .preferredFont(forTextStyle: .body)
        field.adjustsFontForContentSizeCategory = true
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.setContentHuggingPriority(.required, for: .vertical)
        field.addTarget(context.coordinator, action: #selector(Coordinator.changed), for: .editingChanged)
        return field
    }

    func updateUIView(_ field: UITextField, context: Context) {
        context.coordinator.value = $value
        if Self.parse(field.text ?? "") != value { field.text = value?.grouped }
    }

    func makeCoordinator() -> Coordinator { Coordinator(value: $value) }

    static func parse(_ text: String) -> Int? {
        // wholeNumberValue also accepts full-width digits.
        let digits = text.compactMap(\.wholeNumberValue).filter { $0 < 10 }.prefix(9)
        return digits.isEmpty ? nil : digits.reduce(0) { $0 * 10 + $1 }
    }

    static func dismissKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    @MainActor
    final class Coordinator: NSObject {
        var value: Binding<Int?>

        init(value: Binding<Int?>) { self.value = value }

        @objc func changed(_ field: UITextField) {
            guard field.markedTextRange == nil else { return }
            let text = field.text ?? ""
            let number = NumberField.parse(text)
            let formatted = number?.grouped ?? ""
            if text != formatted {
                // Keep the caret in front of the same trailing digits.
                let caret = field.selectedTextRange.map { field.offset(from: $0.end, to: field.endOfDocument) } ?? 0
                let trailing = text.suffix(caret).filter(\.isNumber).count
                field.text = formatted
                var offset = 0, digits = 0
                for character in formatted.reversed() where digits < trailing {
                    offset += 1
                    if character.isNumber { digits += 1 }
                }
                if let position = field.position(from: field.endOfDocument, offset: -offset) {
                    field.selectedTextRange = field.textRange(from: position, to: position)
                }
            }
            if value.wrappedValue != number { value.wrappedValue = number }
        }
    }
}

struct DayPicker: View {
    let title: String
    @Binding var date: Date

    var body: some View {
        DatePicker(title, selection: $date, displayedComponents: .date)
            .environment(\.calendar, Day.calendar)
            .environment(\.timeZone, Day.calendar.timeZone)
    }
}

struct VehiclePhoto: View {
    let data: Data?

    var body: some View {
        if let data, let image = UIImage(data: data) {
            Color.clear
                .aspectRatio(16 / 9, contentMode: .fit)
                .overlay { Image(uiImage: image).resizable().scaledToFill() }
                .clipped()
                .accessibilityHidden(true)
        }
    }
}

/// Small photo for vehicle rows; falls back to the vehicle kind's emoji.
struct VehicleThumbnail: View {
    let vehicle: Vehicle

    var body: some View {
        RoundedRectangle(cornerRadius: 8)
            .fill(Color(.tertiarySystemFill))
            .frame(width: 64, height: 48)
            .overlay {
                if let data = vehicle.photoData, let image = UIImage(data: data) {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    Text(vehicle.kind.emoji).font(.title2)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .accessibilityHidden(true)
    }
}

struct ReminderRow: View {
    let reminder: Reminder
    var vehicleName: String?
    /// Shown inside an expanded check-only row.
    var markChecked: (() -> Void)?

    var body: some View {
        if reminder.isCheckOnly {
            DisclosureGroup {
                if let markChecked {
                    Button("確認済みにする（今日・現在の走行距離）", systemImage: "checkmark.circle", action: markChecked)
                }
                ForEach(reminder.history) { entry in
                    VStack(alignment: .leading, spacing: 2) {
                        Text([Day.format(entry.date), "\(entry.odometer.grouped) km", entry.cost.map { "¥\($0.grouped)" }]
                            .compactMap { $0 }.joined(separator: " ・ "))
                        if let memo = entry.memo { Text(memo) }
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                }
            } label: {
                label(title: CheckWording.title(reminder.typeName), icon: "magnifyingglass.circle.fill", color: .orange, detail: nil)
            }
        } else {
            switch reminder.level {
            case .overdue:
                label(title: reminder.typeName, icon: "exclamationmark.circle.fill", color: .red, detail: reminder.remainingText)
            case .soon:
                label(title: reminder.typeName, icon: "clock.fill", color: .orange, detail: reminder.remainingText)
            case .ok:
                label(title: reminder.typeName, icon: "checkmark.circle", color: .secondary, detail: reminder.remainingText)
            }
        }
    }

    private func label(title: String, icon: String, color: Color, detail: String?) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(color).font(.title3).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let line = [vehicleName, detail].compactMap({ $0 }).joinedOrNil {
                    Text(line).font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// One maintenance type with when it is next due, for the vehicle's maintenance list.
struct MaintenanceItemRow: View {
    let item: ReminderEngine.Item

    var body: some View {
        if let reminder = item.reminder {
            if reminder.isCheckOnly {
                row(icon: "magnifyingglass.circle.fill", color: .orange, status: "確認の時期です", detail: lastDoneText)
            } else {
                switch reminder.level {
                case .overdue:
                    row(icon: "exclamationmark.circle.fill", color: .red, status: reminder.remainingText, detail: dueText(reminder))
                case .soon:
                    row(icon: "clock.fill", color: .orange, status: reminder.remainingText, detail: dueText(reminder))
                case .ok:
                    row(icon: "checkmark.circle", color: .green, status: reminder.remainingText, detail: dueText(reminder))
                }
            }
        } else if item.lastDone == nil {
            row(icon: "circle.dashed", color: .secondary, status: "記録なし", detail: intervalText)
        } else if let nextCheck = item.nextCheck {
            row(icon: "checkmark.circle", color: .green, status: "次の確認 \(Day.format(nextCheck))", detail: lastDoneText)
        } else {
            row(icon: "minus.circle", color: .secondary, status: item.type.intervalLabel, detail: lastDoneText)
        }
    }

    /// "5,000km / 6ヶ月ごと"; labels that are not an interval are shown as they are.
    private var intervalText: String {
        let type = item.type
        guard !type.isCheckOnly, type.intervalKm != nil || type.intervalMonths != nil else { return type.intervalLabel }
        return type.intervalLabel + "ごと"
    }

    private var lastDoneText: String? {
        item.lastDone.map { "前回 \(Day.format($0.date)) ・ \($0.odometer.grouped) km" }
    }

    private func dueText(_ reminder: Reminder) -> String? {
        let parts = [reminder.dueByKm.map { "\($0.grouped) km" }, reminder.dueByDate.map(Day.format)].compactMap { $0 }
        return parts.isEmpty ? nil : "次回 " + parts.joined(separator: " ・ ")
    }

    private func row(icon: String, color: Color, status: String, detail: String?) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(color).font(.title3).frame(width: 28).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.type.name)
                Text(status).font(.subheadline).foregroundStyle(item.lastDone == nil ? .secondary : .primary)
                if let detail { Text(detail).font(.footnote).foregroundStyle(.secondary) }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private extension [String] {
    var joinedOrNil: String? { isEmpty ? nil : joined(separator: " ・ ") }
}

extension String {
    /// Trimmed text, or nil when blank.
    var nonBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
