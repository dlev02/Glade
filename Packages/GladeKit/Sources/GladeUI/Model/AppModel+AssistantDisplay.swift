import GladeKit

extension ProviderStatus {
  /// Apple’s models have no choice of model; every other provider takes a name.
  var takesModel: Bool {
    !id.hasPrefix("apple")
  }
}
