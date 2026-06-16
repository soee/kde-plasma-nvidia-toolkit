import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.plasma.plasmoid
import org.kde.plasma.components as PlasmaComponents3
import org.kde.plasma.extras as PlasmaExtras
import org.kde.plasma.plasma5support as Plasma5Support
import org.kde.kirigami as Kirigami
import org.kde.ksvg as KSvg

PlasmoidItem {
    id: root

    // --- parsed state --------------------------------------------------
    property var stats: ({})
    property bool gpuOk: false
    property string errorText: ""

    readonly property int gpuIndex: Plasmoid.configuration.gpuIndex
    readonly property int refreshInterval: Plasmoid.configuration.refreshInterval
    readonly property string smiPath: Plasmoid.configuration.nvidiaSmiPath || "nvidia-smi"
    readonly property string compactMetric: Plasmoid.configuration.compactMetric

    readonly property string queryCmd:
        smiPath + " --query-gpu=name,pstate,clocks.gr,clocks.max.gr,clocks.mem,clocks.max.memory," +
        "utilization.gpu,utilization.memory,temperature.gpu,power.draw,power.limit," +
        "memory.used,memory.total,fan.speed,driver_version --format=csv,noheader,nounits -i " + gpuIndex

    // One-shot: kernel module license -> open ("Dual MIT/GPL") vs proprietary ("NVIDIA").
    readonly property string moduleCmd:
        "modinfo -F license nvidia 2>/dev/null || /usr/sbin/modinfo -F license nvidia 2>/dev/null || /sbin/modinfo -F license nvidia 2>/dev/null"

    property string driverVersion: ""
    property string moduleType: ""

    // --- clock-floor control state (read-only detection, no root) -------
    readonly property string privBin: "/usr/local/bin/nvidia-clock-control"
    readonly property string statusCmd:
        "printf '%s|%s|%s' " +
        "\"$(test -x " + privBin + " && echo 1 || echo 0)\" " +
        "\"$(test -e /run/nvidia-clock-floor.active && echo 1 || echo 0)\" " +
        "\"$(systemctl is-enabled nvidia-clock-floor.service 2>/dev/null || echo disabled)\""

    property bool ctrlInstalled: false   // helper present?
    property bool stableActive: false    // floor currently applied?
    property bool startupEnabled: false  // systemd service enabled?
    property bool ctrlBusy: false        // a privileged action in flight
    property string ctrlError: ""

    // --- display (output-side) info: refresh rate + VRR mode -----------
    readonly property string displayCmd: "kscreen-doctor -j 2>/dev/null"
    property int refreshRate: 0
    property string vrrMode: ""

    // --- data source: run nvidia-smi -----------------------------------
    Plasma5Support.DataSource {
        id: executable
        engine: "executable"
        connectedSources: []
        onNewData: function(sourceName, data) {
            disconnectSource(sourceName)
            const stdout = (data["stdout"] || "").trim()
            const exitCode = data["exit code"]

            // Privileged action result (pkexec ...): refresh state, surface errors.
            if (sourceName.indexOf("pkexec") === 0) {
                root.ctrlBusy = false
                root.ctrlError = (exitCode === 0)
                    ? ""
                    : ((data["stderr"] || "").trim() || i18n("Action failed or was cancelled"))
                root.refreshStatus()
                postActionTimer.restart()
                return
            }

            // Control status query (installed / active / startup-enabled).
            if (sourceName === root.statusCmd) {
                root.parseStatus(stdout)
                return
            }

            // Display info query (refresh rate + VRR).
            if (sourceName === root.displayCmd) {
                root.parseDisplay(stdout)
                return
            }

            // Module license query (one-shot, runs at startup).
            if (sourceName === root.moduleCmd) {
                if (stdout.length === 0) {
                    root.moduleType = ""
                } else if (stdout.toUpperCase().indexOf("GPL") !== -1) {
                    root.moduleType = i18n("Open kernel module")
                } else {
                    root.moduleType = i18n("Proprietary kernel module")
                }
                return
            }

            // Regular nvidia-smi stats query.
            if (exitCode !== 0 || stdout.length === 0) {
                root.gpuOk = false
                root.errorText = (data["stderr"] || "nvidia-smi failed").trim()
                return
            }
            root.parseCsv(stdout)
        }
        function run() { connectSource(root.queryCmd) }
        function fetchModule() { connectSource(root.moduleCmd) }
        function fetchStatus() { connectSource(root.statusCmd) }
        function fetchDisplay() { connectSource(root.displayCmd) }
    }

    Component.onCompleted: { executable.fetchModule(); refreshStatus(); executable.fetchDisplay() }

    function num(v) { const n = parseFloat(v); return isNaN(n) ? 0 : n }

    function parseCsv(line) {
        // nvidia-smi may emit several GPUs; take the first matching line.
        const first = line.split("\n")[0]
        const p = first.split(",").map(s => s.trim())
        if (p.length < 13) {
            root.gpuOk = false
            root.errorText = "Unexpected nvidia-smi output"
            return
        }
        root.stats = {
            name: p[0],
            pstate: p[1],
            clockGr: num(p[2]),       clockGrMax: num(p[3]),
            clockMem: num(p[4]),      clockMemMax: num(p[5]),
            utilGpu: num(p[6]),       utilMem: num(p[7]),
            temp: num(p[8]),
            powerDraw: num(p[9]),     powerLimit: num(p[10]),
            memUsed: num(p[11]),      memTotal: num(p[12]),
            fan: p.length > 13 ? p[13] : "N/A"
        }
        if (p.length > 14) root.driverVersion = p[14]
        root.gpuOk = true
        root.errorText = ""
    }

    function parseStatus(out) {
        const p = out.split("|")
        root.ctrlInstalled = p[0] === "1"
        root.stableActive = p[1] === "1"
        root.startupEnabled = (p.length > 2 ? p[2].trim() : "") === "enabled"
    }

    function refreshStatus() { executable.fetchStatus() }

    function parseDisplay(out) {
        if (!out || out.length === 0) { root.refreshRate = 0; root.vrrMode = ""; return }
        try {
            const d = JSON.parse(out)
            let outs = (d.outputs || []).filter(o => o.enabled)
            outs.sort((a, b) => (a.priority || 99) - (b.priority || 99))
            const o = outs[0]
            if (!o) { root.refreshRate = 0; root.vrrMode = ""; return }
            let rate = 0
            for (const m of (o.modes || [])) {
                if (m.id === o.currentModeId) { rate = m.refreshRate || 0; break }
            }
            root.refreshRate = Math.round(rate)
            // KScreen VrrPolicy enum: Never=0, Always=1, Automatic=2.
            const map = { 0: i18n("Never"), 1: i18n("Always"), 2: i18n("Automatic") }
            root.vrrMode = (o.vrrPolicy in map) ? map[o.vrrPolicy] : i18n("n/a")
        } catch (e) {
            root.refreshRate = 0
            root.vrrMode = ""
        }
    }

    // Escalate via pkexec + polkit (see system/org.soee.nvidiastats.policy).
    function runPriv(action) {
        root.ctrlBusy = true
        root.ctrlError = ""
        executable.connectSource("pkexec " + privBin + " " + action)
    }

    // Toggle based on KNOWN state (not the switch's checked value) to avoid races.
    function toggleStable() {
        if (root.stableActive)
            runPriv("restore")
        else  // pass floors + GPU index; helper applies to that GPU and persists for boot/resume
            runPriv("apply " + Plasmoid.configuration.coreFloor + " " + Plasmoid.configuration.memFloor
                    + " " + Plasmoid.configuration.gpuIndex)
    }
    function toggleStartup() {
        runPriv(root.startupEnabled
                ? "disable-startup"
                : "enable-startup " + Plasmoid.configuration.gpuIndex)
    }

    Timer {
        interval: Math.max(500, root.refreshInterval)
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: executable.run()
    }

    // Poll control status + display info less often than stats.
    Timer {
        interval: 5000
        running: true
        repeat: true
        onTriggered: { root.refreshStatus(); executable.fetchDisplay() }
    }
    // Re-check shortly after a privileged action so the UI settles to real state.
    Timer {
        id: postActionTimer
        interval: 1500
        repeat: false
        onTriggered: root.refreshStatus()
    }

    // --- panel tooltip -------------------------------------------------
    toolTipMainText: gpuOk ? (stats.name || "NVIDIA GPU") : "NVIDIA GPU Stats"
    toolTipSubText: gpuOk
        ? i18n("P-state %1 · Core %2 MHz · Mem %3 MHz\nGPU %4%% · %5°C · %6 W",
               stats.pstate, stats.clockGr, stats.clockMem,
               stats.utilGpu, stats.temp, Math.round(stats.powerDraw))
        : (errorText.length ? errorText : i18n("Waiting for nvidia-smi…"))

    preferredRepresentation: compactRepresentation

    // --- compact (panel) representation --------------------------------
    compactRepresentation: MouseArea {
        id: compact
        Layout.minimumWidth: compactRow.implicitWidth + Kirigami.Units.smallSpacing * 2
        hoverEnabled: true
        onClicked: root.expanded = !root.expanded

        function compactText() {
            if (!root.gpuOk) return "–"
            switch (root.compactMetric) {
            case "gpu":   return root.stats.utilGpu + "%"
            case "mem":   return root.stats.utilMem + "%"
            case "power": return Math.round(root.stats.powerDraw) + " W"
            default:      return root.stats.temp + "°C"
            }
        }

        RowLayout {
            id: compactRow
            anchors.centerIn: parent
            spacing: Kirigami.Units.smallSpacing

            Kirigami.Icon {
                source: "video-display"
                Layout.preferredHeight: Math.min(compact.height, Kirigami.Units.iconSizes.smallMedium)
                Layout.preferredWidth: Layout.preferredHeight
            }
            PlasmaComponents3.Label {
                text: compact.compactText()
            }
        }
    }

    // --- full representation -------------------------------------------
    fullRepresentation: Item {
        Layout.minimumWidth: Kirigami.Units.gridUnit * 23
        Layout.preferredWidth: Kirigami.Units.gridUnit * 25
        // Keep a minimum so the footer sticks to the bottom with a gap when content
        // is short, but grow to fit when the controls section appears (no clipping).
        Layout.preferredHeight: Math.max(Kirigami.Units.gridUnit * 22,
            col.implicitHeight + footer.implicitHeight + 3 * Kirigami.Units.largeSpacing)
        Layout.minimumHeight: Layout.preferredHeight

        ColumnLayout {
            id: col
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Kirigami.Units.largeSpacing
            spacing: Kirigami.Units.largeSpacing

            RowLayout {
                Layout.fillWidth: true
                spacing: Kirigami.Units.largeSpacing
                Kirigami.Icon {
                    source: "video-display"
                    Layout.preferredHeight: Kirigami.Units.iconSizes.medium
                    Layout.preferredWidth: Kirigami.Units.iconSizes.medium
                }
                ColumnLayout {
                    spacing: 0
                    Layout.fillWidth: true
                    Kirigami.Heading {
                        level: 3
                        text: root.gpuOk ? root.stats.name : i18n("NVIDIA GPU Stats")
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }
                }

                // Keep the popup pinned open (like the system tray pin).
                PlasmaComponents3.ToolButton {
                    Layout.alignment: Qt.AlignTop
                    icon.name: "window-pin"
                    checkable: true
                    checked: !root.hideOnWindowDeactivate
                    onToggled: root.hideOnWindowDeactivate = !checked
                    QQC2.ToolTip.text: i18n("Keep open")
                    QQC2.ToolTip.visible: hovered
                    QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
                }
            }

            PlasmaComponents3.Label {
                visible: !root.gpuOk
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                text: root.errorText.length ? root.errorText : i18n("Waiting for nvidia-smi…")
            }

            PlasmaExtras.ListSectionHeader { Layout.fillWidth: true; label: i18n("Utilization"); visible: root.gpuOk }

            ColumnLayout {
                visible: root.gpuOk
                Layout.fillWidth: true
                spacing: Kirigami.Units.smallSpacing

                MeterRow { label: i18n("GPU"); value: root.gpuOk ? root.stats.utilGpu : 0; max: 100
                           caption: (root.gpuOk ? root.stats.utilGpu : 0) + " %" }
                MeterRow { label: i18n("VRAM bus"); value: root.gpuOk ? root.stats.utilMem : 0; max: 100
                           caption: (root.gpuOk ? root.stats.utilMem : 0) + " %" }
                MeterRow { label: i18n("VRAM"); value: root.gpuOk ? root.stats.memUsed : 0
                           max: root.gpuOk ? root.stats.memTotal : 1
                           caption: (root.gpuOk ? root.stats.memUsed : 0) + " / " + (root.gpuOk ? root.stats.memTotal : 0) + " MiB" }
                MeterRow { label: i18n("Power"); value: root.gpuOk ? root.stats.powerDraw : 0
                           max: root.gpuOk ? root.stats.powerLimit : 1
                           caption: (root.gpuOk ? Math.round(root.stats.powerDraw) : 0) + " / " + (root.gpuOk ? Math.round(root.stats.powerLimit) : 0) + " W" }
            }

            PlasmaExtras.ListSectionHeader { Layout.fillWidth: true; label: i18n("Info"); visible: root.gpuOk }

            GridLayout {
                visible: root.gpuOk
                Layout.fillWidth: true
                columns: 2
                rowSpacing: Kirigami.Units.smallSpacing
                columnSpacing: Kirigami.Units.largeSpacing

                StatLabel { caption: i18n("Power state") }
                StatValue { text: root.gpuOk ? root.stats.pstate : "–" }

                StatLabel { caption: i18n("Core clock") }
                StatValue { text: (root.gpuOk ? root.stats.clockGr : 0) + " / " + (root.gpuOk ? root.stats.clockGrMax : 0) + " MHz" }

                StatLabel { caption: i18n("Memory clock") }
                StatValue { text: (root.gpuOk ? root.stats.clockMem : 0) + " / " + (root.gpuOk ? root.stats.clockMemMax : 0) + " MHz" }

                StatLabel { caption: i18n("Temperature") }
                StatValue { text: (root.gpuOk ? root.stats.temp : 0) + " °C" }

                StatLabel { caption: i18n("Fan") }
                StatValue { text: root.gpuOk ? (root.stats.fan === "N/A" ? i18n("n/a") : root.stats.fan + " %") : "–" }
            }

            PlasmaExtras.ListSectionHeader { Layout.fillWidth: true; label: i18n("Display"); visible: root.gpuOk && root.refreshRate > 0 }

            GridLayout {
                visible: root.gpuOk && root.refreshRate > 0
                Layout.fillWidth: true
                columns: 2
                rowSpacing: Kirigami.Units.smallSpacing
                columnSpacing: Kirigami.Units.largeSpacing

                StatLabel { caption: i18n("Refresh rate") }
                StatValue { text: root.refreshRate + " Hz" }

                StatLabel { caption: i18n("Variable Refresh Rate") }
                StatValue { text: root.vrrMode }
            }

            // --- Anti-stutter clock-floor controls (only once backend installed) ---
            ColumnLayout {
                visible: root.gpuOk && root.ctrlInstalled
                Layout.fillWidth: true
                spacing: Kirigami.Units.smallSpacing

                PlasmaExtras.ListSectionHeader {
                    Layout.fillWidth: true
                    label: i18n("Reduce desktop stutter")
                    PlasmaComponents3.BusyIndicator {
                        running: root.ctrlBusy
                        visible: root.ctrlBusy
                        Layout.preferredHeight: Kirigami.Units.iconSizes.small
                        Layout.preferredWidth: Kirigami.Units.iconSizes.small
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    PlasmaComponents3.Label { text: i18n("Enabled"); Layout.fillWidth: true; opacity: 0.7 }
                    PlasmaComponents3.Switch {
                        onToggled: root.toggleStable()
                        Binding on checked { value: root.stableActive }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    PlasmaComponents3.Label { text: i18n("Enable on boot & resume"); Layout.fillWidth: true; opacity: 0.7 }
                    PlasmaComponents3.Switch {
                        onToggled: root.toggleStartup()
                        Binding on checked { value: root.startupEnabled }
                    }
                }

                PlasmaComponents3.Label {
                    visible: root.ctrlError.length > 0
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    color: Kirigami.Theme.negativeTextColor
                    font: Kirigami.Theme.smallFont
                    text: root.ctrlError
                }
            }

        }

        // Footer: driver info — pinned to the bottom edge of the popup.
        ColumnLayout {
            id: footer
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: Kirigami.Units.largeSpacing
            spacing: Math.round(Kirigami.Units.largeSpacing * 1.5)

            // Same themed line as the section headers, just without a label.
            // Spacing comes from the column's `spacing`, not the item's margins.
            KSvg.SvgItem {
                Layout.fillWidth: true
                Layout.topMargin: Kirigami.Units.smallSpacing
                imagePath: "widgets/line"
                elementId: "horizontal-line"
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: Kirigami.Units.smallSpacing
                Kirigami.Icon {
                    source: "drive-harddisk"
                    Layout.preferredHeight: Kirigami.Units.iconSizes.small
                    Layout.preferredWidth: Kirigami.Units.iconSizes.small
                    opacity: 0.7
                }
                PlasmaComponents3.Label {
                    Layout.fillWidth: true
                    opacity: 0.7
                    font: Kirigami.Theme.smallFont
                    elide: Text.ElideRight
                    text: {
                        var parts = []
                        if (root.driverVersion.length) parts.push(i18n("Driver %1", root.driverVersion))
                        if (root.moduleType.length) parts.push(root.moduleType)
                        return parts.length ? parts.join("  ·  ") : i18n("Driver info unavailable")
                    }
                }
            }
        }
    }

    // --- reusable components -------------------------------------------
    component MeterRow: RowLayout {
        id: meter
        property string label
        property real value
        property real max
        property string caption
        // Threshold percentages for the warning/danger colors (from config).
        property real warnAt: Plasmoid.configuration.warnPercent
        property real dangerAt: Plasmoid.configuration.dangerPercent

        readonly property real fraction: max > 0 ? Math.max(0, Math.min(1, value / max)) : 0
        readonly property real percent: fraction * 100
        readonly property color barColor:
            percent >= dangerAt ? Kirigami.Theme.negativeTextColor
          : percent >= warnAt  ? Kirigami.Theme.neutralTextColor
          : Kirigami.Theme.highlightColor

        Layout.fillWidth: true
        spacing: Kirigami.Units.largeSpacing

        PlasmaComponents3.Label {
            text: meter.label
            // Wide enough for longer translations (e.g. PL "Magistrala VRAM").
            Layout.preferredWidth: Math.round(Kirigami.Units.gridUnit * 6.5)
            Layout.minimumWidth: Math.round(Kirigami.Units.gridUnit * 6.5)
            opacity: 0.8
            elide: Text.ElideRight
        }

        // Custom bar so the fill can change color at the thresholds.
        Item {
            id: track
            Layout.fillWidth: true
            Layout.preferredHeight: Math.round(Kirigami.Units.gridUnit * 0.35)

            Rectangle {
                anchors.fill: parent
                radius: height / 2
                color: Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g,
                               Kirigami.Theme.textColor.b, 0.12)
            }
            Rectangle {
                height: parent.height
                width: Math.round(parent.width * meter.fraction)
                radius: height / 2
                color: meter.barColor
                Behavior on width { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                Behavior on color { ColorAnimation { duration: 200 } }
            }
        }

        PlasmaComponents3.Label {
            text: meter.caption
            horizontalAlignment: Text.AlignRight
            // Wide enough for the longest value ("16303 / 16303 MiB") so it never
            // overlaps the bar; minimumWidth stops the layout from compressing it.
            Layout.preferredWidth: Kirigami.Units.gridUnit * 9
            Layout.minimumWidth: Kirigami.Units.gridUnit * 9
            maximumLineCount: 1
            elide: Text.ElideNone
            // Tint the value red when in the danger zone for an extra cue.
            color: meter.percent >= meter.dangerAt ? Kirigami.Theme.negativeTextColor
                                                    : Kirigami.Theme.textColor
        }
    }

    component StatLabel: PlasmaComponents3.Label {
        property string caption
        text: caption
        opacity: 0.7
        // The label is the flexible column; wrap long translations instead of
        // overflowing onto the value (e.g. PL "Zmienna częstotliwość odświeżania").
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
    }
    component StatValue: PlasmaComponents3.Label {
        // Size to content and align to the top so it lines up with the first
        // line of a wrapped label.
        Layout.alignment: Qt.AlignRight | Qt.AlignTop
        horizontalAlignment: Text.AlignRight
    }
}
