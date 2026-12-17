# Boolean Rule Engine Design

Enclave evaluates every profile and every custom notification rule using an exact,
recursive **Boolean Condition Tree** (`ConditionGroup` in `Sources/EnclaveSDK/ConditionTree.swift`).

---

## Mental Model

```text
Sensor snapshots → RuleEngine.evaluate()
  → for each profile:
       evaluate recursive ConditionGroup (ALL / ANY / NONE)
         ├── .all  (AND) : true iff every enabled child is true
         ├── .any  (OR)  : true iff at least one enabled child is true
         └── .none (NOR) : true iff zero enabled children are true
  → exclusive sibling resolution
  → ProfileActivationManager merges rule-matched profiles + manually pinned profiles
  → EffectiveTrust = max(active profile trustLevel) ?? .untrusted
  → Profile actions fire (if effectiveTrust >= action.minTrustLevel)
```

---

## Key Rules & Edge Cases

1. **Empty groups never activate**: A `ConditionGroup` with zero enabled leaf conditions
   evaluates to `false`, preventing newly created empty profiles from activating unexpectedly.
2. **Unresolved readings never spuriously negate**: If a static sensor has not yet produced
   a reading (for example, `LocationSensor` waiting for its initial CoreLocation fix),
   `notEquals` and `negate: true` evaluate to `false` rather than falsely matching before
   the hardware warms up.
3. **Live diagnostics for every node**: `RuleEngine` publishes a `[UUID: Bool]` map containing
   the latest evaluation result of every leaf condition **and** every group node, powering
   the real-time `✓`/`✗` indicators in the UI.
4. **Dynamic sensor key sync**: Whenever a profile condition tree, custom notification rule,
   or YAML file changes, `Backend.refreshDynamicSensorKeys()` gathers all referenced keys
   for `DynamicKeySensor` plugins (`FilePresence`, `RunningApplication`, `HostAvailability`,
   `USB`, `Bluetooth`) and triggers an immediate re-evaluation.
5. **Manual pinning (`Pin Active`)**: `ProfileActivationManager` merges manually pinned
   profiles with rule-engine candidates so you can temporarily override any environment from
   the UI or via `enclavectl profiles pin "<Name>"`.
6. **Legacy ControlPlane migration**: On upgrade from older flat weighted-rule databases,
   database migration `v13_boolean_condition_tree` automatically groups duplicate positive
   `equals` rules on the same `(sensor, key)` into an `ANY (OR)` subgroup while combining
   distinct and negated conditions under `ALL (AND)`.
