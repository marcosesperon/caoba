import SwiftUI
import AppKit
import CaobaCore

/// Los ajustes de salida de un collage (tamaño, separación, fondo, esquinas, sombra, título,
/// calidad y logo), con la barra de presets arriba, en el botón «Opciones» de los collages con
/// nombre. En un carrusel no salen el lado mayor ni el título (cada diapositiva mide lo que pide
/// Instagram); lleva además «Respetar los cortes».
struct CollageOutputForm: View {
    @Binding var settings: CollageSettings
    /// Es un carrusel de Instagram.
    var carousel = false
    /// En un carrusel, «Respetar los cortes» (de todo el carrusel).
    var respectCuts: Binding<Bool>? = nil
    /// Tamaño que saldrá, junto al lado mayor.
    var estimate = ""
    @State private var presetWarning: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Spacer()
                PresetBar(module: .collage, current: settings, defaults: CollageSettings(), apply: apply)
            }
            if let presetWarning {
                Text(presetWarning).font(.caption).foregroundStyle(Color.accentColor)
            }
            OptionGroup(title: "Salida") {
                if carousel {
                    LabeledRow("Tamaño") {
                        Text(estimate).foregroundStyle(.secondary)
                    }
                } else {
                    LabeledRow("Lado mayor") {
                        TextField("", value: $settings.longestSide, format: .number).frame(width: 90)
                        Text("px").foregroundStyle(.secondary)
                        Spacer()
                        Text(estimate).font(.caption).foregroundStyle(.secondary)
                    }
                }
                LabeledSlider(title: "Separación", value: $settings.gap, in: 0...100, step: 1) { Text("\(Int(settings.gap)) px") }
                VStack(alignment: .leading, spacing: 2) {
                    Toggle("Mantener las proporciones de las fotos", isOn: Binding(
                        get: { settings.keepPrintRatios ?? true }, set: { settings.keepPrintRatios = $0 }))
                    Text(carousel
                         ? "Cada casilla con la proporción de copia de su foto (2:3, 3:4, 4:5, 5:7 o 1:1) y solo una recortada, como mucho un 30 %, para llenar; si no, el tramo queda centrado con borde. Solo en los tramos de rejilla."
                         : "Cada casilla con la proporción de copia de su foto (2:3, 3:4, 4:5, 5:7 o 1:1) y solo una recortada, como mucho un 30 %, para llenar; si no, queda centrado con borde. Solo en las plantillas de rejilla.")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    // En un carrusel: si los ejes que están en un corte entre diapositivas se mueven o no.
                    if let respectCuts {
                        Toggle("Respetar los cortes", isOn: respectCuts)
                            .disabled(!(settings.keepPrintRatios ?? true))
                            .padding(.top, 4)
                        Text("Al ajustar, los ejes que están en un corte entre diapositivas no se mueven: ninguna foto que iba entera en una diapositiva acaba partida. Cada tramo puede cambiarlo en su barra.")
                            .font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                LabeledRow("Fondo") {
                    BackgroundPicker(selection: $settings.background)
                }
                LabeledSlider(title: "Esquinas", value: $settings.cornerRadius, in: 0...200, step: 1) { Text("\(Int(settings.cornerRadius)) px") }
                Toggle("Sombra en las fotos", isOn: $settings.shadow)
                    .help("Cada foto con su sombra (también las tarjetas con marco). Con poca separación apenas se nota.")
                if !carousel { TextField("Título", text: $settings.title) }
                LabeledSlider(title: "Calidad", value: $settings.quality, in: 1...100, step: 1) { Text("\(Int(settings.quality))") }
            }
            LogoOptionsGroup(url: Binding(get: { settings.logoPath.map { URL(fileURLWithPath: $0) } }, set: { settings.logoPath = $0?.path }),
                             position: $settings.logoPosition, size: $settings.logoSize, opacity: $settings.logoOpacity)
        }
    }

    /// Aplica un preset; si su logo ya no existe, se aplica el resto y se avisa.
    private func apply(_ preset: CollageSettings) {
        var s = preset
        // Los presets de antes no traen «Mantener las proporciones»: entonces, activa.
        if s.keepPrintRatios == nil { s.keepPrintRatios = true }
        if let path = s.logoPath, !FileManager.default.fileExists(atPath: path) {
            s.logoPath = nil
            presetWarning = L("No se encuentra el logo: ") + (path as NSString).lastPathComponent
        } else {
            presetWarning = nil
        }
        settings = s
    }
}
