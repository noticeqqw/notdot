import Carbon.HIToolbox
import FinderSync
import ServiceManagement
import SwiftUI

struct ToolsMenu: View {
    @ObservedObject var settings: NoticeSettings

    var body: some View {
        VStack(spacing: 0) {
            MouseSection(settings: settings)

            ShortcutSection(symbol: "camera.viewfinder", title: "Снимок экрана",
                            enabled: Binding(get: { settings.screenshotEnabled }, set: settings.setScreenshot),
                            toggleTitle: "Включить снимки", hint: "Копирует выделенную область в буфер обмена",
                            shortcuts: settings.shortcuts, command: .screenshot,
                            actionTitle: "Выбрать область…", action: settings.takeScreenshot)

            ShortcutSection(symbol: "doc.on.clipboard", title: "Буфер обмена",
                            enabled: Binding(get: { settings.historyEnabled }, set: settings.setHistory),
                            toggleTitle: "Сохранять историю", hint: "При отключении история очищается, включая закреплённые записи",
                            shortcuts: settings.shortcuts, command: .clipboard,
                            actionTitle: "Открыть историю", action: settings.openHistory)

            ManagerSection(shortcuts: settings.shortcuts, settings: settings)

            FinderRow(finder: settings.finder)

            MenuRow("keyboard") {
                VStack(alignment: .leading, spacing: 2) {
                    Toggle(isOn: Binding(get: { settings.cleaningEnabled }, set: settings.setCleaning)) {
                        Text("Чистка клавиатуры")
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if settings.keyboardNeedsAccess {
                        Button("Разрешить доступ…", action: settings.requestAccess)
                            .buttonStyle(.link)
                            .font(.caption)
                    }
                }
            }
            .help("Блокирует клавиатуру для чистки. Чтобы вернуть ввод, выключите переключатель мышью или трекпадом.")

            MenuRow("power") {
                if settings.loginStatus == .requiresApproval {
                    Text("Запускать при входе")
                    Spacer()
                    Button("Разрешить…", action: SMAppService.openSystemSettingsLoginItems)
                        .buttonStyle(.link)
                } else {
                    Toggle(isOn: Binding(get: { settings.loginStatus == .enabled }, set: settings.setLogin)) {
                        Text("Запускать при входе").frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }

            Divider().padding(.horizontal, 8).padding(.vertical, 4)

            Button { NSApp.terminate(nil) } label: {
                MenuRow("rectangle.portrait.and.arrow.right") {
                    Text("Завершить")
                    Spacer()
                    Text("⌘Q").font(.callout).foregroundStyle(.secondary)
                }
            }
            .buttonStyle(.plain)
            .keyboardShortcut("q")
        }
        .toggleStyle(.switch)
        .controlSize(.small)
        .font(.system(size: 13))
        .frame(width: 290)
        .padding(6)
    }
}

// Use the property wrapper even when Command Line Tools lack the SwiftUI State macro.
private typealias MenuState<Value> = State<Value>

private struct ToolSection<Content: View>: View {
    let symbol: String
    let title: String
    let warning: String?
    let hint: String
    @ViewBuilder let content: () -> Content
    @MenuState private var expanded = false

    var body: some View {
        VStack(spacing: 0) {
            Button { expanded.toggle() } label: {
                MenuRow(symbol) {
                    Text(title).fontWeight(expanded ? .medium : .regular)
                    Spacer()
                    if let warning, !expanded {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                            .accessibilityLabel(warning)
                    }
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                        .accessibilityHidden(true)
                }
                .background(RoundedRectangle(cornerRadius: 7).fill(.primary.opacity(expanded ? 0.06 : 0)))
            }
            .buttonStyle(.plain)
            .accessibilityValue(expanded ? "Развёрнуто" : "Свёрнуто")
            .help(hint)
            if expanded {
                VStack(alignment: .leading, spacing: 7) {
                    content()
                }
                .padding(.leading, 37)
                .padding(.trailing, 10)
                .padding(.vertical, 7)
                Divider().padding(.horizontal, 8).padding(.bottom, 4)
            }
        }
        .onDisappear { expanded = false }
    }
}

private struct FinderRow: View {
    @ObservedObject var finder: FinderSettings

    var body: some View {
        MenuRow("folder") {
            VStack(alignment: .leading, spacing: 2) {
                Toggle(isOn: Binding(get: { finder.enabled }, set: finder.setEnabled)) {
                    Text("Меню Finder").frame(maxWidth: .infinity, alignment: .leading)
                }
                .disabled(finder.changing)
                if finder.needsSettings {
                    Button("Настроить в macOS…", action: FIFinderSyncController.showExtensionManagementInterface)
                        .buttonStyle(.link).font(.caption)
                }
            }
        }
        .help("Скопировать путь, открыть Терминал или создать файл в контекстном меню Finder")
    }
}

private struct ShortcutSection: View {
    let symbol: String
    let title: String
    @Binding var enabled: Bool
    let toggleTitle: String
    let hint: String
    @ObservedObject var shortcuts: ShortcutStore
    let command: ShortcutCommand
    let actionTitle: String
    let action: () -> Void

    var body: some View {
        let unavailable = shortcuts.unavailable.contains(command)
        ToolSection(symbol: symbol, title: title, warning: unavailable ? "Сочетание недоступно" : nil,
                    hint: enabled ? shortcuts.combo(for: command).label + " · " + hint : "Выключено") {
            Toggle(isOn: $enabled) {
                Text(toggleTitle).frame(maxWidth: .infinity, alignment: .leading)
            }
            .help(hint)
            .frame(minHeight: 26)
            ShortcutRow(title: "Сочетание клавиш", shortcuts: shortcuts, command: command)
            Divider()
            Button(actionTitle, action: action).disabled(!enabled)
                .buttonStyle(.link).font(.caption)
        }
    }
}

private struct ManagerSection: View {
    @ObservedObject var shortcuts: ShortcutStore
    @ObservedObject var settings: NoticeSettings

    var body: some View {
        let warning = settings.managerNeedsAccess ? "Требуется универсальный доступ" :
            (shortcuts.unavailable.isDisjoint(with: ShortcutCommand.windows) ? nil : "Есть недоступные сочетания")
        ToolSection(symbol: "rectangle.split.2x2", title: "Менеджер окон", warning: warning,
                    hint: "Разместить окно по центру, на половине или четверти экрана") {
            Toggle(isOn: Binding(get: { settings.managerEnabled }, set: settings.setManager)) {
                Text("Включить менеджер").frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(minHeight: 26)
            if settings.managerNeedsAccess {
                Button("Разрешить доступ…", action: settings.requestAccess)
                    .buttonStyle(.link).font(.caption)
            }
            ForEach(WindowPlacement.allCases, id: \.self) { placement in
                if placement == .left || placement == .topLeft || placement == .center { Divider() }
                ShortcutRow(title: placement.key.label, shortcuts: shortcuts, command: .window(placement))
            }
        }
    }
}

private struct ShortcutRow: View {
    let title: String
    @ObservedObject var shortcuts: ShortcutStore
    let command: ShortcutCommand
    @MenuState private var monitor: Any?
    @MenuState private var error: String?

    var body: some View {
        let combo = shortcuts.combo(for: command)
        let original = command.original
        let unavailable = shortcuts.unavailable.contains(command)
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(title).lineLimit(1).minimumScaleFactor(0.85)
                Spacer()
                if monitor == nil {
                    if combo != original {
                        Button { apply(original) } label: {
                            Image(systemName: "arrow.counterclockwise")
                        }
                        .buttonStyle(.plain).foregroundStyle(.secondary)
                        .accessibilityLabel("Вернуть " + original.label)
                        .help("Вернуть " + original.label)
                    }
                    Button(combo.label, action: record)
                        .accessibilityLabel(title + ", " + combo.label)
                        .controlSize(.regular)
                        .help("Нажмите, чтобы изменить сочетание")
                } else {
                    Text("Запись…").foregroundStyle(Color.accentColor)
                }
            }
            .frame(minHeight: 26)
            .onDisappear { cancel() }
            if monitor != nil {
                Text("Нажмите клавишу вместе с ⌘, ⌥ или ⌃. Можно добавить ⇧. Esc отменяет запись.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else if let message = error ?? (unavailable ? "Сочетание недоступно. Выберите другое." : nil) {
                Text(message).font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func record() {
        error = nil
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown]) { event in
            guard event.type == .keyDown else {
                cancel()
                return event
            }
            if event.keyCode == kVK_Escape {
                cancel()
            } else if let value = KeyCombo.recorded(code: Int(event.keyCode), flags: event.modifierFlags) {
                apply(value)
            } else {
                NSSound.beep()
            }
            return nil
        }
        if monitor != nil { GlobalShortcut.onRecordedHotKey = apply }
    }

    private func apply(_ value: KeyCombo) {
        cancel()
        error = shortcuts.assign(value, to: command) ? nil : "Сочетание " + value.label + " занято. Выберите другое."
    }

    private func cancel() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
            GlobalShortcut.onRecordedHotKey = nil
        }
        error = nil
    }
}

private struct MouseSection: View {
    @ObservedObject var settings: NoticeSettings

    private func binding<Value>(_ key: WritableKeyPath<WheelSettings, Value>) -> Binding<Value> {
        Binding(get: { settings.wheel[keyPath: key] }, set: { settings.setWheel(key, $0) })
    }

    var body: some View {
        ToolSection(symbol: "computermouse", title: "Мышь",
                    warning: settings.needsAccess ? "Требуется универсальный доступ" : nil,
                    hint: "Направление и плавность прокрутки, скорость указателя") {
            Toggle(isOn: binding(\.reverse)) {
                Text("Обратная прокрутка").frame(maxWidth: .infinity, alignment: .leading)
            }
            .help("Меняет направление обеих осей колеса. Трекпад работает как обычно.")
            .frame(minHeight: 26)
            Toggle(isOn: binding(\.smooth)) {
                Text("Плавная прокрутка").frame(maxWidth: .infinity, alignment: .leading)
            }
            .help("Сглаживает щелчки колеса при любом направлении прокрутки.")
            .frame(minHeight: 26)
            if settings.needsAccess {
                Button("Разрешить доступ…", action: settings.requestAccess)
                    .buttonStyle(.link).font(.caption)
            }
            if settings.wheel.smooth {
                Picker("Отклик", selection: binding(\.response)) {
                    Text("Быстрый").tag(WheelResponse.fast)
                    Text("Баланс").tag(WheelResponse.balanced)
                    Text("Мягкий").tag(WheelResponse.soft)
                }
                .pickerStyle(.segmented).labelsHidden().controlSize(.regular)
                .frame(maxWidth: .infinity)
                .help("Как быстро прокрутка останавливается после щелчка")
                MouseSlider(title: "Шаг колеса", value: binding(\.step), range: 0.5...2)
                    .help("Расстояние прокрутки за один щелчок колеса")
            }
            Divider()
            PointerRow(speed: settings.pointer)
        }
    }
}

private struct MouseSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var originalLabel = false

    var body: some View {
        let label = originalLabel && value == 1 ? "Исходная" :
            String(format: "%.1f×", locale: Locale(identifier: "ru_RU"), value)
        VStack(spacing: 3) {
            HStack {
                Text(title)
                Spacer()
                Text(label).font(.caption).monospacedDigit().foregroundStyle(.secondary)
            }
            Slider(value: Binding(get: { value }, set: { value = ($0 * 10).rounded() / 10 }),
                   in: range, step: 0.1) { Text(title) }
                .labelsHidden()
                .accessibilityValue(label)
        }
    }
}

private struct PointerRow: View {
    @ObservedObject var speed: PointerSpeed

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if speed.available {
                MouseSlider(title: "Скорость указателя",
                            value: Binding(get: { speed.factor }, set: speed.set),
                            range: 0.5...1.5, originalLabel: true)
                    .help("Изменяет скорость внешней мыши относительно исходной настройки macOS.")
            } else {
                Text("Скорость указателя")
                Text("Нет доступной мыши для настройки.")
                    .font(.caption).foregroundStyle(.secondary)
                Button("Открыть настройки мыши…") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.Mouse-Settings.extension") {
                        NSWorkspace.shared.open(url)
                    }
                }
                .buttonStyle(.link).font(.caption)
            }
            if speed.factor != 1 {
                Button("Вернуть исходную скорость") { speed.set(1) }
                    .buttonStyle(.link).font(.caption)
            }
        }
        .onAppear { speed.setVisible(true) }
        .onDisappear { speed.setVisible(false) }
    }
}

private struct MenuRow<Content: View>: View {
    let symbol: String
    let content: Content
    @MenuState private var hovered = false

    init(_ symbol: String, @ViewBuilder content: () -> Content) {
        self.symbol = symbol
        self.content = content()
    }

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: symbol)
                .font(.system(size: 15))
                .frame(width: 18)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            content
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(minHeight: 34)
        .contentShape(Rectangle())
        .background(RoundedRectangle(cornerRadius: 7).fill(.primary.opacity(hovered ? 0.07 : 0)))
        .onHover { hovered = $0 }
    }
}
