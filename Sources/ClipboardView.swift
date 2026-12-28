import SwiftUI

struct ClipboardView: View {
    @ObservedObject var history: ClipboardHistory
    let autoPaste: Bool
    let choose: (ClipboardEntry) -> Void
    let close: () -> Void
    let enablePaste: () -> Void
    @FocusState private var searching: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 9) {
                Image(systemName: "doc.on.clipboard").foregroundStyle(Color.accentColor)
                Text("Буфер обмена").font(.system(size: 16, weight: .semibold))
                Spacer()
                Button("Очистить", action: history.clear)
                    .buttonStyle(.link)
                    .font(.callout)
                    .disabled(!history.entries.contains { !$0.pinned })
                    .help("Удалить все записи, кроме закреплённых")
                Button(action: close) { Image(systemName: "xmark.circle.fill").font(.title3) }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("Закрыть (Esc)")
            }
            .padding(.horizontal, 17)
            .padding(.top, 16)

            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Поиск по истории", text: $history.query)
                    .textFieldStyle(.plain)
                    .focused($searching)
                if !history.query.isEmpty {
                    Button { history.query = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).foregroundStyle(.secondary)
                        .help("Сбросить поиск")
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 9))
            .padding(.horizontal, 14)
            .padding(.vertical, 12)

            let entries = history.results
            let selection = history.selection?.id
            if history.searching {
                ProgressView("Поиск…")
                    .controlSize(.small)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if entries.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: history.query.isEmpty ? "doc.on.clipboard" : "magnifyingglass")
                        .font(.system(size: 32, weight: .light)).foregroundStyle(.secondary)
                    Text(history.query.isEmpty ? "История пуста" : "Ничего не найдено").font(.headline)
                    Text(emptyMessage)
                        .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                .padding(.horizontal, 32)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { reader in
                    ScrollView {
                        LazyVStack(spacing: 3) {
                            ForEach(entries) { entry in
                                ClipboardRow(entry: entry, selected: selection == entry.id,
                                             choose: { choose(entry) },
                                             pin: { history.togglePin(entry.id) },
                                             remove: { history.remove(entry.id) })
                            }
                        }
                        .padding(.horizontal, 10)
                    }
                    .onChange(of: selection) { id in
                        if let id { reader.scrollTo(id) }
                    }
                }
            }
            Divider().padding(.top, 6)
            HStack(spacing: 8) {
                Text("↑↓  Выбор")
                Spacer()
                if autoPaste {
                    Text("↵  Вставить")
                } else {
                    Button("Автовставка…", action: enablePaste)
                        .buttonStyle(.link)
                        .help("Для автовставки разрешите универсальный доступ")
                    Text("↵  Копировать, затем ⌘V")
                }
            }
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 16)
            .frame(height: 35)
        }
        .frame(width: 390, height: 402)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.primary.opacity(0.12), lineWidth: 0.75))
        .onAppear { searching = true }
    }

    private var emptyMessage: String {
        if !history.query.isEmpty { return "Попробуйте другой запрос." }
        if history.denied { return "Разрешите приложению читать буфер обмена в настройках macOS." }
        return "Скопируйте текст, файл или изображение, и они появятся здесь."
    }
}

private typealias RowState<Value> = State<Value>

private struct ClipboardRow: View {
    let entry: ClipboardEntry
    let selected: Bool
    let choose: () -> Void
    let pin: () -> Void
    let remove: () -> Void
    @RowState private var hovered = false
    @RowState private var revealed = false
    @RowState private var thumbnail: CGImage?

    private var hidden: Bool { entry.isConfidential && !revealed }

    private var icon: (String, Color) {
        if hidden { return ("lock.fill", .secondary) }
        switch entry.content {
        case .files: return ("folder.fill", .blue)
        case .image: return ("photo", .green)
        case .text:
            return entry.title.hasPrefix("https://") || entry.title.hasPrefix("http://")
                ? ("link", .teal) : ("text.alignleft", .indigo)
        }
    }

    var body: some View {
        HStack(spacing: 7) {
            Button(action: choose) {
                HStack(spacing: 11) {
                    if !hidden, let image = thumbnail {
                        Image(decorative: image, scale: 2).resizable().scaledToFill()
                            .frame(width: 36, height: 36).clipShape(RoundedRectangle(cornerRadius: 8))
                    } else {
                        Image(systemName: icon.0).font(.system(size: 16, weight: .medium))
                            .foregroundStyle(icon.1)
                            .frame(width: 36, height: 36)
                            .background(icon.1.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                    }
                    Text(hidden ? "Конфиденциально" : (entry.title.isEmpty ? "Пробелы" : entry.title))
                        .lineLimit(2).multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: 52)
                .contentShape(Rectangle())
            }
            if entry.isConfidential {
                Button { revealed.toggle() } label: {
                    Image(systemName: hidden ? "eye" : "eye.slash")
                        .frame(width: 19, height: 28)
                }
                .foregroundStyle(.secondary)
                .help(hidden ? "Показать содержимое" : "Скрыть содержимое")
            }
            if selected || hovered || entry.pinned {
                Button(action: pin) {
                    Image(systemName: entry.pinned ? "pin.fill" : "pin")
                        .foregroundStyle(entry.pinned ? Color.accentColor : Color.secondary)
                        .frame(width: 19, height: 28)
                }
                .help(entry.pinned ? "Открепить" : "Закрепить")
            }
            if selected || hovered {
                Button(action: remove) {
                    Image(systemName: "xmark").font(.caption).frame(width: 19, height: 28)
                }
                .foregroundStyle(.secondary)
                .help("Удалить из истории")
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 10)
        .background(RoundedRectangle(cornerRadius: 11)
            .fill(selected ? Color.accentColor.opacity(0.15) : Color.primary.opacity(hovered ? 0.055 : 0)))
        .onHover { hovered = $0 }
        .task(id: hidden) {
            guard !hidden, thumbnail == nil, case .image = entry.content else { return }
            let image = await ThumbnailLoader.shared.load(entry)
            if !Task.isCancelled { thumbnail = image }
        }
    }
}

// Limit peak memory when the panel shows several large screenshots at once.
private actor ThumbnailLoader {
    static let shared = ThumbnailLoader()

    func load(_ entry: ClipboardEntry) -> CGImage? {
        guard !Task.isCancelled else { return nil }
        return entry.preview
    }
}
