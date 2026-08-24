import Testing
import EMCore
import EMCoreDomain
@testable import EasyManager

/// Ogni fase dell'app deve mappare sullo stato giusto per l'attribuzione delle
/// metriche: se una `case` sbaglia, gli hang finiscono attribuiti allo stato errato.
@Suite struct MetricsMappingTests {
    @Test func everyPhaseMapsToItsState() {
        #expect(AppModel.Phase.loading.metricState == .loading)
        #expect(AppModel.Phase.needsSetup.metricState == .setup)
        #expect(AppModel.Phase.locked(.previewCassa).metricState == .locked)
        #expect(AppModel.Phase.ready(.previewSala, .previewMario).metricState == .ready)
    }
}
