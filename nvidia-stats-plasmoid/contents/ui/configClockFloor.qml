import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM

KCM.SimpleKCM {
    id: page

    property alias cfg_coreFloor: coreSpin.value
    property alias cfg_memFloor: memSpin.value
    property alias cfg_warnPercent: warnSpin.value
    property alias cfg_dangerPercent: dangerSpin.value

    Kirigami.FormLayout {
        // --- Clock floors ---------------------------------------------
        QQC2.SpinBox {
            id: coreSpin
            Kirigami.FormData.label: i18n("Graphics-clock floor (MHz):")
            from: 300
            to: 5000
            stepSize: 50
            editable: true
        }

        QQC2.SpinBox {
            id: memSpin
            Kirigami.FormData.label: i18n("Memory-clock floor (MHz):")
            from: 405
            to: 16000
            stepSize: 100
            editable: true
        }

        QQC2.Label {
            Layout.maximumWidth: Kirigami.Units.gridUnit * 18
            wrapMode: Text.WordWrap
            opacity: 0.7
            font: Kirigami.Theme.smallFont
            text: i18n("Applied by the “Reduce desktop stutter” switch and persisted for boot/resume. The floor stops the GPU parking clocks low and starving the compositor.")
        }

        Item { Kirigami.FormData.isSection: true }

        // --- Meter thresholds -----------------------------------------
        QQC2.SpinBox {
            id: warnSpin
            Kirigami.FormData.label: i18n("Warning threshold (%):")
            from: 1
            to: 100
            stepSize: 5
        }

        QQC2.SpinBox {
            id: dangerSpin
            Kirigami.FormData.label: i18n("Danger threshold (%):")
            from: 1
            to: 100
            stepSize: 5
        }

        QQC2.Label {
            Layout.maximumWidth: Kirigami.Units.gridUnit * 18
            wrapMode: Text.WordWrap
            opacity: 0.7
            font: Kirigami.Theme.smallFont
            text: i18n("Meter bars turn amber at the warning threshold and red at the danger threshold.")
        }

        Item { Kirigami.FormData.isSection: true }

        // --- Backend note ---------------------------------------------
        QQC2.Label {
            Kirigami.FormData.label: i18n("Toggle controls:")
            Layout.maximumWidth: Kirigami.Units.gridUnit * 18
            wrapMode: Text.WordWrap
            opacity: 0.7
            font: Kirigami.Theme.smallFont
            text: i18n("These switches need a one-time backend setup. See the project README for installation.")
        }
    }
}
