import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM

KCM.SimpleKCM {
    id: page

    property alias cfg_refreshInterval: refreshSpin.value
    property alias cfg_gpuIndex: gpuSpin.value
    property alias cfg_nvidiaSmiPath: smiField.text
    property string cfg_compactMetric: "temp"

    Kirigami.FormLayout {
        QQC2.SpinBox {
            id: refreshSpin
            Kirigami.FormData.label: i18n("Refresh interval (ms):")
            from: 500
            to: 10000
            stepSize: 250
            editable: true
        }

        QQC2.SpinBox {
            id: gpuSpin
            Kirigami.FormData.label: i18n("GPU index:")
            from: 0
            to: 15
        }

        QQC2.Label {
            Layout.maximumWidth: Kirigami.Units.gridUnit * 18
            wrapMode: Text.WordWrap
            opacity: 0.7
            font: Kirigami.Theme.smallFont
            text: i18n("Which NVIDIA GPU to monitor and control (nvidia-smi -i). 0 is the first GPU — only change this if you have more than one NVIDIA card.")
        }

        QQC2.TextField {
            id: smiField
            Kirigami.FormData.label: i18n("nvidia-smi path:")
            Layout.fillWidth: true
            placeholderText: "nvidia-smi"
        }

        Item { Kirigami.FormData.isSection: true }

        QQC2.ComboBox {
            Kirigami.FormData.label: i18n("Show in panel:")
            textRole: "text"
            valueRole: "value"
            model: [
                { text: i18n("Temperature"), value: "temp" },
                { text: i18n("GPU utilization"), value: "gpu" },
                { text: i18n("Memory utilization"), value: "mem" },
                { text: i18n("Power draw"), value: "power" }
            ]
            Component.onCompleted: currentIndex = indexOfValue(page.cfg_compactMetric)
            onActivated: page.cfg_compactMetric = currentValue
        }
    }
}
