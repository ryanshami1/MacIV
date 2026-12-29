import SwiftUI

/// The menu bar: one menu per page, plus the player's controls.
struct Menus: Commands {
    static let titles = ["Start", "Cutscenes", "Missions", "Sandbox", "Extras", "Files", "Mods", "Controls"]
    @ObservedObject var model: AppModel
    private var ready: Bool { if case .ready = model.phase { return true }; return false }
    private func go(_ p: Page) { model.stop(); model.closeSandbox(); if p == .sandbox { model.enterSandbox() } else { model.page = p } }
    var body: some Commands {
        CommandMenu("Start") {
            Button("Go to Start") { go(.start) }.keyboardShortcut("1").disabled(!ready)
            Divider()
            Button("Check for Updates…") { model.stop(); if ready { go(.start) }; model.lookForUpdate(aloud: true) }
            Toggle("Look for Updates Every Day", isOn: Binding { Updates.wanted } set: { Updates.wanted = $0; model.objectWillChange.send() })
            Divider()
            Button("Change Game Folder…") { model.stop(); model.chooseFolder() }.keyboardShortcut("o")
        }
        CommandMenu("Cutscenes") {
            Button("All Cutscenes") { model.episode = nil; go(.cutscenes) }.keyboardShortcut("2").disabled(!ready)
            Divider()
            ForEach(Episode.allCases, id: \.self) { e in Button(["GTA IV", "The Lost and Damned", "The Ballad of Gay Tony"][Episode.allCases.firstIndex(of: e)!]) { model.episode = e; go(.cutscenes) }.disabled(!ready) }
        }
        CommandMenu("Missions") {
            Button("All Missions") { go(.missions) }.keyboardShortcut("5").disabled(!ready)
            Divider()
            ForEach(Episode.allCases, id: \.self) { e in Button(["GTA IV", "The Lost and Damned", "The Ballad of Gay Tony"][Episode.allCases.firstIndex(of: e)!]) { model.story = e; go(.missions) }.disabled(!ready) }
        }
        CommandMenu("Sandbox") {
            Button("Open the Sandbox") { if model.sandbox == nil { go(.sandbox) } }.keyboardShortcut("6").disabled(!ready)
            if let s = model.sandbox { Divider(); SandboxMenu(stage: s); Divider(); Button("Leave the Sandbox") { model.leaveSandbox() } }
        }
        CommandMenu("Extras") {
            Button("Cars") { go(.cars) }.keyboardShortcut("7").disabled(!ready); Button("Wardrobe") { go(.wardrobe) }.keyboardShortcut("8").disabled(!ready); Button("Radio") { go(.radio) }.keyboardShortcut("9").disabled(!ready); Button("tw@ Internet Café") { go(.tw) }.keyboardShortcut("0").disabled(!ready)
            Divider()
            Button("Radio Off") { model.radio.stop() }.disabled(!ready)
        }
        CommandMenu("Files") {
            Button("All Files") { model.stop(); model.closeSandbox(); model.browse(nil) }.keyboardShortcut("3").disabled(!ready)
            Divider()
            ForEach(Kind.allCases, id: \.self) { k in Button(k.title.capitalized) { model.stop(); model.closeSandbox(); model.browse(k) }.disabled(!ready) }
        }
        CommandMenu("Mods") {
            Button("Installed Mods and Changes") { go(.mods) }.keyboardShortcut("4").disabled(!ready)
            Button("Install a Mod…") { model.pickMod() }.keyboardShortcut("i").disabled(!ready || model.busy)
            Divider()
            Toggle("Edit Mode", isOn: Binding { model.editing } set: { model.setEditing($0) }).keyboardShortcut("e").disabled(!ready || model.busy)
            Button("Undo Last Change") { if let e = model.shop?.edits.first { model.change("undoing \(e.title)") { try $0.undo(e.id); return "undone: \(e.title)" } } }.keyboardShortcut("z", modifiers: [.command, .option]).disabled(!ready || model.busy || model.shop?.edits.isEmpty ?? true)
            Button("Restore Everything…") { model.restoreAll() }.disabled(!ready || model.busy || model.shop?.edits.isEmpty ?? true)
        }
        CommandMenu("Controls") {
            if let p = model.player { PlayerMenu(player: p); Divider(); Button("Back to Cutscenes") { model.stop() } }
            else { Button("Play Selected Cutscene") { if let s = model.scenes.first(where: { $0.id == model.scene }) { model.play(s.cut) } }.keyboardShortcut(.return).disabled(!ready || model.page != .cutscenes || model.scene == nil) }
            Divider()
            Button("Full Screen") { NSApp.mainWindow?.toggleFullScreen(nil) }.keyboardShortcut("f", modifiers: [.command, .control])
        }
    }
}

private struct PlayerMenu: View {
    @ObservedObject var player: CutscenePlayer
    var body: some View {
        Button(player.playing ? "Pause" : "Play") { player.toggle() }.keyboardShortcut(.space, modifiers: [])
        Button("Back 5 Seconds") { player.seek(player.time - 5) }.keyboardShortcut(.leftArrow, modifiers: [])
        Button("Forward 5 Seconds") { player.seek(player.time + 5) }.keyboardShortcut(.rightArrow, modifiers: [])
        Button("Restart") { player.seek(0) }.keyboardShortcut("r")
        Picker("Speed", selection: $player.speed) { Text("¼×").tag(0.25); Text("½×").tag(0.5); Text("1×").tag(1.0); Text("2×").tag(2.0) }
        Divider()
        Toggle("Free Camera", isOn: $player.free).keyboardShortcut("c", modifiers: [])
        Button("Photo Mode") { if player.photo.on { player.photo.on = false } else { player.openPhoto() } }.keyboardShortcut("p", modifiers: [])
        Button("Save a Clip…") { if player.clip == nil { player.openClip() } else { player.saveClip() } }.keyboardShortcut("s", modifiers: [.command, .shift]).disabled(player.stage == nil || player.saving != nil || player.photo.on)
        Toggle("Shadows, Sky and Sea", isOn: $player.effects)
        Picker("Time of Day", selection: $player.hour) { Text("Early Morning").tag(Float(6.5)); Text("Noon").tag(Float(12)); Text("Evening").tag(Float(18.75)); Text("Night").tag(Float(23)) }.disabled(!player.effects)
        Picker("Weather", selection: $player.weather) { ForEach(Weather.allCases) { Text($0.title.capitalized).tag($0) } }.disabled(!player.effects)
        Divider()
        Toggle("Subtitles", isOn: $player.showText).keyboardShortcut("s")
        Toggle("Sound", isOn: Binding { !player.muted } set: { player.muted = !$0 }).keyboardShortcut("m", modifiers: [.command, .shift])
    }
}

private struct SandboxMenu: View {
    @ObservedObject var stage: SandboxStage
    var body: some View {
        Toggle("Walk", isOn: $stage.walking)
        Toggle("Let Time Pass", isOn: $stage.flowing)
        Toggle("Traffic and People", isOn: $stage.alive)
        Toggle("Shadows and Reflections", isOn: $stage.effects)
        Button("Photo Mode") { if stage.photo.on { stage.photo.on = false } else { stage.openPhoto() } }.disabled(stage.film != nil && stage.reel.exporting != nil || stage.quest != nil)
        Picker("Weather", selection: $stage.weather) { ForEach(Weather.allCases) { Text($0.title.capitalized).tag($0) } }
        Divider()
        if stage.film == nil { Button("New Scene") { stage.open(nil) }.keyboardShortcut("n") } else { Button("Play or Pause Scene") { stage.play() }; Button("Camera Here") { stage.shoot() }.keyboardShortcut("k"); Button("Save Scene as Video…") { stage.exportFilm() }; Button("Finish Scene") { stage.closeFilm() } }
        Divider()
        Button("Copy Selected") { stage.copy() }.keyboardShortcut("d").disabled(stage.chosen == nil)
        Button("Remove Selected") { stage.remove() }.disabled(stage.chosen == nil)
        Button("Undo") { stage.undoLast() }
    }
}
