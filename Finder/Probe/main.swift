import AppKit
import FinderSync

// Keep the normal app's hotkeys, mouse handling and clipboard monitor out of this process.
let app = NSApplication.shared
let alert = NSAlert()
alert.icon = NSImage(named: NSImage.applicationIconName)
alert.messageText = "notdot · Проверка меню Finder"
alert.informativeText = FIFinderSyncController.isExtensionEnabled
    ? "Расширение включено. Нажмите правой кнопкой на фоне тестовой папки или рабочего стола."
    : "Включите notdot Finder Test в системных настройках расширений Finder."
alert.addButton(withTitle: "Открыть папку")
alert.addButton(withTitle: "Настроить…")
alert.addButton(withTitle: "Закрыть")
switch alert.runModal() {
case .alertFirstButtonReturn:
    NSWorkspace.shared.open(Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("Finder Test"))
case .alertSecondButtonReturn:
    FIFinderSyncController.showExtensionManagementInterface()
default: break
}
