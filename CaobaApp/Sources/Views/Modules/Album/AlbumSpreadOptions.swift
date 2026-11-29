import SwiftUI
import CaobaCore

/// El panel del botón «Pliego»: las opciones de este pliego que antes iban sueltas en la fila
/// (candado, fotos a sangre, separación, proporciones y pliego libre), cada una con lo que hace.
struct AlbumSpreadOptions: View {
    @Environment(AppState.self) private var appState
    let index: Int

    var body: some View {
        let album = appState.album
        let spread = album.piece(index) ?? AlbumSpread()
        let spec = album.spec(ofPiece: index) ?? AlbumSpec()
        let free = spread.layout.isFree
        VStack(alignment: .leading, spacing: 12) {
            Text("Este pliego").font(.headline)
            option(Toggle("Con candado", isOn: Binding(get: { spread.locked }, set: { _ in album.toggleSpreadLock(index) })),
                   "«Repartir» y la cascada no lo tocan. Se pone solo al retocarlo a mano.")
            option(Toggle("Fotos a sangre", isOn: Binding(get: { spec.fullBleed }, set: { _ in album.toggleSpreadBleed(index) })),
                   "Las fotos llegan hasta el filo. Desmarcada, quedan dentro del margen de seguridad.")
            option(Stepper(value: Binding(get: { spec.gapMM }, set: { album.setSpreadGap($0, forSpread: index) }),
                           in: AlbumSpec.gapRange, step: 0.5) {
                       HStack {
                           Text("Separación")
                           Text(verbatim: spec.gapMM.formatted(.number.precision(.fractionLength(0...1))) + " mm")
                               .monospacedDigit()
                               .fixedWidth(like: Text(verbatim: (9.5).formatted(.number.precision(.fractionLength(0...1))) + " mm").monospacedDigit())
                       }
                   }
                   .disabled(free || spread.layout.cells.count < 2),
                   "Lo que se separan las fotos (de 0 a 10 mm). Empieza con la del álbum.")
            option(Toggle("Mantener las proporciones de las fotos",
                          isOn: Binding(get: { spec.keepPrintRatios }, set: { _ in album.toggleSpreadPrintRatios(index) }))
                       .disabled(free || spread.layout.cells.isEmpty),
                   "Cada casilla con la proporción de copia de su foto (2:3, 3:4, 4:5, 5:7 o 1:1) y solo una recortada para llenar.")
            option(Button(free ? "Ya es un pliego libre" : "Pasar a pliego libre") { album.makeFree(index) }
                       .disabled(free),
                   free ? "Para volver a una rejilla, elige otra composición o una plantilla en la pastilla del pliego."
                        : "Sin rejilla: cada foto en un marco suelto que se mueve, se estira y puede salirse del pliego.")
        }
        .padding(16)
        .frame(width: 340)
        .disabled(album.isRelayouting)
    }

    /// Una opción con su explicación debajo, en pequeño.
    private func option(_ control: some View, _ detail: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            control
            Text(detail).font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
