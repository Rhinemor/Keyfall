import AppKit
import UniformTypeIdentifiers

extension KeyfallApp {
    func bindSettings() {
        let p = ui.settings
        p.close.onClick = { [weak self] in self?.ui.sidebar = nil }
        ui.helpPane.close.onClick = p.close.onClick
        ui.helpPane.settings.onClick = { [weak self] in self?.showSettings(page:0) }
        p.onEdit = { [weak self] value in
            guard let self else { return }
            if value.skin != look.skin { stopColorEdit() }
            look = value
            updateLook()
        }
        p.onTab = { [weak self] in self?.stopColorEdit() }
        p.onColor = { [weak self] index in self?.editColor(index) }
        p.keyboard.onClick = { [weak self] in self?.keyboardMenu() }
        p.practice.onClick = ui.bar.practice.onClick
        p.focus.onClick = { [weak self] in self?.ui.sidebar = nil; self?.focus() }
        p.reset.onClick = { [weak self] in
            guard let self else { return }
            stopColorEdit()
            look = VisualSettings()
            updateLook()
            ui.show("已恢复默认外观和工具栏")
        }
        p.save.onClick = { [weak self] in self?.exportSettings() }
        p.apply.onClick = { [weak self] in self?.importSettings() }
    }

    func showSettings(page:Int? = nil) {
        if !ui.songs.isHidden { closeSongs(play:false) }
        if ui.sidebar == .settings && page == nil && !ui.focus { ui.sidebar = nil; return }
        ui.focus = false
        ui.sidebar = .settings
        if let page { ui.settings.show(page) }
        ui.settings.configure(look,wait:waiting)
    }

    func editColor(_ index:Int) {
        guard Skin.fields.indices.contains(index) else { return }
        let picker = NSColorPanel.shared
        editingColor = nil
        picker.showsAlpha = false
        picker.isContinuous = true
        picker.color = NSColor(rgb:look.skin[keyPath:Skin.fields[index].1])
        picker.title = "Keyfall  ·  "+Skin.fields[index].0
        picker.setTarget(self)
        picker.setAction(#selector(takeColor(_:)))
        editingColor = index
        if colorObserver == nil {
            colorObserver = NotificationCenter.default.addObserver(forName:NSWindow.willCloseNotification,
                object:picker,queue:.main) { [weak self] _ in self?.stopColorEdit(hide:false) }
        }
        picker.orderFront(nil)
    }
    @objc private func takeColor(_ panel:NSColorPanel) {
        guard let i = editingColor else { return }
        look.skin[keyPath:Skin.fields[i].1] = panel.color.rgbValue
        updateLook()
    }
    func stopColorEdit(hide:Bool = true) {
        guard editingColor != nil else { return }
        editingColor = nil
        let picker = NSColorPanel.shared
        picker.setTarget(nil); picker.setAction(nil)
        if let colorObserver { NotificationCenter.default.removeObserver(colorObserver); self.colorObserver = nil }
        if hide { picker.orderOut(nil) }
    }

    private func exportSettings() {
        stopColorEdit()
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "Keyfall 外观.json"
        panel.prompt = "导出"
        panel.beginSheetModal(for:window) { [weak self] answer in
            guard let self,answer == .OK,let url = panel.url else { return }
            do {
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted,.sortedKeys]
                try encoder.encode(look).write(to:url,options:.atomic)
                ui.show("外观方案已导出")
            } catch { errorAlert(error.localizedDescription) }
        }
    }

    private func importSettings() {
        stopColorEdit()
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.prompt = "导入"
        panel.message = "选择 Keyfall 导出的外观方案"
        panel.beginSheetModal(for:window) { [weak self] answer in
            guard let self,answer == .OK,let url = panel.url else { return }
            do {
                let size = try url.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0
                guard size <= 64*1024 else { throw KeyfallError("外观方案太大，请选择 Keyfall 导出的 JSON 文件。") }
                look = try VisualSettings.decode(Data(contentsOf:url))
                updateLook()
                ui.show("已应用外观方案")
            } catch { errorAlert(error.localizedDescription) }
        }
    }
}
