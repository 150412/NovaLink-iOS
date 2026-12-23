import SwiftUI

/// Customizable Gaming & PC Control Virtual Button Overlay with Drag-and-Drop Visual Studio Editor.
public struct VirtualControlsOverlayView: View {
    @EnvironmentObject private var store: AppStore
    let client: NativeStreamClient
    @Binding var editMode: Bool

    @State private var selectedItemId: String? = nil
    @State private var showAddSheet: Bool = false
    @State private var toggledIds: Set<String> = []
    @State private var pressedIds: Set<String> = []

    public init(client: NativeStreamClient, editMode: Binding<Bool>) {
        self.client = client
        self._editMode = editMode
    }

    private var scheme: VirtualButtonScheme {
        store.activeScheme
    }

    public var body: some View {
        GeometryReader { geo in
            ZStack {
                ForEach(scheme.items) { item in
                    if item.kind == .joystickWASD {
                        VirtualJoystickPad(
                            item: item,
                            opacity: editMode ? max(0.88, store.virtualButtonOpacity) : store.virtualButtonOpacity,
                            editMode: editMode,
                            isSelected: selectedItemId == item.id,
                            canvasSize: geo.size,
                            client: client,
                            onSelect: { selectedItemId = item.id },
                            onMoved: { nx, ny in updateItemPosition(id: item.id, nx: nx, ny: ny) }
                        )
                    } else {
                        VirtualKeyCircle(
                            item: item,
                            opacity: editMode ? max(0.88, store.virtualButtonOpacity) : store.virtualButtonOpacity,
                            editMode: editMode,
                            isSelected: selectedItemId == item.id,
                            isActive: pressedIds.contains(item.id) || toggledIds.contains(item.id),
                            canvasSize: geo.size,
                            onSelect: { selectedItemId = item.id },
                            onMoved: { nx, ny in updateItemPosition(id: item.id, nx: nx, ny: ny) },
                            onPressChanged: { down in handleButtonPress(item: item, down: down) }
                        )
                    }
                }

                // Edit Mode Bottom Studio Dock
                if editMode {
                    VStack {
                        Spacer()
                        editorBar
                            .padding(.horizontal, 16)
                            .padding(.bottom, 14)
                    }
                }
            }
        }
        .sheet(isPresented: $showAddSheet) {
            AddVirtualButtonSheet { newItem in
                var updated = scheme
                updated.items.append(newItem)
                store.updateActiveScheme(updated)
                selectedItemId = newItem.id
            }
        }
    }

    private var editorBar: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Menu {
                    ForEach(store.buttonSchemes) { s in
                        Button(s.name) {
                            store.activeSchemeId = s.id
                            selectedItemId = nil
                        }
                    }
                } label: {
                    Label(scheme.name, systemImage: "gamecontroller.fill")
                        .font(.caption.weight(.bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(Color.white.opacity(0.16)))
                }

                Button {
                    showAddSheet = true
                } label: {
                    Label("添加按键", systemImage: "plus.circle.fill")
                        .font(.caption.weight(.bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(NovaTheme.accent))
                }

                if let selId = selectedItemId, let sel = scheme.items.first(where: { $0.id == selId }) {
                    Button {
                        resizeItem(id: selId, delta: 8)
                    } label: {
                        Image(systemName: "plus.magnifyingglass")
                            .foregroundColor(.white)
                            .padding(6)
                            .background(Circle().fill(Color.white.opacity(0.16)))
                    }
                    Button {
                        resizeItem(id: selId, delta: -8)
                    } label: {
                        Image(systemName: "minus.magnifyingglass")
                            .foregroundColor(.white)
                            .padding(6)
                            .background(Circle().fill(Color.white.opacity(0.16)))
                    }
                    Button {
                        deleteItem(id: sel.id)
                    } label: {
                        Image(systemName: "trash.fill")
                            .foregroundColor(.red)
                            .padding(6)
                            .background(Circle().fill(Color.red.opacity(0.2)))
                    }
                }

                Spacer()

                Button {
                    editMode = false
                    selectedItemId = nil
                } label: {
                    Text("✓ 完成并保存")
                        .font(.caption.weight(.bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(NovaTheme.emerald))
                }
            }

            HStack(spacing: 8) {
                Text("拖动按键即可自由摆位 · 透明度 \(Int(store.virtualButtonOpacity * 100))%")
                    .font(.caption2)
                    .foregroundColor(.white.opacity(0.8))
                Slider(value: $store.virtualButtonOpacity, in: 0.2...1.0, step: 0.05)
                    .frame(maxWidth: 150)
                    .tint(NovaTheme.cyan)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(red: 0.07, green: 0.11, blue: 0.18).opacity(0.94))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(NovaTheme.cyan.opacity(0.55), lineWidth: 1))
        )
    }

    private func handleButtonPress(item: VirtualButtonItem, down: Bool) {
        if item.toggleMode {
            guard down else { return }
            if toggledIds.contains(item.id) {
                toggledIds.remove(item.id)
                emitAction(item: item, down: false)
            } else {
                toggledIds.insert(item.id)
                emitAction(item: item, down: true)
            }
            return
        }

        if down {
            if !pressedIds.contains(item.id) {
                pressedIds.insert(item.id)
                emitAction(item: item, down: true)
            }
        } else {
            if pressedIds.contains(item.id) {
                pressedIds.remove(item.id)
                emitAction(item: item, down: false)
            }
        }
    }

    private func emitAction(item: VirtualButtonItem, down: Bool) {
        switch item.kind {
        case .mouseLeft:
            client.sendMouseButton(down: down, button: 1)
        case .mouseRight:
            client.sendMouseButton(down: down, button: 3)
        case .key:
            for vk in item.vkCodes {
                client.sendKeyboard(vkCode: vk, down: down)
            }
        case .combo:
            if down {
                client.sendKeyCombo(item.vkCodes)
            }
        case .joystickWASD:
            break
        }
    }

    private func updateItemPosition(id: String, nx: Double, ny: Double) {
        var updated = scheme
        guard let idx = updated.items.firstIndex(where: { $0.id == id }) else { return }
        updated.items[idx].normX = min(0.96, max(0.04, nx))
        updated.items[idx].normY = min(0.94, max(0.06, ny))
        store.updateActiveScheme(updated)
    }

    private func resizeItem(id: String, delta: Double) {
        var updated = scheme
        guard let idx = updated.items.firstIndex(where: { $0.id == id }) else { return }
        updated.items[idx].size = min(150, max(40, updated.items[idx].size + delta))
        store.updateActiveScheme(updated)
    }

    private func deleteItem(id: String) {
        var updated = scheme
        updated.items.removeAll { $0.id == id }
        store.updateActiveScheme(updated)
        selectedItemId = nil
    }
}

private struct VirtualKeyCircle: View {
    let item: VirtualButtonItem
    let opacity: Double
    let editMode: Bool
    let isSelected: Bool
    let isActive: Bool
    let canvasSize: CGSize
    let onSelect: () -> Void
    let onMoved: (Double, Double) -> Void
    let onPressChanged: (Bool) -> Void

    @State private var dragOffset: CGSize = .zero

    var body: some View {
        let accent = NovaTheme.color(fromHex: item.colorHex)
        let posX = item.normX * canvasSize.width + dragOffset.width
        let posY = item.normY * canvasSize.height + dragOffset.height

        ZStack {
            Circle()
                .fill(isActive ? accent.opacity(min(1.0, opacity + 0.2)) : Color.black.opacity(opacity * 0.62))
                .overlay(
                    Circle()
                        .stroke(isSelected ? Color.white : accent.opacity(opacity), lineWidth: isSelected ? 2.8 : 1.8)
                )
            VStack(spacing: 1) {
                Text(item.label)
                    .font(.system(size: max(11, item.size * 0.22), weight: .bold))
                    .foregroundColor(.white)
                    .lineLimit(1)
                if item.kind == .key, let vk = item.vkCodes.first {
                    Text(WinVK.name(for: vk))
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundColor(.white.opacity(0.72))
                }
            }
            .padding(4)
        }
        .frame(width: item.size, height: item.size)
        .position(x: posX, y: posY)
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { val in
                    if editMode {
                        onSelect()
                        dragOffset = val.translation
                    } else {
                        onPressChanged(true)
                    }
                }
                .onEnded { val in
                    if editMode {
                        let newX = (item.normX * canvasSize.width + val.translation.width) / max(1, canvasSize.width)
                        let newY = (item.normY * canvasSize.height + val.translation.height) / max(1, canvasSize.height)
                        dragOffset = .zero
                        onMoved(newX, newY)
                    } else {
                        onPressChanged(false)
                    }
                }
        )
    }
}

private struct VirtualJoystickPad: View {
    let item: VirtualButtonItem
    let opacity: Double
    let editMode: Bool
    let isSelected: Bool
    let canvasSize: CGSize
    let client: NativeStreamClient
    let onSelect: () -> Void
    let onMoved: (Double, Double) -> Void

    @State private var knobOffset: CGSize = .zero
    @State private var dragOffset: CGSize = .zero
    @State private var wDown = false
    @State private var aDown = false
    @State private var sDown = false
    @State private var dDown = false

    var body: some View {
        let accent = NovaTheme.color(fromHex: item.colorHex)
        let radius = item.size * 0.5
        let posX = item.normX * canvasSize.width + dragOffset.width
        let posY = item.normY * canvasSize.height + dragOffset.height

        ZStack {
            Circle()
                .fill(Color.black.opacity(opacity * 0.50))
                .overlay(
                    Circle().stroke(isSelected ? Color.white : accent.opacity(opacity), lineWidth: isSelected ? 2.6 : 1.8)
                )
            VStack {
                Text("W").font(.caption2.bold()).foregroundColor(.white.opacity(wDown ? 1 : 0.65))
                Spacer()
                Text("S").font(.caption2.bold()).foregroundColor(.white.opacity(sDown ? 1 : 0.65))
            }
            .padding(.vertical, 8)
            HStack {
                Text("A").font(.caption2.bold()).foregroundColor(.white.opacity(aDown ? 1 : 0.65))
                Spacer()
                Text("D").font(.caption2.bold()).foregroundColor(.white.opacity(dDown ? 1 : 0.65))
            }
            .padding(.horizontal, 10)

            Circle()
                .fill(accent.opacity(min(1.0, opacity + 0.15)))
                .frame(width: item.size * 0.38, height: item.size * 0.38)
                .offset(knobOffset)
        }
        .frame(width: item.size, height: item.size)
        .position(x: posX, y: posY)
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { val in
                    if editMode {
                        onSelect()
                        dragOffset = val.translation
                    } else {
                        let dx = val.location.x - radius
                        let dy = val.location.y - radius
                        let dist = hypot(dx, dy)
                        let maxR = radius * 0.62
                        let clamped = dist > maxR ? maxR / max(0.001, dist) : 1.0
                        knobOffset = CGSize(width: dx * clamped, height: dy * clamped)
                        updateWASD(dx: dx / max(1, radius), dy: dy / max(1, radius))
                    }
                }
                .onEnded { val in
                    if editMode {
                        let newX = (item.normX * canvasSize.width + val.translation.width) / max(1, canvasSize.width)
                        let newY = (item.normY * canvasSize.height + val.translation.height) / max(1, canvasSize.height)
                        dragOffset = .zero
                        onMoved(newX, newY)
                    } else {
                        knobOffset = .zero
                        releaseAllWASD()
                    }
                }
        )
    }

    private func updateWASD(dx: Double, dy: Double) {
        let deadzone = 0.24
        let nextW = dy < -deadzone
        let nextS = dy > deadzone
        let nextA = dx < -deadzone
        let nextD = dx > deadzone

        let vkW: UInt16 = item.vkCodes.count > 0 ? item.vkCodes[0] : 0x57
        let vkA: UInt16 = item.vkCodes.count > 1 ? item.vkCodes[1] : 0x41
        let vkS: UInt16 = item.vkCodes.count > 2 ? item.vkCodes[2] : 0x53
        let vkD: UInt16 = item.vkCodes.count > 3 ? item.vkCodes[3] : 0x44

        if nextW != wDown { wDown = nextW; client.sendKeyboard(vkCode: vkW, down: nextW) }
        if nextA != aDown { aDown = nextA; client.sendKeyboard(vkCode: vkA, down: nextA) }
        if nextS != sDown { sDown = nextS; client.sendKeyboard(vkCode: vkS, down: nextS) }
        if nextD != dDown { dDown = nextD; client.sendKeyboard(vkCode: vkD, down: nextD) }
    }

    private func releaseAllWASD() {
        let vkW: UInt16 = item.vkCodes.count > 0 ? item.vkCodes[0] : 0x57
        let vkA: UInt16 = item.vkCodes.count > 1 ? item.vkCodes[1] : 0x41
        let vkS: UInt16 = item.vkCodes.count > 2 ? item.vkCodes[2] : 0x53
        let vkD: UInt16 = item.vkCodes.count > 3 ? item.vkCodes[3] : 0x44

        if wDown { wDown = false; client.sendKeyboard(vkCode: vkW, down: false) }
        if aDown { aDown = false; client.sendKeyboard(vkCode: vkA, down: false) }
        if sDown { sDown = false; client.sendKeyboard(vkCode: vkS, down: false) }
        if dDown { dDown = false; client.sendKeyboard(vkCode: vkD, down: false) }
    }
}

private struct AddVirtualButtonSheet: View {
    @Environment(\.dismiss) private var dismiss
    let onAdd: (VirtualButtonItem) -> Void

    @State private var label: String = "技能"
    @State private var kind: VirtualButtonKind = .key
    @State private var selectedVk: UInt16 = 0x45 // E
    @State private var colorHex: String = "#38BDF8"
    @State private var toggleMode: Bool = false

    private let colors = ["#38BDF8", "#EF4444", "#F59E0B", "#10B981", "#A855F7", "#94A3B8"]

    var body: some View {
        NavigationStack {
            Form {
                Section("按键属性") {
                    TextField("按钮名称", text: $label)
                    Picker("类型", selection: $kind) {
                        ForEach(VirtualButtonKind.allCases) { k in
                            Text(k.displayName).tag(k)
                        }
                    }
                    if kind == .key || kind == .combo {
                        Picker(kind == .combo ? "Ctrl + 绑定键位" : "绑定键位", selection: $selectedVk) {
                            ForEach(WinVK.commonKeys, id: \.code) { k in
                                Text(k.name).tag(k.code)
                            }
                        }
                    }
                    Toggle("锁定开关模式（点一次按下，再点松开）", isOn: $toggleMode)
                }

                Section("按钮配色") {
                    HStack(spacing: 12) {
                        ForEach(colors, id: \.self) { hex in
                            Circle()
                                .fill(NovaTheme.color(fromHex: hex))
                                .frame(width: 30, height: 30)
                                .overlay(Circle().stroke(Color.white, lineWidth: colorHex == hex ? 3 : 0))
                                .onTapGesture { colorHex = hex }
                        }
                    }
                }
            }
            .navigationTitle("添加虚拟按键")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("添加") {
                        let vks: [UInt16]
                        switch kind {
                        case .joystickWASD: vks = [0x57, 0x41, 0x53, 0x44]
                        case .key: vks = [selectedVk]
                        case .combo: vks = [0x11, selectedVk]
                        case .mouseLeft, .mouseRight: vks = []
                        }
                        let item = VirtualButtonItem(
                            label: label.isEmpty ? "按键" : label,
                            kind: kind,
                            vkCodes: vks,
                            normX: 0.5,
                            normY: 0.55,
                            size: kind == .joystickWASD ? 128 : 58,
                            colorHex: colorHex,
                            toggleMode: toggleMode
                        )
                        onAdd(item)
                        dismiss()
                    }
                    .fontWeight(.bold)
                }
            }
        }
    }
}
