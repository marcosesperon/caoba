import SwiftUI
import CaobaCore

/// Collage renderizado con el motor y las opciones reales de salida, a
/// resolución de pantalla. Se vuelve a calcular solo cuando cambia la fila
/// (encuadres, plantilla, fotos) o las opciones.
struct CollageResultView: View {
    let row: CollageRow
    let options: CollageOptions
    /// Con margen y sombra alrededor (en el carrusel va a sangre, para que encaje con los cortes).
    var framed = true
    /// Lado mayor del render; en las tiras de previsualización se pide más pequeño.
    var side = Self.previewSide

    /// Lado mayor del render de pantalla: suficiente para juzgar el resultado sin esperar al tamaño final.
    static let previewSide = 1600

    @State private var image: CGImage?
    @State private var errorText: String?
    /// Se está dibujando de nuevo (se deja el anterior a la vista con un indicador encima).
    @State private var isRendering = false

    private struct RenderKey: Equatable {
        var row: CollageRow
        var options: CollageOptions
    }

    var body: some View {
        ZStack {
            if let image {
                Image(decorative: image, scale: 1).resizable().scaledToFit()
                    .shadow(color: .black.opacity(framed ? 0.25 : 0), radius: 8, y: 3)
                    .padding(framed ? 12 : 0)
            } else if let errorText {
                ContentUnavailableView("No se pudo renderizar", systemImage: "exclamationmark.triangle", description: Text(errorText))
            } else {
                ProgressView("Renderizando…").controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Mientras se vuelve a dibujar (un carrusel entero tarda), un indicador en la esquina.
        .overlay(alignment: .topTrailing) {
            if isRendering, image != nil {
                ProgressView()
                    .controlSize(.small)
                    .padding(6)
                    .background(.regularMaterial, in: Circle())
                    .padding(framed ? 18 : 6)
                    .help("Dibujando…")
                    .allowsHitTesting(false)
            }
        }
        .task(id: RenderKey(row: row, options: options)) { await render() }
    }

    private func render() async {
        // Más pequeño que la salida real, pero con separación y esquinas en proporción.
        let scaled = options.scaled(toLongestSide: side)
        let row = row
        isRendering = true
        // Mientras se calcula el nuevo se deja el anterior a la vista; si cambia la clave, la tarea se cancela.
        let result = await Task.detached(priority: .userInitiated) { () -> Result<CGImage, Error> in
            do { return .success(try CollageRenderer.render(row, options: scaled)) } catch { return .failure(error) }
        }.value
        guard !Task.isCancelled else { return }
        isRendering = false
        switch result {
        case .success(let cg): image = cg; errorText = nil
        case .failure(let error): image = nil; errorText = JobRunner.describe(error)
        }
    }
}

/// Conmutador «Encuadre / Resultado» de los editores de collage.
struct CollageViewModePicker: View {
    @Binding var showResult: Bool
    var body: some View {
        Picker("", selection: $showResult) {
            Text("Encuadre").tag(false)
            Text("Resultado").tag(true)
        }
        .pickerStyle(.segmented).fixedSize()
        .labelsHidden()
    }
}
