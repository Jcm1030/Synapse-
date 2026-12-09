/// Lifecycle state reported by an optional SYNAPSE runtime.
enum RuntimeStatus {
  unavailable,
  starting,
  ready,
  busy,
  degraded,
  failed,
}
